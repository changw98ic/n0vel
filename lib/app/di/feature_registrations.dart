import 'package:sqlite3/sqlite3.dart' as sqlite3;

import '../../features/characters/data/character_relation_storage.dart';
import '../../features/characters/data/character_relation_storage_io.dart';
import '../../features/workbench/data/chapter_quality_engine.dart';
import '../../features/workbench/data/chapter_quality_report_store.dart';
import '../../features/workbench/data/dialogue_speaker_store.dart';
import '../../features/workbench/data/quick_mark_store.dart';
import '../../features/workbench/data/story_context_index_service.dart';
import '../../features/workbench/domain/local_fast_proofreader.dart';
import '../../features/story_generation/data/scene_literary_quality_evaluator.dart';
import '../events/app_event_bus.dart';
import '../plugins/workbench_plugin_host.dart';
import '../state/app_scene_context_store.dart';
import '../state/app_settings_store.dart';
import '../state/app_workspace_store.dart';
import '../state/story_generation_store.dart';
import '../state/story_outline_store.dart';
import '../../features/author_feedback/data/author_feedback_store.dart';
import '../../features/review_tasks/data/review_task_store.dart';
import '../../features/story_generation/data/character_memory_store.dart';
import '../../features/story_generation/data/roleplay_session_store.dart';
import '../../features/story_generation/data/story_pipeline_factory.dart';
import '../../features/story_generation/data/generation_commit_coordinator.dart';
import '../../features/story_generation/data/generation_ledger.dart';
import '../../features/story_generation/data/generation_ledger_candidate_finalizer.dart';
import '../../features/story_generation/data/generation_outbox_worker.dart';
import '../../features/story_generation/data/story_prompt_registry.dart';
import '../../features/story_generation/plugin/multi_agent_story_studio_plugin.dart';
import '../state/app_draft_store.dart';
import '../state/story_generation_run_store.dart';
import 'service_registry.dart';

void registerFeatureServices(ServiceRegistry registry) {
  registry.registerFactory<QuickMarkStore>(
    (r) => QuickMarkStore(
      workspaceStore: r.resolve<AppWorkspaceStore>(),
      eventBus: r.resolve<AppEventBus>(),
    ),
  );
  registry.registerFactory<DialogueSpeakerStore>(
    (r) => DialogueSpeakerStore(
      workspaceStore: r.resolve<AppWorkspaceStore>(),
      eventBus: r.resolve<AppEventBus>(),
    ),
  );
  registry.registerFactory<ChapterQualityReportStore>(
    (r) => ChapterQualityReportStore(
      workspaceStore: r.resolve<AppWorkspaceStore>(),
      eventBus: r.resolve<AppEventBus>(),
    ),
  );
  registerWorkbenchReviewServices(registry);
  if (registry.isRegistered<sqlite3.Database>()) {
    registry.registerFactory<CharacterRelationStorage>(
      (r) => CharacterRelationStorageIO(db: r.resolve<sqlite3.Database>()),
    );
  }
  registry.registerFactory<WorkbenchPluginHost>(
    (r) => WorkbenchPluginHost(
      settingsStore: r.resolve<AppSettingsStore>(),
      registry: r,
      plugins: [MultiAgentStoryStudioPlugin()],
    ),
  );
  registry.registerFactory<StoryGenerationRunStore>(
    (r) => StoryGenerationRunStore(
      settingsStore: r.resolve<AppSettingsStore>(),
      workspaceStore: r.resolve<AppWorkspaceStore>(),
      generationStore: r.resolve<StoryGenerationStore>(),
      sceneContextStore: r.resolve<AppSceneContextStore>(),
      outlineStore: r.resolve<StoryOutlineStore>(),
      authorFeedbackStore: r.resolve<AuthorFeedbackStore>(),
      roleplaySessionStore: r.resolve<RoleplaySessionStore>(),
      characterMemoryStore: r.resolve<CharacterMemoryStore>(),
      reviewTaskStore: r.resolve<ReviewTaskStore>(),
      draftStore: r.resolve<AppDraftStore>(),
      generationLedger: r.resolve<GenerationLedgerSqliteStore>(),
      generationCandidateFinalizer: GenerationLedgerCandidateFinalizer(
        ledger: r.resolve<GenerationLedgerSqliteStore>(),
        promptRegistry: r.resolve<StoryPromptRegistry>(),
      ),
      generationCommitCoordinator: r.resolve<GenerationCommitCoordinator>(),
      generationOutboxWorker: r.resolve<GenerationOutboxWorker>(),
      eventBus: r.resolve<AppEventBus>(),
      lifecycleRunIdFactory:
          r.isRegistered<StoryGenerationLifecycleRunIdFactory>()
          ? r.resolve<StoryGenerationLifecycleRunIdFactory>()
          : null,
      orchestratorFactory: (_) => r.resolve<StoryPipelineFactory>().create(),
    ),
  );

  registry.registerFactory<AuthorFeedbackStore>(
    (r) => AuthorFeedbackStore(
      workspaceStore: r.resolve<AppWorkspaceStore>(),
      eventBus: r.resolve<AppEventBus>(),
    ),
  );

  registry.registerFactory<ReviewTaskStore>(
    (r) => ReviewTaskStore(
      workspaceStore: r.resolve<AppWorkspaceStore>(),
      eventBus: r.resolve<AppEventBus>(),
    ),
  );
}

void registerWorkbenchReviewServices(ServiceRegistry registry) {
  registry.registerFactory<LocalFastProofreader>(
    (_) => const LocalFastProofreader(),
  );
  registry.registerFactory<StoryContextIndexService>(
    (_) => const StoryContextIndexService(),
  );
  registry.registerFactory<ChapterQualityEngine>((r) {
    final settings = r.resolve<AppSettingsStore>();
    return ChapterQualityEngine(
      reportStore: r.resolve<ChapterQualityReportStore>(),
      evaluatorFactory: () =>
          SceneLiteraryQualityEvaluator(settingsStore: settings),
      evaluatorModelRelease: () {
        final snapshot = settings.snapshot;
        return switch (snapshot.aiConnectionMode) {
          AiConnectionMode.byok => snapshot.model,
          AiConnectionMode.agyAcp => snapshot.agyAcpModel,
          AiConnectionMode.n0velAccountFree =>
            settings.storeManagedAccountModel,
        };
      },
      proofreader: r.resolve<LocalFastProofreader>(),
      isAutoRatingEnabled: () => settings.snapshot.autoChapterRatingEnabled,
      isAiReady: () =>
          settings.hasAnyReadyConfiguration && !settings.hasPersistenceIssue,
    );
  });
}
