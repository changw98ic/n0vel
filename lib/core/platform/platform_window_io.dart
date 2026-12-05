import 'dart:io';

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

Future<void> configureAppWindow() async {
  if (!Platform.isWindows) {
    return;
  }

  await windowManager.ensureInitialized();
  const windowOptions = WindowOptions(
    size: Size(1440, 920),
    minimumSize: Size(1180, 760),
    center: true,
    backgroundColor: Color(0xFFF6F4EF),
    title: '写作助手',
    titleBarStyle: TitleBarStyle.hidden,
  );
  await windowManager.waitUntilReadyToShow(windowOptions, () async {
    await windowManager.show();
    await windowManager.focus();
  });
}

Widget buildPlatformWindowCaption({required Brightness brightness}) {
  return WindowCaption(
    brightness: brightness,
    backgroundColor: Colors.transparent,
    title: const SizedBox.shrink(),
  );
}
