import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/app/widgets/app_loading_state.dart';
import 'package:novel_writer/app/widgets/desktop_shell.dart';

void main() {
  group('AppLoadingIndicator', () {
    testWidgets('renders a CircularProgressIndicator', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(body: AppLoadingIndicator()),
        ),
      );

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('uses primary color from DesktopPalette', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(body: AppLoadingIndicator()),
        ),
      );

      final indicator = tester.widget<CircularProgressIndicator>(
        find.byType(CircularProgressIndicator),
      );
      expect(indicator.color, appPrimaryColor);
    });

    testWidgets('inline variant is smaller than overlay variant', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: const Column(
            children: [
              AppLoadingIndicator(variant: AppLoadingVariant.inline),
              AppLoadingIndicator(variant: AppLoadingVariant.overlay),
            ],
          ),
        ),
      );

      final boxes = tester.widgetList<SizedBox>(find.byType(SizedBox));
      final inline = boxes.firstWhere((b) => b.width == 16);
      final overlay = boxes.firstWhere((b) => b.width == 36);
      expect(inline, isNotNull);
      expect(overlay, isNotNull);
    });
  });

  group('AppLoadingButton', () {
    testWidgets('renders child text when not loading', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: AppLoadingButton(onPressed: () {}, child: const Text('Save')),
          ),
        ),
      );

      expect(find.text('Save'), findsOneWidget);
      expect(find.byType(AppLoadingIndicator), findsNothing);
    });

    testWidgets('renders spinner and disables button when loading', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(
            body: AppLoadingButton(
              onPressed: null,
              isLoading: true,
              child: Text('Save'),
            ),
          ),
        ),
      );

      expect(find.text('Save'), findsNothing);
      expect(find.byType(AppLoadingIndicator), findsOneWidget);

      final button = tester.widget<FilledButton>(find.byType(FilledButton));
      expect(button.onPressed, isNull);
    });

    testWidgets('calls onPressed when tapped and not loading', (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: AppLoadingButton(
              onPressed: () => tapped = true,
              child: const Text('Save'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Save'));
      await tester.pump();
      expect(tapped, isTrue);
    });
  });
}
