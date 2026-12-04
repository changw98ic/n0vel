import 'app_llm_model_discovery_stub.dart'
    if (dart.library.io) 'app_llm_model_discovery_io.dart'
    as platform;

class AppLlmModelDiscoveryResult {
  const AppLlmModelDiscoveryResult({
    this.models = const <String>[],
    this.errorMessage,
  });

  final List<String> models;
  final String? errorMessage;

  bool get succeeded => errorMessage == null;
}

typedef AppLlmModelDiscoverer =
    Future<AppLlmModelDiscoveryResult> Function({
      required String baseUrl,
      String apiKey,
      Duration timeout,
    });

AppLlmModelDiscoverer? debugAppLlmModelDiscovererOverride;

Future<AppLlmModelDiscoveryResult> discoverAvailableModels({
  required String baseUrl,
  String apiKey = '',
  Duration timeout = const Duration(seconds: 10),
}) {
  final override = debugAppLlmModelDiscovererOverride;
  if (override != null) {
    return override(baseUrl: baseUrl, apiKey: apiKey, timeout: timeout);
  }
  return platform.discoverAvailableModelsPlatform(
    baseUrl: baseUrl,
    apiKey: apiKey,
    timeout: timeout,
  );
}

List<String> parseDiscoveredModelIds(Object? decoded) {
  final ids = <String>{};
  if (decoded is Map) {
    final data = decoded['data'];
    if (data is List) {
      for (final item in data) {
        if (item is Map && item['id'] is String) {
          final id = (item['id'] as String).trim();
          if (id.isNotEmpty) ids.add(id);
        }
      }
    }
    final models = decoded['models'];
    if (models is List) {
      for (final item in models) {
        if (item is Map) {
          final raw = (item['id'] ?? item['name']) as Object?;
          if (raw is String && raw.trim().isNotEmpty) {
            ids.add(raw.trim());
          }
        } else if (item is String && item.trim().isNotEmpty) {
          ids.add(item.trim());
        }
      }
    }
  }
  final sorted = ids.toList()..sort();
  return sorted;
}
