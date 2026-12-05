import 'dart:typed_data';

import 'package:flutter/widgets.dart';

Widget buildPathImage(
  String path, {
  BoxFit fit = BoxFit.cover,
  ImageErrorWidgetBuilder? errorBuilder,
}) {
  if (path.startsWith('data:')) {
    return Image.memory(
      Uint8List.fromList(UriData.parse(path).contentAsBytes()),
      fit: fit,
      errorBuilder: errorBuilder,
    );
  }
  return Image.network(path, fit: fit, errorBuilder: errorBuilder);
}

ImageProvider<Object> buildPathImageProvider(String path) {
  if (path.startsWith('data:')) {
    return MemoryImage(
      Uint8List.fromList(UriData.parse(path).contentAsBytes()),
    );
  }
  return NetworkImage(path);
}
