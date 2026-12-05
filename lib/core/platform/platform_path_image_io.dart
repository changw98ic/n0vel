import 'dart:io';

import 'package:flutter/widgets.dart';

Widget buildPathImage(
  String path, {
  BoxFit fit = BoxFit.cover,
  ImageErrorWidgetBuilder? errorBuilder,
}) {
  return Image.file(File(path), fit: fit, errorBuilder: errorBuilder);
}

ImageProvider<Object> buildPathImageProvider(String path) {
  return FileImage(File(path));
}
