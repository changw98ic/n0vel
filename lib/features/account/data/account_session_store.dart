import 'dart:async';

import '../../../app/state/app_store_listenable.dart';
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
  Future<String?>? _refreshInFlight;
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
    final data = await _storage.load();
    if (data == null) return;
    final restored = AccountSessionSnapshot.fromJson(
      data['session'] as Map<String, Object?>,
    );
    final gateway = normalizeAccountGatewayBaseUrl(restored.gatewayBaseUrl);
    if (gateway != snapshot.gatewayBaseUrl) {
      if (!useStoredGateway) {
        await _storage.clear();
        return;
      }
      _auth = _auth.forGateway(gateway);
    }
    _tokens = AccountAuthTokens.fromJson(
      data['tokens'] as Map<String, Object?>,
    );
    _sessionRevision++;
    _publish(restored);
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

    final refresh = _refreshInFlight ??= _mutate(() async {
      if (revision != _sessionRevision) return null;
      final refreshed = await _auth.refresh(refreshToken: tokens.refreshToken);
      _tokens = refreshed;
      await _persist(snapshot, refreshed);
      return refreshed.accessToken;
    });
    try {
      return await refresh;
    } on AccountAuthException catch (error) {
      if (error.statusCode == 401 || rejectedAccessToken != null) {
        await _mutate(() async {
          if (revision != _sessionRevision || !identical(tokens, _tokens)) {
            return;
          }
          await _storage.clear();
          _signOut(lastError: error.message);
        });
      }
      rethrow;
    } finally {
      if (identical(_refreshInFlight, refresh)) _refreshInFlight = null;
    }
  }

  Future<FreeQuotaSnapshot> refreshQuota() async {
    await ready;
    final revision = sessionRevision;
    final auth = _auth;
    final token = await ensureValidAccessToken();
    if (token == null || revision != sessionRevision) {
      throw const AccountAuthException(
        code: 'unauthorized',
        message: '请先登录 n0vel 账号。',
        statusCode: 401,
      );
    }

    final quota = await auth.fetchQuota(accessToken: token);
    await _mutate(() async {
      if (revision != sessionRevision) return;
      final updated = AccountSessionSnapshot(
        status: quota.isExhausted
            ? AccountAuthStatus.quotaExhausted
            : AccountAuthStatus.signedIn,
        gatewayBaseUrl: snapshot.gatewayBaseUrl,
        user: snapshot.user,
        quota: quota,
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
}
