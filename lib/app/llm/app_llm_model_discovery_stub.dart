import 'app_llm_model_discovery.dart';

Future<AppLlmModelDiscoveryResult> discoverAvailableModelsPlatform({
  required String baseUrl,
  String apiKey = '',
  Duration timeout = const Duration(seconds: 10),
}) async {
  return const AppLlmModelDiscoveryResult(errorMessage: '当前运行环境不支持直接拉取远程模型列表。');
}
