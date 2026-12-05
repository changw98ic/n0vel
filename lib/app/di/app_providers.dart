import '../../features/workbench/data/chapter_quality_engine.dart';
import '../../features/workbench/data/chapter_quality_report_store.dart';
import '../../features/workbench/data/dialogue_speaker_store.dart';
import '../../features/workbench/data/quick_mark_store.dart';
import '../../features/workbench/data/story_context_index_service.dart';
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
import '../plugins/workbench_plugin_host.dart';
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
abstract class RegistryStoreNotifier<T extends Listenable> extends Notifier<T> {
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

class AppWorkspaceStoreNotifier
    extends RegistryStoreNotifier<AppWorkspaceStore> {}

class AppSettingsStoreNotifier
    extends RegistryStoreNotifier<AppSettingsStore> {}

class AccountSessionStoreNotifier
    extends RegistryStoreNotifier<AccountSessionStore> {}

class AppDraftStoreNotifier extends RegistryStoreNotifier<AppDraftStore> {}

class AppVersionStoreNotifier extends RegistryStoreNotifier<AppVersionStore> {}

class AppAiHistoryStoreNotifier
    extends RegistryStoreNotifier<AppAiHistoryStore> {}

class AppSceneContextStoreNotifier
    extends RegistryStoreNotifier<AppSceneContextStore> {}

class AppSimulationStoreNotifier
    extends RegistryStoreNotifier<AppSimulationStore> {}

class StoryOutlineStoreNotifier
    extends RegistryStoreNotifier<StoryOutlineStore> {}

class StoryGenerationStoreNotifier
    extends RegistryStoreNotifier<StoryGenerationStore> {}

class StoryArcStoreNotifier extends RegistryStoreNotifier<StoryArcStore> {}

final appWorkspaceStoreProvider =
    NotifierProvider<AppWorkspaceStoreNotifier, AppWorkspaceStore>(
      AppWorkspaceStoreNotifier.new,
    );

final appSettingsStoreProvider =
    NotifierProvider<AppSettingsStoreNotifier, AppSettingsStore>(
      AppSettingsStoreNotifier.new,
    );

final accountSessionStoreProvider =
    NotifierProvider<AccountSessionStoreNotifier, AccountSessionStore>(
      AccountSessionStoreNotifier.new,
    );

final appDraftStoreProvider =
    NotifierProvider<AppDraftStoreNotifier, AppDraftStore>(
      AppDraftStoreNotifier.new,
    );

final appVersionStoreProvider =
    NotifierProvider<AppVersionStoreNotifier, AppVersionStore>(
      AppVersionStoreNotifier.new,
    );

final appAiHistoryStoreProvider =
    NotifierProvider<AppAiHistoryStoreNotifier, AppAiHistoryStore>(
      AppAiHistoryStoreNotifier.new,
    );

final appSceneContextStoreProvider =
    NotifierProvider<AppSceneContextStoreNotifier, AppSceneContextStore>(
      AppSceneContextStoreNotifier.new,
    );

final appSimulationStoreProvider =
    NotifierProvider<AppSimulationStoreNotifier, AppSimulationStore>(
      AppSimulationStoreNotifier.new,
    );

final storyOutlineStoreProvider =
    NotifierProvider<StoryOutlineStoreNotifier, StoryOutlineStore>(
      StoryOutlineStoreNotifier.new,
    );

final storyGenerationStoreProvider =
    NotifierProvider<StoryGenerationStoreNotifier, StoryGenerationStore>(
      StoryGenerationStoreNotifier.new,
    );

final storyArcStoreProvider =
    NotifierProvider<StoryArcStoreNotifier, StoryArcStore>(
      StoryArcStoreNotifier.new,
    );

// -- Feature store providers --

class AuthorFeedbackStoreNotifier
    extends RegistryStoreNotifier<AuthorFeedbackStore> {}

class ReviewTaskStoreNotifier extends RegistryStoreNotifier<ReviewTaskStore> {}

class StoryGenerationRunStoreNotifier
    extends RegistryStoreNotifier<StoryGenerationRunStore> {}

class WorkbenchPluginHostNotifier
    extends RegistryStoreNotifier<WorkbenchPluginHost> {}

final workbenchPluginHostProvider =
    NotifierProvider<WorkbenchPluginHostNotifier, WorkbenchPluginHost>(
      WorkbenchPluginHostNotifier.new,
    );

final authorFeedbackStoreProvider =
    NotifierProvider<AuthorFeedbackStoreNotifier, AuthorFeedbackStore>(
      AuthorFeedbackStoreNotifier.new,
    );

final reviewTaskStoreProvider =
    NotifierProvider<ReviewTaskStoreNotifier, ReviewTaskStore>(
      ReviewTaskStoreNotifier.new,
    );

final storyGenerationRunStoreProvider =
    NotifierProvider<StoryGenerationRunStoreNotifier, StoryGenerationRunStore>(
      StoryGenerationRunStoreNotifier.new,
    );

// -- Writing stats store provider --

class WritingStatsStoreNotifier
    extends RegistryStoreNotifier<WritingStatsStore> {}

final writingStatsStoreProvider =
    NotifierProvider<WritingStatsStoreNotifier, WritingStatsStore>(
      WritingStatsStoreNotifier.new,
    );

class QuickMarkStoreNotifier extends RegistryStoreNotifier<QuickMarkStore> {}

final quickMarkStoreProvider =
    NotifierProvider<QuickMarkStoreNotifier, QuickMarkStore>(
      QuickMarkStoreNotifier.new,
    );

class DialogueSpeakerStoreNotifier
    extends RegistryStoreNotifier<DialogueSpeakerStore> {}

final dialogueSpeakerStoreProvider =
    NotifierProvider<DialogueSpeakerStoreNotifier, DialogueSpeakerStore>(
      DialogueSpeakerStoreNotifier.new,
    );

class ChapterQualityReportStoreNotifier
    extends RegistryStoreNotifier<ChapterQualityReportStore> {}

final chapterQualityReportStoreProvider =
    NotifierProvider<
      ChapterQualityReportStoreNotifier,
      ChapterQualityReportStore
    >(ChapterQualityReportStoreNotifier.new);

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
