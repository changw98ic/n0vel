import 'dart:async';
import 'dart:io' show FileSystemException;

import '../../../app/state/app_store_listenable.dart';
import '../../../app/state/settings_json_cipher.dart';
import '../domain/account_models.dart';
import 'account_auth_service.dart';
import 'account_token_storage.dart';

class AccountSessionStore extends AppStoreListenable {
  AccountSessionStore({
    AccountTokenStorage? storage,
    AccountAuthService? authService,
    String? gatewayBaseUrl,
  }) : _storage = storage ?? createDefaultAccountTokenStorage() {
    final configuredUrl =
        gatewayBaseUrl ??
        authService?.gatewayBaseUrl ??
        runtimeAccountGatewayBaseUrl;
    _auth =
        authService ??
        AccountAuthService(
          gatewayBaseUrl: configuredUrl ?? defaultAccountGatewayBaseUrl,
        );
    if (gatewayBaseUrl != null && authService != null) {
      _auth = authService.forGateway(gatewayBaseUrl);
    }
    _snapshot = AccountSessionSnapshot(
      status: AccountAuthStatus.signedOut,
      gatewayBaseUrl: _auth.gatewayBaseUrl,
    );
    ready = _restore(
      useStoredGateway:
          configuredUrl == null &&
          !const bool.hasEnvironment('NOVEL_ACCOUNT_GATEWAY_URL'),
    );
  }

  final AccountTokenStorage _storage;
  late AccountAuthService _auth;
  late final Future<void> ready;
  late AccountSessionSnapshot _snapshot;
  AccountAuthTokens? _tokens;
  ({int revision, Future<String?> result})? _refreshInFlight;
  Future<void>? _pendingMutation;
  int _sessionRevision = 0;

  static const _refreshLeadTime = Duration(seconds: 60);

  AccountSessionSnapshot get snapshot => _snapshot;
  bool get isSignedIn =>
      snapshot.status == AccountAuthStatus.signedIn ||
      snapshot.status == AccountAuthStatus.quotaExhausted;
  String? get currentAccessToken => _tokens?.accessToken;
  int get sessionRevision => _sessionRevision;

  Future<void> _restore({required bool useStoredGateway}) async {
    final restoreRevision = _sessionRevision;
    final AccountSessionSnapshot restored;
    final AccountAuthTokens tokens;
    final String gateway;
    try {
      final data = await _storage.load();
      if (data == null || restoreRevision != _sessionRevision) return;
      restored = AccountSessionSnapshot.fromJson(
        data['session'] as Map<String, Object?>,
      );
      gateway =
          tryNormalizeAccountGatewayBaseUrl(
            restored.gatewayBaseUrl,
            allowHttpLoopback: true,
          ) ??
          (throw const FormatException('账号网关地址无效。'));
      if (gateway != snapshot.gatewayBaseUrl && !useStoredGateway) {
        await _storage.clear();
        return;
      }
      tokens = AccountAuthTokens.fromJson(
        data['tokens'] as Map<String, Object?>,
      );
    } catch (error) {
      if (error is! SettingsJsonCipherException &&
          error is! FormatException &&
          error is! FileSystemException &&
          error is! TypeError) {
        rethrow;
      }
      _signOut(lastError: '无法读取已保存的账号凭证，请重新登录。');
      try {
        await _storage.clear();
      } catch (_) {}
      return;
    }

    _tokens = tokens;
    if (gateway != _auth.gatewayBaseUrl) _auth = _auth.forGateway(gateway);
    final revision = ++_sessionRevision;
    _publish(
      AccountSessionSnapshot(
        status: restored.status,
        gatewayBaseUrl: gateway,
        user: restored.user,
        quota: restored.quota,
        quotaResetsAtIso: restored.quotaResetsAtIso,
        lastError: restored.lastError,
      ),
    );
    if (revision != _sessionRevision) return;
    final resetsAt = DateTime.tryParse(snapshot.quotaResetsAtIso ?? '');
    if (snapshot.status == AccountAuthStatus.signedIn ||
        (snapshot.status == AccountAuthStatus.quotaExhausted &&
            (resetsAt == null || !resetsAt.isAfter(DateTime.now())))) {
      unawaited(
        refreshQuota().then<void>(
          (_) {},
          onError: (Object error) {
            if (revision != _sessionRevision) return;
            final current = snapshot;
            _publish(
              AccountSessionSnapshot(
                status: current.status,
                gatewayBaseUrl: current.gatewayBaseUrl,
                user: current.user,
                quota: current.quota,
                quotaResetsAtIso: current.quotaResetsAtIso,
                lastError: error is AccountAuthException
                    ? error.message
                    : '无法更新免费 AI 额度（${error.runtimeType}）。',
              ),
            );
          },
        ),
      );
    }
  }

  Future<void> setGatewayBaseUrl(String url) => _mutate(() async {
    final gateway = normalizeAccountGatewayBaseUrl(url);
    if (gateway == snapshot.gatewayBaseUrl) return;
    await _storage.clear();
    _auth = _auth.forGateway(gateway);
    _signOut();
  });

  Future<void> sendCode({
    required String email,
    required String purpose,
  }) async {
    await ready;
    await _auth.sendVerificationCode(email: email, purpose: purpose);
  }

  Future<void> register({
    required String email,
    required String code,
    String? password,
  }) => _authenticate(
    () => _auth.register(email: email, code: code, password: password),
  );

  Future<void> login({
    required String email,
    required String codeOrPassword,
    bool useCode = true,
  }) => _authenticate(
    () => _auth.login(
      email: email,
      codeOrPassword: codeOrPassword,
      useCode: useCode,
    ),
  );

  Future<void> _authenticate(
    Future<({N0velUserProfile user, AccountAuthTokens tokens})> Function()
    authenticate,
  ) => _mutate(() async {
    final previous = snapshot;
    if (!isSignedIn) {
      _publish(
        AccountSessionSnapshot(
          status: AccountAuthStatus.signingIn,
          gatewayBaseUrl: previous.gatewayBaseUrl,
        ),
      );
    }
    try {
      final result = await authenticate();
      final signedIn = AccountSessionSnapshot(
        status: AccountAuthStatus.signedIn,
        gatewayBaseUrl: previous.gatewayBaseUrl,
        user: result.user,
      );
      await _persist(signedIn, result.tokens);
      _tokens = result.tokens;
      _sessionRevision++;
      _publish(signedIn);
    } on AccountAuthException catch (error) {
      _publish(
        AccountSessionSnapshot(
          status: previous.status,
          gatewayBaseUrl: previous.gatewayBaseUrl,
          user: previous.user,
          quota: previous.quota,
          quotaResetsAtIso: previous.quotaResetsAtIso,
          lastError: error.message,
        ),
      );
      rethrow;
    } finally {
      if (snapshot.status == AccountAuthStatus.signingIn) {
        _publish(previous);
      }
    }
  });

  Future<String?> ensureValidAccessToken() async {
    await ready;
    final tokens = _tokens;
    if (tokens == null) return null;
    final refreshAt =
        DateTime.now().millisecondsSinceEpoch + _refreshLeadTime.inMilliseconds;
    if (!tokens.isExpiredAt(refreshAt)) return tokens.accessToken;
    return refreshAccessToken(sessionRevision: sessionRevision);
  }

  Future<String?> refreshAccessToken({
    String? rejectedAccessToken,
    int? sessionRevision,
  }) async {
    await ready;
    final revision = sessionRevision ?? _sessionRevision;
    final tokens = _tokens;
    if (tokens == null || revision != _sessionRevision) return null;
    if (rejectedAccessToken != null &&
        tokens.accessToken != rejectedAccessToken) {
      return tokens.accessToken;
    }

    final inFlight = _refreshInFlight;
    if (inFlight != null && inFlight.revision == revision) {
      return inFlight.result;
    }
    final refresh = _mutate(() async {
      final current = _tokens;
      if (current == null || revision != _sessionRevision) return null;
      if (rejectedAccessToken != null &&
          current.accessToken != rejectedAccessToken) {
        return current.accessToken;
      }
      final AccountAuthTokens refreshed;
      try {
        refreshed = await _auth.refresh(refreshToken: current.refreshToken);
      } on AccountAuthException catch (error) {
        if ((error.statusCode == 401 || error.statusCode == 403) &&
            revision == _sessionRevision) {
          try {
            await _storage.clear();
          } finally {
            _signOut(lastError: error.message);
          }
        }
        rethrow;
      }
      if (revision != _sessionRevision) return null;
      _tokens = refreshed;
      await _persist(snapshot, refreshed);
      return refreshed.accessToken;
    });
    _refreshInFlight = (revision: revision, result: refresh);
    try {
      return await refresh;
    } finally {
      if (identical(_refreshInFlight?.result, refresh)) _refreshInFlight = null;
    }
  }

  Future<FreeQuotaSnapshot> refreshQuota() async {
    await ready;
    final revision = sessionRevision;
    final auth = _auth;
    final token = await ensureValidAccessToken();
    const signInRequired = AccountAuthException(
      code: 'unauthorized',
      message: '请先登录 n0vel 账号。',
      statusCode: 401,
    );
    if (token == null || revision != sessionRevision) throw signInRequired;

    FreeQuotaSnapshot quota;
    try {
      quota = await auth.fetchQuota(accessToken: token);
    } on AccountAuthException catch (error) {
      if (error.statusCode != 401) rethrow;
      final refreshed = await refreshAccessToken(
        rejectedAccessToken: token,
        sessionRevision: revision,
      );
      if (refreshed == null || revision != sessionRevision) {
        throw signInRequired;
      }
      quota = await auth.fetchQuota(accessToken: refreshed);
    }
    await _mutate(() async {
      if (revision != sessionRevision) return;
      final updated = AccountSessionSnapshot(
        status: quota.isExhausted
            ? AccountAuthStatus.quotaExhausted
            : AccountAuthStatus.signedIn,
        gatewayBaseUrl: snapshot.gatewayBaseUrl,
        user: snapshot.user,
        quota: quota,
        quotaResetsAtIso: quota.isExhausted ? quota.resetsAtIso : null,
      );
      await _persist(updated, _tokens!);
      _publish(updated);
    });
    return quota;
  }

  Future<void> markQuotaExhausted(
    String? resetsAtIso, {
    int? sessionRevision,
  }) => _mutate(() async {
    if (!isSignedIn ||
        (sessionRevision != null && sessionRevision != _sessionRevision)) {
      return;
    }
    final updated = AccountSessionSnapshot(
      status: AccountAuthStatus.quotaExhausted,
      gatewayBaseUrl: snapshot.gatewayBaseUrl,
      user: snapshot.user,
      quota: snapshot.quota,
      quotaResetsAtIso: resetsAtIso,
    );
    await _persist(updated, _tokens!);
    _publish(updated);
  });

  Future<void> logout() => _mutate(() async {
    final tokens = _tokens;
    try {
      if (tokens != null) {
        final valid = tokens.isExpiredAt(DateTime.now().millisecondsSinceEpoch)
            ? await _auth.refresh(refreshToken: tokens.refreshToken)
            : tokens;
        await _auth.logout(accessToken: valid.accessToken);
      }
    } finally {
      await _storage.clear();
      _signOut();
    }
  });

  Future<void> _persist(
    AccountSessionSnapshot snapshot,
    AccountAuthTokens tokens,
  ) => _storage.save({'session': snapshot.toJson(), 'tokens': tokens.toJson()});

  Future<T> _mutate<T>(Future<T> Function() action) async {
    await ready;
    final previous = _pendingMutation;
    final completion = Completer<void>();
    _pendingMutation = completion.future;
    try {
      await previous;
      return await action();
    } finally {
      if (identical(_pendingMutation, completion.future)) {
        _pendingMutation = null;
      }
      completion.complete();
    }
  }

  void _signOut({String? lastError}) {
    _tokens = null;
    _sessionRevision++;
    _publish(
      AccountSessionSnapshot(
        status: AccountAuthStatus.signedOut,
        gatewayBaseUrl: _auth.gatewayBaseUrl,
        lastError: lastError,
      ),
    );
  }

  void _publish(AccountSessionSnapshot value) {
    _snapshot = value;
    notifyListeners();
  }

  @override
  void dispose() {
    _sessionRevision++;
    _auth.dispose();
    super.dispose();
  }
}
