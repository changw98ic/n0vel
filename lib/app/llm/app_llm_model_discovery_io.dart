import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'app_llm_model_discovery.dart';

Future<AppLlmModelDiscoveryResult> discoverAvailableModelsPlatform({
  required String baseUrl,
  String apiKey = '',
  Duration timeout = const Duration(seconds: 10),
}) async {
  final trimmed = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
  final uri = Uri.tryParse('$trimmed/models');
  if (trimmed.isEmpty ||
      uri == null ||
      !uri.hasScheme ||
      (uri.scheme != 'http' && uri.scheme != 'https')) {
    return const AppLlmModelDiscoveryResult(
      errorMessage: '请先填写有效的 http/https 接口地址。',
    );
  }

  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final request = await client.getUrl(uri).timeout(timeout);
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    final trimmedKey = apiKey.trim();
    if (trimmedKey.isNotEmpty) {
      request.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer $trimmedKey',
      );
    }
    final response = await request.close().timeout(timeout);
    final body = await utf8.decoder.bind(response).join().timeout(timeout);
    if (response.statusCode == 401 || response.statusCode == 403) {
      return const AppLlmModelDiscoveryResult(
        errorMessage: '密钥无效或无权限拉取模型列表（HTTP 401/403）。',
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return AppLlmModelDiscoveryResult(
        errorMessage: '接口返回 HTTP ${response.statusCode}，未能自动发现模型。',
      );
    }
    final decoded = jsonDecode(body);
    final models = parseDiscoveredModelIds(decoded);
    if (models.isEmpty) {
      return const AppLlmModelDiscoveryResult(
        errorMessage: '已连通接口，但未返回可用模型列表，请手动填写模型名。',
      );
    }
    return AppLlmModelDiscoveryResult(models: models);
  } on TimeoutException {
    return const AppLlmModelDiscoveryResult(
      errorMessage: '拉取模型列表超时，请检查网络或接口地址。',
    );
  } on SocketException catch (e) {
    return AppLlmModelDiscoveryResult(errorMessage: '无法连接模型服务（${e.message}）。');
  } on FormatException {
    return const AppLlmModelDiscoveryResult(
      errorMessage: '接口返回格式不是有效的 JSON 模型列表。',
    );
  } finally {
    client.close(force: true);
  }
}
