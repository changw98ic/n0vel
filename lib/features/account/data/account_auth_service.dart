import 'dart:convert';

import 'package:dio/dio.dart';

import '../../../app/llm/app_llm_client_types.dart';
import '../domain/account_models.dart';

class AccountAuthException implements Exception {
  const AccountAuthException({
    required this.code,
    required this.message,
    this.statusCode,
    this.resetsAtIso,
  });

  factory AccountAuthException.fromHttp(int? statusCode, Object? body) {
    Object? data = body;
    if (body is String && body.trimLeft().startsWith('{')) {
      try {
        data = jsonDecode(body);
      } on FormatException {
        return AccountAuthException(
          code: 'invalid_response',
          message: '账号网关返回了无法读取的错误信息。',
          statusCode: statusCode,
        );
      }
    }
    final fields = data is Map<String, Object?> ? data : null;
    final code = fields?['errorCode'];
    final message = fields?['message'];
    final resetsAt = fields?['resetsAt'];
    return AccountAuthException(
      code: code is String ? code : 'http_error',
      message: message is String && message.isNotEmpty
          ? message
          : switch (statusCode) {
              401 => '账号会话无效，请重新登录。',
              429 => '请求过于频繁，请稍后再试。',
              _ => '账号网关请求失败（HTTP $statusCode）。',
            },
      statusCode: statusCode,
      resetsAtIso: resetsAt is String ? resetsAt : null,
    );
  }

  factory AccountAuthException.fromDio(DioException error) {
    final response = error.response;
    if (error.type == DioExceptionType.badResponse && response != null) {
      return AccountAuthException.fromHttp(response.statusCode, response.data);
    }
    return switch (error.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout => const AccountAuthException(
        code: 'timeout',
        message: '连接账号网关超时。',
      ),
      _ => const AccountAuthException(
        code: 'network_error',
        message: '无法连接账号网关。',
      ),
    };
  }

  final String code;
  final String message;
  final int? statusCode;
  final String? resetsAtIso;

  @override
  String toString() => message;
}

String normalizeAccountGatewayBaseUrl(String url) {
  final uri = Uri.tryParse(url.trim());
  if (uri == null ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    throw ArgumentError('账号网关地址无效。');
  }
  const loopbackHosts = {'localhost', '127.0.0.1', '::1'};
  if (uri.scheme != 'https' &&
      !(uri.scheme == 'http' && loopbackHosts.contains(uri.host))) {
    throw ArgumentError('账号网关须使用 HTTPS。本机测试地址可以使用 HTTP。');
  }
  return uri.toString().replaceFirst(RegExp(r'/+$'), '');
}

class AccountAuthService {
  AccountAuthService({required String gatewayBaseUrl, Dio? dio})
    : gatewayBaseUrl = normalizeAccountGatewayBaseUrl(gatewayBaseUrl),
      _dio = dio ?? Dio();

  final String gatewayBaseUrl;
  final Dio _dio;

  AccountAuthService forGateway(String url) =>
      AccountAuthService(gatewayBaseUrl: url, dio: _dio);

  Future<void> sendVerificationCode({
    required String email,
    required String purpose,
  }) async {
    await _request(
      'POST',
      '/v1/auth/send-code',
      data: {'email': email, 'purpose': purpose},
    );
  }

  Future<({N0velUserProfile user, AccountAuthTokens tokens})> register({
    required String email,
    required String code,
    String? password,
  }) => _authenticate('/v1/auth/register', {
    'email': email,
    'code': code,
    'password': ?password,
  });

  Future<({N0velUserProfile user, AccountAuthTokens tokens})> login({
    required String email,
    required String codeOrPassword,
    bool useCode = true,
  }) => _authenticate('/v1/auth/login', {
    'email': email,
    (useCode ? 'code' : 'password'): codeOrPassword,
  });

  Future<AccountAuthTokens> refresh({required String refreshToken}) => _read(
    'POST',
    '/v1/auth/refresh',
    _decodeTokens,
    data: {'refreshToken': refreshToken},
  );

  Future<void> logout({required String accessToken}) async {
    await _request('POST', '/v1/auth/logout', accessToken: accessToken);
  }

  Future<FreeQuotaSnapshot> fetchQuota({required String accessToken}) => _read(
    'GET',
    '/v1/account/quota',
    (json) =>
        FreeQuotaSnapshot.fromJson({...json, 'resetsAtIso': json['resetsAt']}),
    accessToken: accessToken,
  );

  Future<({N0velUserProfile user, AccountAuthTokens tokens})> _authenticate(
    String path,
    Map<String, Object?> data,
  ) => _read('POST', path, (json) {
    final user = json['user'];
    if (user is! Map<String, Object?>) {
      throw const FormatException('账号网关缺少账号资料。');
    }
    return (user: N0velUserProfile.fromJson(user), tokens: _decodeTokens(json));
  }, data: data);

  AccountAuthTokens _decodeTokens(Map<String, Object?> json) {
    final expiresAtMs = switch (json['expiresAt']) {
      final int value => value,
      final String value => DateTime.tryParse(value)?.millisecondsSinceEpoch,
      _ => null,
    };
    return AccountAuthTokens.fromJson({...json, 'expiresAtMs': expiresAtMs});
  }

  Future<T> _read<T>(
    String method,
    String path,
    T Function(Map<String, Object?>) decode, {
    Map<String, Object?>? data,
    String? accessToken,
  }) async {
    final response = await _request(
      method,
      path,
      data: data,
      accessToken: accessToken,
    );
    try {
      final json = jsonDecode(response.data ?? '');
      if (json is! Map<String, Object?>) {
        throw const FormatException('账号网关应返回 JSON 对象。');
      }
      return decode(json);
    } on FormatException catch (error) {
      throw AccountAuthException(
        code: 'invalid_response',
        message: error.source == null ? error.message : '账号网关返回了无效的 JSON。',
        statusCode: response.statusCode,
      );
    }
  }

  Future<Response<String>> _request(
    String method,
    String path, {
    Map<String, Object?>? data,
    String? accessToken,
  }) async {
    const timeout = AppLlmTimeoutConfig.quickChat;
    final options =
        Options(
              method: method,
              contentType: Headers.jsonContentType,
              headers: {
                if (accessToken != null) 'Authorization': 'Bearer $accessToken',
              },
              sendTimeout: Duration(milliseconds: timeout.sendTimeoutMs),
              receiveTimeout: Duration(milliseconds: timeout.receiveTimeoutMs),
              responseType: ResponseType.plain,
              followRedirects: false,
              validateStatus: (status) =>
                  status != null && status >= 200 && status < 300,
            )
            .compose(_dio.options, '$gatewayBaseUrl$path', data: data)
            .copyWith(
              connectTimeout: Duration(milliseconds: timeout.connectTimeoutMs),
            );
    try {
      return await _dio.fetch<String>(options);
    } on DioException catch (error) {
      throw AccountAuthException.fromDio(error);
    }
  }
}
