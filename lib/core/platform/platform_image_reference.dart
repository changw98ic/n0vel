import 'platform_image_reference_stub.dart'
    if (dart.library.html) 'platform_image_reference_web.dart'
    if (dart.library.io) 'platform_image_reference_io.dart'
    as image_ref;

Future<String> makePersistableImageReference({
  required String path,
  required Future<List<int>> Function() readBytes,
  String? fileName,
}) {
  return image_ref.makePersistableImageReference(
    path: path,
    readBytes: readBytes,
    fileName: fileName,
  );
}
