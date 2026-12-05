import 'platform_path_image_stub.dart'
    if (dart.library.html) 'platform_path_image_web.dart'
    if (dart.library.io) 'platform_path_image_io.dart'
    as path_image;

import 'package:flutter/widgets.dart';

Widget buildPathImage(
  String path, {
  BoxFit fit = BoxFit.cover,
  ImageErrorWidgetBuilder? errorBuilder,
}) {
  return path_image.buildPathImage(path, fit: fit, errorBuilder: errorBuilder);
}

ImageProvider<Object> buildPathImageProvider(String path) {
  return path_image.buildPathImageProvider(path);
}
