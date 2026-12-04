import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/di/app_providers.dart';
import 'package:novel_writer/app/di/core_registrations.dart';
import 'package:novel_writer/app/llm/acp/acp_process_manager.dart';
import 'package:novel_writer/app/state/app_settings_storage.dart';
import 'package:novel_writer/app/state/app_settings_store.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/main.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'test_support/test_registry.dart';

void main() {
  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
  });

  test('first-launch selection is persisted and reused on restart', () async {
    final storage = InMemoryAppSettingsStorage();
    final first = AppSettingsStore(
      storage: storage,
      discoverAcpAgent: () async => AcpAgent.openCode,
    );
    addTearDown(first.dispose);
    final selected = Completer<void>();
    first.addListener(() {
      if (first.snapshot.aiConnectionMode == AiConnectionMode.acp) {
        selected.complete();
      }
    });
    await selected.future;
    expect((await storage.load())?['acpAgent'], 'openCode');

    final restored = Completer<void>();
    final second = AppSettingsStore(
      storage: storage,
      discoverAcpAgent: () async =>
          fail('Existing settings should skip discovery'),
    );
    addTearDown(second.dispose);
    second.addListener(restored.complete);
    await restored.future;
    expect(second.snapshot.acpAgent, AcpAgent.openCode);
  });

  test(
    'a manual connection choice wins over a pending first-launch probe',
    () async {
      final probe = Completer<AcpAgent?>();
      final started = Completer<void>();
      final store = AppSettingsStore(
        storage: InMemoryAppSettingsStorage(),
        discoverAcpAgent: () {
          started.complete();
          return probe.future;
        },
      );
      addTearDown(store.dispose);
      await started.future;
      await store.setAiConnectionMode(AiConnectionMode.n0velAccountFree);
      probe.complete(AcpAgent.codex);
      await Future<void>.delayed(Duration.zero);
      expect(
        store.snapshot.aiConnectionMode,
        AiConnectionMode.n0velAccountFree,
      );
    },
  );
  test(
    'probes agents in exact requested order and selects first authenticated',
    () async {
      final checked = <AcpAgent>[];
      final chosen = await discoverFirstReadyAcpAgent((agent) async {
        checked.add(agent);
        return switch (agent) {
          AcpAgent.agy => const AcpProbeResult(available: false),
          AcpAgent.workBuddy => const AcpProbeResult(
            available: true,
            detail: 'Invalid reply',
          ),
          AcpAgent.deepSeekHarness => const AcpProbeResult(
            available: true,
            authenticated: false,
          ),
          _ => const AcpProbeResult(available: true, authenticated: true),
        };
      }, shouldContinue: () => true);
      expect(chosen, AcpAgent.qoder);
      expect(checked, [
        AcpAgent.agy,
        AcpAgent.workBuddy,
        AcpAgent.deepSeekHarness,
        AcpAgent.qoder,
      ]);
      expect(AcpAgent.values, [
        AcpAgent.agy,
        AcpAgent.workBuddy,
        AcpAgent.deepSeekHarness,
        AcpAgent.qoder,
        AcpAgent.codex,
        AcpAgent.claudeCode,
        AcpAgent.openCode,
        AcpAgent.cursor,
      ]);
    },
  );

  test(
    're-runs startup discovery on next launch when only non-AI settings were saved',
    () async {
      final storage = InMemoryAppSettingsStorage();
      final first = AppSettingsStore(
        storage: storage,
        discoverAcpAgent: () async => null,
      );
      addTearDown(first.dispose);
      await first.setThemePreference(AppThemePreference.dark);

      final secondProbed = Completer<void>();
      final second = AppSettingsStore(
        storage: storage,
        discoverAcpAgent: () async {
          secondProbed.complete();
          return AcpAgent.codex;
        },
      );
      addTearDown(second.dispose);
      await secondProbed.future;
      await Future<void>.delayed(Duration.zero);
      expect(second.snapshot.aiConnectionMode, AiConnectionMode.acp);
      expect(second.snapshot.acpAgent, AcpAgent.codex);
      expect(
        second.startupDiscoveryState.phase,
        AcpStartupDiscoveryPhase.configured,
      );
    },
  );

  testWidgets(
    'homepage floating card shows probing, configured, and notFound',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final probeStarted = Completer<void>();
      final probeGate = Completer<AcpAgent?>();
      late AppSettingsStore store;
      store = AppSettingsStore(
        storage: InMemoryAppSettingsStorage(),
        discoverAcpAgent: () {
          store.reportStartupDiscoveryProbing(AcpAgent.agy);
          if (!probeStarted.isCompleted) probeStarted.complete();
          return probeGate.future;
        },
      );
      final registry = createTestRegistry()..registerSingleton(store);
      addTearDown(registry.disposeAll);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [serviceRegistryProvider.overrideWithValue(registry)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const ProjectListPage(uiState: ProjectListUiState.empty),
          ),
        ),
      );
      await tester.runAsync(() => probeStarted.future);
      await tester.pump();
      await tester.pump();

      expect(
        store.startupDiscoveryState.phase,
        AcpStartupDiscoveryPhase.probing,
      );
      expect(
        find.byKey(ProjectListPage.startupDiscoveryCardKey),
        findsOneWidget,
      );
      expect(find.text('正在自动探测本地 AI Agent'), findsOneWidget);
      expect(find.textContaining('正在探测 AGY'), findsOneWidget);

      probeGate.complete(null);
      await tester.pumpAndSettle();

      expect(find.text('未发现可用的本地 AI Agent'), findsOneWidget);
      expect(find.text('去手动配置'), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    },
  );

  test('stops probing when the user configures a connection', () async {
    final checked = <AcpAgent>[];
    final chosen = await discoverFirstReadyAcpAgent((agent) async {
      checked.add(agent);
      return const AcpProbeResult(available: false);
    }, shouldContinue: () => checked.isEmpty);
    expect(checked, [AcpAgent.agy]);
    expect(chosen, isNull);
  });
}
