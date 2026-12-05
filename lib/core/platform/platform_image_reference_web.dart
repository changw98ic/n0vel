Future<String> makePersistableImageReference({
  required String path,
  required Future<List<int>> Function() readBytes,
  String? fileName,
}) async {
  final bytes = await readBytes();
  return UriData.fromBytes(
    bytes,
    mimeType: _inferMimeType(fileName ?? path),
  ).toString();
}

String _inferMimeType(String source) {
  final lower = source.toLowerCase();
  if (lower.endsWith('.png')) return 'image/png';
  if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
  if (lower.endsWith('.gif')) return 'image/gif';
  if (lower.endsWith('.webp')) return 'image/webp';
  return 'image/png';
}
