final class AcpProbeResult {
  const AcpProbeResult({
    required this.available,
    this.executablePath,
    this.authenticated,
    this.models = const [],
    this.detail,
  });

  final bool available;
  final String? executablePath;
  final bool? authenticated;
  final List<String> models;
  final String? detail;
}
