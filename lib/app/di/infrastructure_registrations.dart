import 'package:sqlite3/sqlite3.dart' as sqlite3;

import '../../features/account/data/account_session_store.dart';
import '../../features/projects/data/book_discussion_store.dart';
import '../../features/account/data/n0vel_managed_llm_client.dart';
import '../events/app_event_bus.dart';
import '../logging/app_event_log.dart';
import '../llm/acp/acp_llm_client.dart';
import 'acp_process_managers.dart';
import '../llm/app_llm_client.dart';
import '../llm/app_llm_connection_router.dart';
import '../llm/app_llm_request_pool.dart';
import '../state/app_authoring_storage_io_support.dart';
import '../state/app_draft_store.dart';
import '../state/app_settings_store.dart';
import '../state/app_version_store.dart';
import '../state/fulltext_search_service.dart';
import '../state/sqlite_write_coordinator.dart';
import '../rag/hybrid_retriever.dart';
import '../../features/story_generation/data/character_memory_store.dart';
import '../../features/story_generation/data/character_memory_store_io.dart';
import '../../features/story_generation/data/roleplay_session_store.dart';
import '../../features/story_generation/data/roleplay_session_store_io.dart';
import '../../features/story_generation/data/story_memory_storage.dart';
import '../../features/story_generation/data/story_memory_storage_io.dart';
import '../../features/story_generation/data/generation_commit_coordinator.dart';
import '../../features/story_generation/data/generation_ledger.dart';
import '../../features/story_generation/data/generation_outbox_worker.dart';
import '../../features/author_feedback/data/author_feedback_store.dart';
import 'service_registry.dart';

void registerInfrastructureServices(ServiceRegistry registry) {
  registry.registerFactory<AppEventBus>((_) => AppEventBus());
  registry.registerFactory<AppEventLog>((_) => AppEventLog());
  registry.registerFactory<AccountSessionStore>((_) => AccountSessionStore());
  registry.registerFactory<AcpProcessManagers>((_) => AcpProcessManagers());
  registry.registerFactory<N0velManagedLlmClient>(
    (r) =>
        N0velManagedLlmClient(sessionStore: r.resolve<AccountSessionStore>()),
  );
  registry.registerFactory<AppLlmClient>(
    (r) => AppLlmConnectionRouter(
      byokClient: createDefaultAppLlmClient(),
      acpClients: {
        for (final agent in AcpAgent.values)
          agent: AcpLlmClient.withProcessManager(
            r.resolve<AcpProcessManagers>()[agent],
          ),
      },
      acpAgent: () => r.resolve<AppSettingsStore>().snapshot.acpAgent,
      managedAccountClient: r.resolve<N0velManagedLlmClient>(),
      connectionMode: () =>
          r.resolve<AppSettingsStore>().snapshot.aiConnectionMode,
      acpModel: () => r.resolve<AppSettingsStore>().snapshot.acpModel,
      acpExecutablePath: () =>
          r.resolve<AppSettingsStore>().snapshot.acpExecutablePath,
    ),
  );
  registry.registerFactory<AppLlmRequestPool>(
    (_) => AppLlmRequestPool(maxConcurrent: 3),
  );
  registry.registerFactory<sqlite3.Database>(
    (_) => openAuthoringDatabase(resolveAuthoringDbPath()),
  );
  registry.registerFactory<BookDiscussionStore>(
    (r) => BookDiscussionStore(r.resolve<sqlite3.Database>()),
  );
  registry.registerFactory<SqliteWriteCoordinator>(
    (r) => SqliteWriteCoordinator.forDatabase(r.resolve<sqlite3.Database>()),
  );
  registry.registerFactory<GenerationLedgerSqliteStore>(
    (r) => GenerationLedgerSqliteStore(db: r.resolve<sqlite3.Database>()),
  );
  registry.registerFactory<GenerationCommitCoordinator>(
    (r) => GenerationCommitCoordinator(
      db: r.resolve<sqlite3.Database>(),
      draftStore: r.resolve<AppDraftStore>(),
      versionStore: r.resolve<AppVersionStore>(),
      authorFeedbackStore: r.resolve<AuthorFeedbackStore>(),
    ),
  );
  registry.registerFactory<GenerationOutboxWorker>(
    (r) => GenerationOutboxWorker(
      ledger: r.resolve<GenerationLedgerSqliteStore>(),
      db: r.resolve<sqlite3.Database>(),
      retriever: r.resolve<HybridRetriever>(),
    ),
  );
  registry.registerFactory<RoleplaySessionStore>(
    (r) => RoleplaySessionStoreIO(db: r.resolve<sqlite3.Database>()),
  );
  registry.registerFactory<CharacterMemoryStore>(
    (r) => CharacterMemoryStoreIO(db: r.resolve<sqlite3.Database>()),
  );
  registry.registerFactory<StoryMemoryStorage>(
    (r) => StoryMemoryStorageIO(
      db: r.resolve<sqlite3.Database>(),
      writeCoordinator: r.resolve<SqliteWriteCoordinator>(),
    ),
  );
  registry.registerFactory<HybridRetriever>(
    (r) => HybridRetriever.local(
      db: r.resolve<sqlite3.Database>(),
      writeCoordinator: r.resolve<SqliteWriteCoordinator>(),
    ),
  );
  registry.registerFactory<FulltextSearchService>(
    (r) => FulltextSearchService.authoring(db: r.resolve<sqlite3.Database>()),
  );
}
