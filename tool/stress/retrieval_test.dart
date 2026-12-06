import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/rag/hybrid_retriever.dart';
import 'package:novel_writer/features/story_generation/data/scene_context_assembler.dart';
import 'package:novel_writer/features/story_generation/data/step_io.dart';
import 'package:novel_writer/features/story_generation/data/steps/context_enrichment_step.dart';
import 'package:novel_writer/features/story_generation/data/story_memory_storage_io.dart';
import 'package:novel_writer/features/story_generation/domain/contracts/rag_retrieval_policy.dart';
import 'package:novel_writer/features/story_generation/domain/memory_models.dart';
import 'package:novel_writer/features/story_generation/domain/scene_models.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  test(
    'RAG-01 knowledge reads keep a complete snapshot during replacement',
    () async {
      final db = sqlite3.openInMemory();
      addTearDown(db.dispose);
      final storage = StoryMemoryStorageIO(db: db);
      final retriever = HybridRetriever.local(db: db);
      final enrichment = ContextEnrichmentStep(
        contextAssembler: SceneContextAssembler(),
        memoryStorage: storage,
        memoryRetriever: retriever,
        hybridRetriever: retriever,
      );
      final brief = SceneBrief(
        projectId: 'project',
        chapterId: 'chapter',
        chapterTitle: 'The river',
        sceneId: 'scene',
        sceneTitle: 'Lantern',
        sceneSummary: 'A lantern remains on the pier.',
      );
      Future<ContextEnrichmentOutput> write(List<String> facts) =>
          enrichment.execute(
            ContextEnrichmentInput(
              brief: brief,
              materials: ProjectMaterialSnapshot(worldFacts: facts),
            ),
            Object(),
          );
      Future<StoryRetrievalPack> read(RankingStrategy strategy) =>
          retriever.retrieve(
            const StoryMemoryQuery(
              projectId: 'project',
              scopeId: 'project:scene',
              text: 'lantern',
              queryType: StoryMemoryQueryType.concreteFact,
            ),
            RagRetrievalPolicy(roleId: 'stress', rankingStrategy: strategy),
          );

      final otherFacts = [
        for (var index = 0; index < 31; index++) 'Warehouse inspection $index.',
      ];
      const original = 'The lantern stays on the old pier.';
      const revised = 'The lantern stays on the rebuilt pier.';
      Iterable<String> matchingFacts(StoryRetrievalPack pack) => pack.hits
          .map((hit) => hit.chunk.content)
          .where((content) => content == original || content == revised);

      for (final strategy in [
        RankingStrategy.keyword,
        RankingStrategy.hybrid,
      ]) {
        await write([original, ...otherFacts]);
        expect(matchingFacts(await read(strategy)), [original]);

        final replacing = write([...otherFacts, revised]);
        final incorrectReads = <List<String>>[];
        for (var index = 0; index < 64; index++) {
          final facts = matchingFacts(await read(strategy)).toList();
          if (facts.length != 1) incorrectReads.add(facts);
        }
        await replacing;
        expect(matchingFacts(await read(strategy)), [revised]);
        expect(
          incorrectReads,
          isEmpty,
          reason: '${strategy.name} sees one committed version at a time.',
        );
      }
    },
  );
}
