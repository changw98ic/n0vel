import 'package:flutter/widgets.dart';

Widget buildPathImage(
  String path, {
  BoxFit fit = BoxFit.cover,
  ImageErrorWidgetBuilder? errorBuilder,
}) {
  return Image.network(path, fit: fit, errorBuilder: errorBuilder);
}

ImageProvider<Object> buildPathImageProvider(String path) {
  return NetworkImage(path);
}
