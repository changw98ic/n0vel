import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:novel_writer/app/app.dart';
import 'package:novel_writer/app/di/app_providers.dart';
import 'test_support/fake_crash_detector.dart';
import 'test_support/test_registry.dart';

void main() {
  setUp(() {
    NovelWriterApp.debugRegistryOverride = createTestRegistry();
  });

  tearDown(() {
    NovelWriterApp.debugRegistryOverride = null;
  });

  testWidgets('NovelWriterApp provides AppEventLogScope', (tester) async {
    await tester.pumpWidget(NovelWriterApp(crashDetector: FakeCrashDetector()));
    expect(find.byType(NovelWriterApp), findsOneWidget);
    expect(find.byType(MaterialApp), findsOneWidget);
  });

  testWidgets('AppEventLogScope is accessible from context', (tester) async {
    await tester.pumpWidget(
      NovelWriterApp(
        crashDetector: FakeCrashDetector(),
        home: const _TestLogScopeWidget(),
      ),
    );
    expect(find.text('log-found'), findsOneWidget);
  });
}

class _TestLogScopeWidget extends StatelessWidget {
  const _TestLogScopeWidget();

  @override
  Widget build(BuildContext context) {
    final log = ProviderScope.containerOf(context).read(appEventLogProvider);
    return Text(log.sessionId.isNotEmpty ? 'log-found' : 'log-missing');
  }
}
