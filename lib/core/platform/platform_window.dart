import 'platform_window_stub.dart'
    if (dart.library.io) 'platform_window_io.dart'
    as platform_window;

import 'package:flutter/material.dart';

Future<void> configureAppWindow() => platform_window.configureAppWindow();

Widget buildPlatformWindowCaption({required Brightness brightness}) {
  return platform_window.buildPlatformWindowCaption(brightness: brightness);
}
