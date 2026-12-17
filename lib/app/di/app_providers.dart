import '../../features/workbench/data/chapter_quality_engine.dart';
import '../../features/workbench/data/chapter_quality_report_store.dart';
import '../../features/workbench/data/dialogue_speaker_store.dart';
import '../../features/workbench/data/quick_mark_store.dart';
import '../../features/workbench/data/story_context_index_service.dart';
import '../../features/workbench/data/sub_scene_store.dart';
import '../../features/workbench/domain/local_fast_proofreader.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/account/data/account_session_store.dart';
import '../../features/author_feedback/data/author_feedback_store.dart';
import '../../features/review_tasks/data/review_task_store.dart';
import '../../features/writing_stats/data/writing_stats_store.dart';
import '../events/app_event_bus.dart';
import '../logging/app_event_log.dart';
import '../llm/acp/acp_process_manager.dart';
import 'acp_process_managers.dart';
import '../llm/app_llm_client.dart';
import '../llm/app_llm_request_pool.dart';
import '../state/app_ai_history_store.dart';
import '../state/app_draft_store.dart';
import '../state/app_scene_context_store.dart';
import '../state/app_settings_store.dart';
import '../state/app_simulation_store.dart';
import '../state/app_version_store.dart';
import '../state/app_workspace_store.dart';
import '../state/story_generation_run_store.dart';
import '../state/story_generation_store.dart';
import '../state/story_outline_store.dart';
import '../state/story_arc_store.dart';
import 'service_registry.dart';

/// Root provider that holds the [ServiceRegistry] reference.
/// Will be removed once all stores are native Riverpod providers.
final serviceRegistryProvider = Provider<ServiceRegistry>((ref) {
  throw StateError('serviceRegistryProvider not overridden in ProviderScope');
});

// -- Infrastructure providers --

final appEventBusProvider = Provider<AppEventBus>((ref) {
  return ref.watch(serviceRegistryProvider).resolve<AppEventBus>();
});

final appEventLogProvider = Provider<AppEventLog>((ref) {
  return ref.watch(serviceRegistryProvider).resolve<AppEventLog>();
});

final appLlmClientProvider = Provider<AppLlmClient>((ref) {
  return ref.watch(serviceRegistryProvider).resolve<AppLlmClient>();
});

final acpProbeManagerProvider = Provider.family<AcpProcessManager, AcpAgent>((
  ref,
  agent,
) {
  return ref
      .watch(serviceRegistryProvider)
      .resolve<AcpProcessManagers>()[agent];
});

final appLlmRequestPoolProvider = Provider<AppLlmRequestPool>((ref) {
  return ref.watch(serviceRegistryProvider).resolve<AppLlmRequestPool>();
});

// -- Core store providers --

/// Exposes a registry-owned [Listenable] store through [NotifierProvider].
/// The store mutates in place, so its notifications propagate even when the
/// instance stays the same.
class RegistryStoreNotifier<T extends Listenable> extends Notifier<T> {
  @override
  T build() {
    final store = ref.watch(serviceRegistryProvider).resolve<T>();
    void listener() => state = store;
    store.addListener(listener);
    ref.onDispose(() => store.removeListener(listener));
    return store;
  }

  @override
  bool updateShouldNotify(T previous, T next) => true;
}

NotifierProvider<RegistryStoreNotifier<T>, T>
_storeProvider<T extends Listenable>() =>
    NotifierProvider(RegistryStoreNotifier<T>.new);

final appWorkspaceStoreProvider = _storeProvider<AppWorkspaceStore>();

final appSettingsStoreProvider = _storeProvider<AppSettingsStore>();

final accountSessionStoreProvider = _storeProvider<AccountSessionStore>();

final appDraftStoreProvider = _storeProvider<AppDraftStore>();

final appVersionStoreProvider = _storeProvider<AppVersionStore>();

final appAiHistoryStoreProvider = _storeProvider<AppAiHistoryStore>();

final appSceneContextStoreProvider = _storeProvider<AppSceneContextStore>();

final appSimulationStoreProvider = _storeProvider<AppSimulationStore>();

final storyOutlineStoreProvider = _storeProvider<StoryOutlineStore>();

final storyGenerationStoreProvider = _storeProvider<StoryGenerationStore>();

final storyArcStoreProvider = _storeProvider<StoryArcStore>();

// -- Feature store providers --

final authorFeedbackStoreProvider = _storeProvider<AuthorFeedbackStore>();

final reviewTaskStoreProvider = _storeProvider<ReviewTaskStore>();

final storyGenerationRunStoreProvider =
    _storeProvider<StoryGenerationRunStore>();

// -- Writing stats store provider --

final writingStatsStoreProvider = _storeProvider<WritingStatsStore>();

final quickMarkStoreProvider = _storeProvider<QuickMarkStore>();

final subSceneStoreProvider = _storeProvider<SubSceneStore>();

final dialogueSpeakerStoreProvider = _storeProvider<DialogueSpeakerStore>();

final chapterQualityReportStoreProvider =
    _storeProvider<ChapterQualityReportStore>();

final localFastProofreaderProvider = Provider<LocalFastProofreader>(
  (ref) => ref.watch(serviceRegistryProvider).resolve<LocalFastProofreader>(),
);

final storyContextIndexServiceProvider = Provider<StoryContextIndexService>(
  (ref) =>
      ref.watch(serviceRegistryProvider).resolve<StoryContextIndexService>(),
);

final chapterQualityEngineProvider = Provider<ChapterQualityEngine>(
  (ref) => ref.watch(serviceRegistryProvider).resolve<ChapterQualityEngine>(),
);
