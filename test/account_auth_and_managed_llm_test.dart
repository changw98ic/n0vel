import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/llm/app_llm_client_types.dart';
import 'package:novel_writer/app/state/settings_json_cipher.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/features/account/data/account_auth_service.dart';
import 'package:novel_writer/features/account/data/account_session_store.dart';
import 'package:novel_writer/features/account/data/account_token_storage.dart';
import 'package:novel_writer/features/account/data/account_token_storage_io.dart';
import 'package:novel_writer/features/account/data/n0vel_managed_llm_client.dart';
import 'package:novel_writer/features/account/domain/account_models.dart';
import 'package:novel_writer/features/account/presentation/account_auth_sheet.dart';

const _user = N0velUserProfile(
  id: 'writer-1',
  email: 'writer@example.test',
  tier: 'free',
);
const _reset = '2030-01-02T00:00:00Z';
const _verificationCode = '123456';
const _request = AppLlmChatRequest(
  baseUrl: 'https://unused.example.test',
  apiKey: '',
  model: 'novel-test',
  messages: [AppLlmChatMessage(role: 'user', content: '续写')],
  preferStreaming: false,
);

void main() {
  test('rejects a signed-in snapshot with no profile', () {
    expect(
      () => AccountSessionSnapshot.fromJson({
        'status': 'signedIn',
        'gatewayBaseUrl': defaultAccountGatewayBaseUrl,
        'user': null,
      }),
      throwsFormatException,
    );
  });

  test(
    'clears a corrupted credential file and remains able to sign in',
    () async {
      final gateway = await _Gateway.start();
      final directory = await Directory.systemTemp.createTemp(
        'novel-corrupt-account-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final file = File.fromUri(
        directory.uri.resolve('account_session.enc.json'),
      );
      await file.writeAsString('{"accessToken":"unexpected plaintext"}');
      final store = gateway.createStore(
        storage: FileAccountTokenStorage(file: file),
      );

      await store.ready;
      expect(store.snapshot.status, AccountAuthStatus.signedOut);
      expect(store.snapshot.lastError, contains('无法读取'));
      expect(await file.exists(), isFalse);
      await store.login(email: _user.email, codeOrPassword: _verificationCode);
      expect(store.isSignedIn, isTrue);
      expect(await file.exists(), isTrue);
    },
  );

  test(
    'keeps the session on 503 after a chat 401 with malformed bytes',
    () async {
      final gateway = await _Gateway.start();
      final storage = InMemoryAccountTokenStorage();
      final store = gateway.createStore(storage: storage);
      await store.login(email: _user.email, codeOrPassword: _verificationCode);
      final originalToken = store.currentAccessToken;
      final saved = await storage.load();
      gateway.rejectNextChat = true;
      gateway.sendMalformedUnauthorizedBody = true;
      gateway.rejectRefreshStatus = HttpStatus.serviceUnavailable;

      final result = await gateway.createClient(store).chat(_request);
      expect(result.failureKind, AppLlmFailureKind.server);
      expect(result.statusCode, 503);
      expect(gateway.refreshes, 1);
      expect(gateway.chatAttempts, 1);
      expect(store.snapshot.status, AccountAuthStatus.signedIn);
      expect(store.currentAccessToken, originalToken);
      expect(await storage.load(), saved);
    },
  );

  test(
    'restores expired quota and refreshes once if the quota GET returns 401',
    () async {
      final gateway = await _Gateway.start();
      final storage = InMemoryAccountTokenStorage();
      final first = gateway.createStore(storage: storage);
      await first.login(email: _user.email, codeOrPassword: _verificationCode);
      await first.markQuotaExhausted('2000-01-01T00:00:00Z');
      gateway.rejectNextQuota = true;
      final store = gateway.createStore(storage: storage);
      final updated = Completer<void>();
      store.addListener(() {
        if (store.snapshot.quota != null) updated.complete();
      });

      await store.ready;
      expect(store.snapshot.status, AccountAuthStatus.quotaExhausted);
      await updated.future;
      expect(store.snapshot.status, AccountAuthStatus.signedIn);
      expect(store.snapshot.quota!.remainingRequests, 18);
      expect(gateway.refreshes, 1);
      expect(gateway.quotaRequests, 2);
    },
  );

  test(
    'times out when the managed SSE connection stops sending data',
    () async {
      final gateway = await _Gateway.start();
      final store = gateway.createStore();
      await store.login(email: _user.email, codeOrPassword: _verificationCode);
      final secondChunk = gateway.allowSecondChunk = Completer<void>();
      addTearDown(secondChunk.complete);
      final request = AppLlmChatRequest(
        baseUrl: _request.baseUrl,
        apiKey: '',
        model: _request.model,
        messages: _request.messages,
        timeout: const AppLlmTimeoutConfig.uniform(500),
      );
      final result = await gateway.createClient(store).chat(request);
      expect(result.failureKind, AppLlmFailureKind.timeout);
      expect(gateway.sentSecondChunk, isFalse);
    },
  );

  test(
    'registers, restores encrypted credentials, chats and revokes on logout',
    () async {
      final gateway = await _Gateway.start();
      final directory = await Directory.systemTemp.createTemp(
        'novel-account-test-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final file = File.fromUri(
        directory.uri.resolve('account_session.enc.json'),
      );
      final store = gateway.createStore(
        storage: FileAccountTokenStorage(file: file),
      );
      final client = gateway.createClient(store);

      final signedOut = await client.chat(_request);
      expect(signedOut.failureKind, AppLlmFailureKind.unauthorized);
      expect(signedOut.detail, '请先登录 n0vel 账号以使用免费 AI 额度。');
      expect(gateway.chatAttempts, 0);

      await store.sendCode(email: _user.email, purpose: 'register');
      await store.register(email: _user.email, code: _verificationCode);
      final quota = await store.refreshQuota();
      expect(store.snapshot.user, _user);
      expect(quota.remainingRequests, 18);
      expect(quota.allowedModels, ['novel-test']);
      expect(() => quota.allowedModels.clear(), throwsUnsupportedError);
      expect(
        FreeQuotaSnapshot.fromJson(quota.toJson()).hashCode,
        quota.hashCode,
      );
      expect(gateway.verificationPurposes, ['register']);

      final raw = await file.readAsString();
      expect((jsonDecode(raw) as Map)['format'], settingsJsonCipherFormat);
      expect(raw, isNot(contains(gateway.accessToken)));
      expect(raw, isNot(contains(gateway.refreshToken)));

      final restored = gateway.createStore(
        storage: FileAccountTokenStorage(file: file),
      );
      await restored.ready;
      expect(restored.snapshot, store.snapshot);
      expect(restored.currentAccessToken, gateway.accessToken);
      final restoredClient = gateway.createClient(restored);
      final completion = await restoredClient.chat(_request);
      expect(completion.text, '你好，作者！', reason: completion.detail);
      expect(completion.providerModel, 'novel-test');
      expect(completion.totalTokens, 7);

      final allowSecondChunk = gateway.allowSecondChunk = Completer<void>();
      final stream = StreamIterator(restoredClient.chatStream(_request));
      try {
        expect(await stream.moveNext(), isTrue);
        expect(stream.current, '你好，');
        expect(gateway.sentSecondChunk, isFalse);
        allowSecondChunk.complete();
        expect(await stream.moveNext(), isTrue);
        expect(stream.current, ' 作者！');
        expect(await stream.moveNext(), isFalse);
      } finally {
        if (!allowSecondChunk.isCompleted) allowSecondChunk.complete();
        await stream.cancel();
      }

      final partials = <String>[];
      final streamed = await restoredClient.chat(
        AppLlmChatRequest(
          baseUrl: _request.baseUrl,
          apiKey: _request.apiKey,
          model: _request.model,
          messages: _request.messages,
          onPartialText: partials.add,
        ),
      );
      expect(streamed.text, '你好， 作者！');
      expect(partials, ['你好，', ' 作者！']);
      expect(streamed.providerResponseId, 'stream-completion-1');
      expect(streamed.providerModel, 'novel-test');
      expect(streamed.totalTokens, 7);

      await restored.logout();
      expect(gateway.logouts, 1);
      expect(gateway.refreshToken, isNull);
      expect(await file.exists(), isFalse);
      expect(restored.snapshot.status, AccountAuthStatus.signedOut);
      expect(restored.currentAccessToken, isNull);
      final restarted = gateway.createStore(
        storage: FileAccountTokenStorage(file: file),
      );
      await restarted.ready;
      expect(restarted.isSignedIn, isFalse);
    },
  );

  test(
    'refreshes once after 401, persists the new tokens and retries',
    () async {
      final gateway = await _Gateway.start();
      final storage = InMemoryAccountTokenStorage();
      final store = gateway.createStore(storage: storage);
      await store.sendCode(email: _user.email, purpose: 'login');
      await store.login(email: _user.email, codeOrPassword: _verificationCode);
      final originalToken = store.currentAccessToken;

      gateway.rejectNextChat = true;
      final client = gateway.createClient(store);
      final result = await client.chat(_request);
      expect(result.succeeded, isTrue, reason: result.detail);
      expect(gateway.refreshes, 1);
      expect(gateway.chatAttempts, 2);
      expect(store.currentAccessToken, isNot(originalToken));

      final storedTokens = AccountAuthTokens.fromJson(
        (await storage.load())!['tokens'] as Map<String, Object?>,
      );
      expect(storedTokens.accessToken, gateway.accessToken);
      expect(storedTokens.refreshToken, gateway.refreshToken);
    },
  );

  test(
    'clears a session when the gateway refuses the refresh after a 401',
    () async {
      final gateway = await _Gateway.start();
      final storage = InMemoryAccountTokenStorage();
      final store = gateway.createStore(storage: storage);
      await store.login(
        email: _user.email,
        codeOrPassword: 'writer-password',
        useCode: false,
      );

      gateway.rejectNextChat = true;
      gateway.rejectRefreshStatus = HttpStatus.unauthorized;
      final client = gateway.createClient(store);
      final result = await client.chat(_request);
      expect(result.failureKind, AppLlmFailureKind.unauthorized);
      expect(gateway.chatAttempts, 1);
      expect(gateway.refreshes, 1);
      expect(store.snapshot.status, AccountAuthStatus.signedOut);
      expect(await storage.load(), isNull);
    },
  );

  test(
    'shares a proactive refresh for concurrent requests within 60 seconds of expiry',
    () async {
      final gateway = await _Gateway.start();
      final store = gateway.createStore();
      gateway.firstTokenLifetime = const Duration(seconds: 59);
      await store.login(email: _user.email, codeOrPassword: _verificationCode);
      final originalToken = store.currentAccessToken;

      final tokens = await Future.wait([
        store.ensureValidAccessToken(),
        store.ensureValidAccessToken(),
      ]);
      expect(gateway.refreshes, 1);
      expect(tokens, [gateway.accessToken, gateway.accessToken]);
      expect(tokens.first, isNot(originalToken));
    },
  );

  test(
    'maps quota rejections in JSON chat and SSE and clears exhausted status on quota refresh',
    () async {
      final gateway = await _Gateway.start();
      final store = gateway.createStore();
      await store.login(email: _user.email, codeOrPassword: _verificationCode);
      final client = gateway.createClient(store);

      gateway.quotaStatus = HttpStatus.tooManyRequests;
      final result = await client.chat(_request);
      expect(result.failureKind, AppLlmFailureKind.rateLimited);
      expect(result.statusCode, 429);
      expect(result.detail, '免费 AI 额度已用完，可切换 AGY ACP 或配置自有 API Key。');
      expect(store.snapshot.status, AccountAuthStatus.quotaExhausted);
      expect(store.snapshot.quotaResetsAtIso, _reset);
      expect(store.isSignedIn, isTrue);

      await store.refreshQuota();
      expect(store.snapshot.status, AccountAuthStatus.signedIn);
      gateway.quotaStatus = HttpStatus.paymentRequired;
      await expectLater(
        client.chatStream(_request),
        emitsError(
          isA<AppLlmStreamException>()
              .having(
                (e) => e.failureKind,
                'kind',
                AppLlmFailureKind.rateLimited,
              )
              .having((e) => e.statusCode, 'status', 402),
        ),
      );
      expect(store.snapshot.status, AccountAuthStatus.quotaExhausted);
    },
  );

  test(
    'changing gateways clears credentials before the client can use the new address',
    () async {
      final first = await _Gateway.start();
      final second = await _Gateway.start();
      final storage = InMemoryAccountTokenStorage();
      final store = first.createStore(storage: storage);
      await store.login(email: _user.email, codeOrPassword: _verificationCode);

      await store.setGatewayBaseUrl(second.url);
      final client = second.createClient(store);
      expect(
        (await client.chat(_request)).failureKind,
        AppLlmFailureKind.unauthorized,
      );
      expect(second.chatAttempts, 0);
      expect(await storage.load(), isNull);

      await store.login(email: _user.email, codeOrPassword: _verificationCode);
      expect((await client.chat(_request)).succeeded, isTrue);
      expect(second.chatAttempts, 1);
      expect(first.chatAttempts, 0);
    },
  );

  for (final (label, theme) in [
    ('light', AppTheme.light),
    ('dark', AppTheme.dark),
  ]) {
    testWidgets('shows sign-in and exhausted quota in $label theme', (
      tester,
    ) async {
      final storage = InMemoryAccountTokenStorage();
      var store = AccountSessionStore(storage: storage);
      var switched = false;
      final app = MaterialApp(
        theme: theme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showAccountAuthDialog(
                context,
                sessionStore: store,
                onSwitchConnectionMode: () => switched = true,
              ),
              child: const Text('打开账号'),
            ),
          ),
        ),
      );
      await tester.pumpWidget(app);
      await tester.tap(find.text('打开账号'));
      await tester.pumpAndSettle();
      expect(find.text('登录账号'), findsOneWidget);
      expect(find.text('发送验证码'), findsOneWidget);
      expect(find.text('项目正文仅存本地，账号仅用于免费 AI 额度鉴权'), findsOneWidget);
      await tester.tap(find.text('注册'));
      await tester.pumpAndSettle();
      expect(find.text('注册账号'), findsOneWidget);
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
      store.dispose();

      final session = AccountSessionSnapshot(
        status: AccountAuthStatus.quotaExhausted,
        gatewayBaseUrl: defaultAccountGatewayBaseUrl,
        user: _user,
        quotaResetsAtIso: _reset,
        quota: FreeQuotaSnapshot(
          plan: 'free',
          dailyLimit: 20,
          dailyUsed: 20,
          remainingTokens: 0,
          resetsAtIso: _reset,
          allowedModels: const ['novel-test'],
        ),
      );
      await storage.save({
        'session': session.toJson(),
        'tokens': const AccountAuthTokens(
          accessToken: 'access.test.token',
          refreshToken: 'refresh.test.token',
          expiresAtMs: 1893542400000,
        ).toJson(),
      });
      store = AccountSessionStore(
        gatewayBaseUrl: defaultAccountGatewayBaseUrl,
        storage: storage,
      );
      addTearDown(store.dispose);
      await tester.tap(find.text('打开账号'));
      await tester.pumpAndSettle();
      expect(find.text(_user.email), findsOneWidget);
      expect(find.text('剩余次数 0 / 20'), findsOneWidget);
      expect(find.textContaining('重置时间'), findsOneWidget);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        0,
      );
      expect(find.text('刷新额度'), findsOneWidget);
      expect(find.text('退出登录'), findsOneWidget);
      await tester.tap(find.text('切换 AI 连接方式'));
      await tester.pumpAndSettle();
      expect(switched, isTrue);
      expect(find.text('n0vel 账号'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('verification code can be sent again after 60 seconds', (
    tester,
  ) async {
    final dio = Dio();
    addTearDown(() => dio.close(force: true));
    var sent = 0;
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          sent++;
          handler.resolve(
            Response<String>(requestOptions: options, statusCode: 200),
          );
        },
      ),
    );
    final store = AccountSessionStore(
      authService: AccountAuthService(
        gatewayBaseUrl: defaultAccountGatewayBaseUrl,
        dio: dio,
      ),
      storage: InMemoryAccountTokenStorage(),
    );
    addTearDown(store.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () =>
                  showAccountAuthDialog(context, sessionStore: store),
              child: const Text('打开账号'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开账号'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, _user.email);
    await tester.pump();
    await tester.tap(find.text('发送验证码'));
    await tester.pumpAndSettle();
    expect(sent, 1);
    expect(find.text('60 秒后重发'), findsOneWidget);
    await tester.pump(const Duration(seconds: 59));
    final coolingDown = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, '1 秒后重发'),
    );
    expect(coolingDown.onPressed, isNull);
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('发送验证码'));
    await tester.pumpAndSettle();
    expect(sent, 2);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
  });

  test('reports gateway send-code failures as typed account errors', () async {
    final gateway = await _Gateway.start();
    final auth = gateway.createAuth();
    await expectLater(
      auth.sendVerificationCode(email: _user.email, purpose: 'invalid'),
      throwsA(
        isA<AccountAuthException>()
            .having((e) => e.code, 'code', 'verification_rate_limited')
            .having((e) => e.statusCode, 'status', 429),
      ),
    );
  });
}

class _LoopbackHttpOverrides extends HttpOverrides {}

class _Gateway {
  _Gateway(this._server);

  final HttpServer _server;
  final verificationPurposes = <String>[];
  var firstTokenLifetime = const Duration(minutes: 30);
  var chatAttempts = 0;
  var refreshes = 0;
  var logouts = 0;
  var rejectNextChat = false;
  var sendMalformedUnauthorizedBody = false;
  int? rejectRefreshStatus;
  var rejectNextQuota = false;
  var quotaRequests = 0;
  var sentSecondChunk = false;
  int? quotaStatus;
  Completer<void>? allowSecondChunk;
  String? accessToken;
  String? refreshToken;
  var _issuedTokens = 0;

  String get url => 'http://127.0.0.1:${_server.port}';

  static Future<_Gateway> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final gateway = _Gateway(server);
    server.listen(gateway._handle);
    addTearDown(() => server.close(force: true));
    return gateway;
  }

  Dio _createDio() {
    final dio = Dio()
      ..httpClientAdapter = IOHttpClientAdapter(
        createHttpClient: () => _LoopbackHttpOverrides().createHttpClient(null),
      );
    addTearDown(() => dio.close(force: true));
    return dio;
  }

  AccountAuthService createAuth() =>
      AccountAuthService(gatewayBaseUrl: url, dio: _createDio());

  N0velManagedLlmClient createClient(AccountSessionStore store) =>
      N0velManagedLlmClient(sessionStore: store, dio: _createDio());

  AccountSessionStore createStore({AccountTokenStorage? storage}) {
    final store = AccountSessionStore(
      authService: createAuth(),
      storage: storage ?? InMemoryAccountTokenStorage(),
    );
    addTearDown(store.dispose);
    return store;
  }

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    final raw = await utf8.decoder.bind(request).join();
    final body = raw.isEmpty ? null : jsonDecode(raw) as Map<String, Object?>;
    final bearer = request.headers.value(HttpHeaders.authorizationHeader);
    final authorized = accessToken != null && bearer == 'Bearer $accessToken';
    switch ((request.method, request.uri.path)) {
      case ('POST', '/v1/auth/send-code'):
        expect(body!['email'], _user.email);
        final purpose = body['purpose'] as String;
        if (purpose == 'invalid') {
          await _json(response, {
            'errorCode': 'verification_rate_limited',
          }, 429);
        } else {
          verificationPurposes.add(purpose);
          await _json(response, {'sent': true});
        }
      case ('POST', '/v1/auth/register') || ('POST', '/v1/auth/login'):
        expect(body!['email'], _user.email);
        if (body.containsKey('password')) {
          expect(body['password'], 'writer-password');
        } else {
          expect(body['code'], _verificationCode);
        }
        await _json(response, {'user': _user.toJson(), ..._issueTokens()});
      case ('POST', '/v1/auth/refresh'):
        refreshes++;
        if (rejectRefreshStatus case final status?) {
          await _json(response, {'errorCode': 'refresh_failed'}, status);
        } else if (refreshToken == null ||
            body!['refreshToken'] != refreshToken) {
          await _json(response, {'errorCode': 'token_revoked'}, 401);
        } else {
          await _json(response, _issueTokens());
        }
      case ('POST', '/v1/auth/logout'):
        expect(authorized, isTrue);
        logouts++;
        refreshToken = null;
        accessToken = null;
        response.statusCode = HttpStatus.noContent;
        await response.close();
      case ('GET', '/v1/account/quota'):
        quotaRequests++;
        expect(authorized, isTrue);
        if (rejectNextQuota) {
          rejectNextQuota = false;
          await _json(response, {'errorCode': 'token_expired'}, 401);
          return;
        }
        await _json(response, {
          'plan': 'free',
          'dailyLimit': 20,
          'dailyUsed': 2,
          'remainingTokens': 2400,
          'resetsAt': _reset,
          'allowedModels': ['novel-test'],
        });
      case ('POST', '/v1/ai/chat/completions'):
        chatAttempts++;
        if (!authorized || rejectNextChat) {
          rejectNextChat = false;
          if (sendMalformedUnauthorizedBody) {
            response.statusCode = 401;
            response.add([0xff]);
            await response.close();
          } else {
            await _json(response, {'errorCode': 'token_expired'}, 401);
          }
        } else if (quotaStatus case final status?) {
          await _json(response, {
            'errorCode': 'quota_exceeded',
            'resetsAt': _reset,
          }, status);
        } else {
          expect(body!['model'], 'novel-test');
          expect(body['messages'], [
            {'role': 'user', 'content': '续写'},
          ]);
          if (body['stream'] == true) {
            response.headers.contentType = ContentType(
              'text',
              'event-stream',
              charset: 'utf-8',
            );
            response.bufferOutput = false;
            _writeChunk(response, '你好，');
            await response.flush();
            if (allowSecondChunk case final gate?) await gate.future;
            sentSecondChunk = true;
            _writeChunk(response, ' 作者！');
            response.write('data: [DONE]\n\n');
            await response.close();
          } else {
            await _json(response, {
              'id': 'json-completion-1',
              'model': 'novel-test',
              'choices': [
                {
                  'message': {'content': '你好，作者！'},
                },
              ],
              'usage': {
                'prompt_tokens': 3,
                'completion_tokens': 4,
                'total_tokens': 7,
              },
            });
          }
        }
      default:
        await _json(response, {
          'errorCode': 'route_not_found',
          'message': '${request.method} ${request.uri.path}',
        }, 404);
    }
  }

  Map<String, Object?> _issueTokens() {
    _issuedTokens++;
    accessToken = 'access.test.jwt-$_issuedTokens';
    refreshToken = 'refresh.test.jwt-$_issuedTokens';
    final lifetime = _issuedTokens == 1
        ? firstTokenLifetime
        : const Duration(minutes: 30);
    return {
      'accessToken': accessToken,
      'refreshToken': refreshToken,
      'expiresAt': DateTime.now().toUtc().add(lifetime).toIso8601String(),
    };
  }

  void _writeChunk(HttpResponse response, String text) {
    final chunk = {
      'error': null,
      'id': 'stream-completion-1',
      'model': 'novel-test',
      if (text == ' 作者！')
        'usage': {
          'prompt_tokens': 3,
          'completion_tokens': 4,
          'total_tokens': 7,
        },
      'choices': [
        {
          'delta': {'content': text},
        },
      ],
    };
    response.write('data: ${jsonEncode(chunk)}\n\n');
  }

  Future<void> _json(
    HttpResponse response,
    Map<String, Object?> body, [
    int status = HttpStatus.ok,
  ]) async {
    response.statusCode = status;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(body));
    await response.close();
  }
}
