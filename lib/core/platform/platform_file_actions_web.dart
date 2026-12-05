import 'dart:convert';
import 'dart:typed_data';
import 'dart:html' as html;

Future<String> saveTextFile({
  required String fileName,
  required String content,
  String? subdirectory,
}) async {
  _triggerDownload(
    fileName: fileName,
    bytes: Uint8List.fromList(utf8.encode(content)),
    mimeType: 'text/plain;charset=utf-8',
  );
  return fileName;
}

Future<String> saveBinaryFile({
  required String fileName,
  required List<int> bytes,
  String? subdirectory,
  String? mimeType,
}) async {
  _triggerDownload(
    fileName: fileName,
    bytes: Uint8List.fromList(bytes),
    mimeType: mimeType ?? 'application/octet-stream',
  );
  return fileName;
}

Future<List<int>?> readBytesFromPath(String path) async {
  if (!path.startsWith('data:')) {
    return null;
  }
  return UriData.parse(path).contentAsBytes();
}

void _triggerDownload({
  required String fileName,
  required Uint8List bytes,
  required String mimeType,
}) {
  final blob = html.Blob([bytes], mimeType);
  final url = html.Url.createObjectUrlFromBlob(blob);
  final anchor = html.AnchorElement(href: url)
    ..download = fileName
    ..style.display = 'none';
  html.document.body?.children.add(anchor);
  anchor.click();
  anchor.remove();
  html.Url.revokeObjectUrl(url);
}
