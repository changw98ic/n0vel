import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import 'app/app.dart';
import 'core/config/app_env.dart';
import 'core/platform/platform_window.dart';
import 'core/services/writer_guidance_loader.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppEnv.load();
  final guidanceLoader = WriterGuidanceLoader();
  final guidanceValidation = await guidanceLoader.validateIndex();
  if (!guidanceValidation.isValid || guidanceValidation.warnings.isNotEmpty) {
    debugPrint('[WriterGuidance] $guidanceValidation');
  }
  if (!kIsWeb) {
    await configureAppWindow();
  }
  await ScreenUtil.ensureScreenSize();
  runApp(
    ScreenUtilInit(
      designSize: const Size(1920, 1080),
      minTextAdapt: true,
      builder: (context, child) => const WritingAssistantApp(),
    ),
  );
}
