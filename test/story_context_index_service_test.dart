import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/domain/workspace_models.dart';
import 'package:novel_writer/features/story_generation/data/chapter_context_bridge.dart';
import 'package:novel_writer/features/story_generation/data/character_memory_delta_models.dart';
import 'package:novel_writer/features/story_generation/data/character_visible_context_models.dart';
import 'package:novel_writer/features/story_generation/data/narrative_arc_models.dart';
import 'package:novel_writer/features/story_generation/data/narrative_continuity_verifier.dart';
import 'package:novel_writer/features/story_generation/data/story_memory_storage_stub.dart';
import 'package:novel_writer/features/story_generation/domain/memory_models.dart';
import 'package:novel_writer/features/story_generation/domain/scene_models.dart';
import 'package:novel_writer/features/workbench/data/story_context_index_service.dart';
import 'package:novel_writer/features/workbench/domain/story_context_models.dart';

const _service = StoryContextIndexService();
const _linMo = CharacterRecord(id: 'lin-mo', name: '林默', role: '调查员');
final _scenes = [
  for (var i = 1; i <= 9; i++)
    SceneRecord(id: 'scene-$i', chapterLabel: '第 $i 章 / 场景 01'),
];

void main() {
  test('includes the chapter title on each structured summary line', () {
    final bridge = ChapterContextBridge(storage: StoryMemoryStorageStub());
    final material = bridge.enrichMaterialSnapshot(
      const ProjectMaterialSnapshot(),
      const CrossChapterContext(
        previousSummaries: [
          ChapterSummary(
            chapterId: 'first',
            chapterTitle: '雨夜',
            sceneCount: 1,
            plotProgress: '林默进入旧港',
            emotionalArcs: '从紧张到释然',
            worldStateChanges: '旧港封锁',
            foreshadowingStatus: '铜钥匙未回收',
            keyRevelations: '船主失踪',
            summarySource: SummarySource.llm,
          ),
        ],
        carryOverThoughts: [],
      ),
    );

    expect(material.sceneSummaries, [
      '[前章概要] 雨夜: 林默进入旧港',
      '[前章情感] 雨夜: 从紧张到释然',
      '[前章世界观] 雨夜: 旧港封锁',
      '[前章伏笔] 雨夜: 铜钥匙未回收',
      '[前章揭示] 雨夜: 船主失踪',
    ]);
  });

  test('replays committed prop states in story order through the target', () {
    final events = [
      _dagger(status: 'lost', sourceSceneId: 'scene-8'),
      _dagger(
        status: 'held',
        holder: '林默',
        sourceSceneId: '改名前的章节/旧场景名/scene-2',
      ),
      _dagger(status: 'destroyed', sourceSceneId: 'unknown-scene'),
    ];

    final scene5 = _buildContext(
      5,
      props: events,
      confirmedAt: {'scene-2': 42},
    );
    final held = _card(scene5, 'dagger');
    expect(_card(scene5, 'lin-mo').heldProps, ['折叠匕首']);
    expect(held.subtitle, 'held');
    expect(held.provenance.sourceSceneLabel, '第 2 章 / 场景 01');
    expect(held.provenance.lastConfirmedAtMs, 42);
    expect(held.provenance.kind, ContextProvenanceKind.committedProse);

    final scene9 = _buildContext(9, props: events);
    final lost = _card(scene9, 'dagger');
    expect(_card(scene9, 'lin-mo').heldProps, isEmpty);
    expect(lost.subtitle, 'lost');
    expect(lost.provenance.sourceSceneLabel, '第 8 章 / 场景 01');
    expect(lost.provenance.conflictNote, isNull);
  });

  test('projects character memories with committed scene sources', () {
    final observing = _memory(CharacterMemoryDeltaKind.observation, '看见船票');
    final worried = _memory(CharacterMemoryDeltaKind.emotion, '担忧');
    final planning = _memory(CharacterMemoryDeltaKind.intention, '寻找船主');
    final convinced = _memory(CharacterMemoryDeltaKind.belief, '船主熟悉旧码头');
    final relieved = _memory(CharacterMemoryDeltaKind.emotion, '如释重负');
    final unsourced = _memory(CharacterMemoryDeltaKind.observation, '未经定位的观察');
    final proposed = _memory(
      CharacterMemoryDeltaKind.emotion,
      '未经接受的情绪',
      accepted: false,
    );
    final sources = {
      relieved.deltaId: 'scene-8',
      observing.deltaId: '旧章节/scene-2',
      worried.deltaId: 'scene-3',
      planning.deltaId: 'scene-4',
      convinced.deltaId: 'scene-5',
      proposed.deltaId: 'scene-5',
    };
    final memories = [
      for (final delta in [
        relieved,
        observing,
        worried,
        planning,
        convinced,
        proposed,
        unsourced,
      ])
        CharacterMemoryDelta.fromJson(delta.toJson()),
    ];
    expect(identical(memories[1], observing), isFalse);

    final scene5 = _buildContext(5, memorySources: sources, memories: memories);
    final character = _card(scene5, 'lin-mo');
    expect(character.details, [
      '看法（第 5 章 / 场景 01）：船主熟悉旧码头',
      '意图（第 4 章 / 场景 01）：寻找船主',
      '情绪（第 3 章 / 场景 01）：担忧',
      '观察（第 2 章 / 场景 01）：看见船票',
    ]);
    expect(character.provenance.sourceSceneLabel, '第 5 章 / 场景 01');
    expect(character.provenance.kind, ContextProvenanceKind.committedProse);

    final scene9 = _buildContext(9, memorySources: sources, memories: memories);
    expect(_card(scene9, 'lin-mo').details, contains('情绪（第 8 章 / 场景 01）：如释重负'));
    expect(_card(scene9, 'lin-mo').details, isNot(contains(contains('担忧'))));
  });

  test('uses the planting and resolution scenes to classify foreshadowing', () {
    final foreshadowings = [
      Foreshadowing(
        id: 'key',
        hint: '林默看见一把铜钥匙',
        plannedPayoff: '开启旧仓库',
        plantedInScene: 'scene-2',
        resolvedInScene: '第 8 章 / 场景 01/scene-8',
      ),
      Foreshadowing(id: 'letter', hint: '密信', plantedInScene: 'scene-7'),
    ];

    final scene5 = _buildContext(5, foreshadowings: foreshadowings);
    expect(scene5.unresolvedForeshadowing.map((card) => card.id), ['key']);
    expect(scene5.resolvedForeshadowing, isEmpty);
    expect(
      scene5.unresolvedForeshadowing.single.provenance.sourceSceneLabel,
      '第 2 章 / 场景 01',
    );
    expect(_card(scene5, 'lin-mo').relatedForeshadowing, ['林默看见一把铜钥匙']);

    final scene8 = _buildContext(8, foreshadowings: foreshadowings);
    expect(scene8.unresolvedForeshadowing.map((card) => card.id), ['letter']);
    expect(scene8.resolvedForeshadowing.single.id, 'key');
    expect(
      scene8.resolvedForeshadowing.single.provenance.sourceSceneLabel,
      '第 8 章 / 场景 01',
    );
    expect(
      _service.detectForeshadowingTriggers(
        currentText: '那把铜钥匙',
        context: scene8,
      ),
      isEmpty,
    );
  });

  test('shows planned payoff scenes by label and preserves free text', () {
    final context = _buildContext(
      5,
      foreshadowings: [
        Foreshadowing(
          id: 'key',
          hint: '看见一把铜钥匙',
          plantedInScene: 'scene-1',
          plannedPayoff: 'scene-8',
        ),
        Foreshadowing(
          id: 'letter',
          hint: '发现密信',
          plantedInScene: 'scene-2',
          plannedPayoff: '开启旧仓库',
        ),
      ],
    );

    expect(_card(context, 'key').summary, '第 8 章 / 场景 01');
    expect(_card(context, 'letter').summary, '开启旧仓库');
  });

  test(
    'offers matching earlier clues and flags urgency or five elapsed scenes',
    () {
      final foreshadowings = [
        Foreshadowing(
          id: 'key',
          hint: '看见一把铜钥匙',
          plantedInScene: 'scene-1',
          urgency: 2,
        ),
        Foreshadowing(
          id: 'payoff',
          hint: '找到线索',
          plannedPayoff: 'Open the Lantern vault',
          plantedInScene: 'scene-1',
        ),
        Foreshadowing(
          id: 'same-scene',
          hint: '铜钥匙',
          plantedInScene: 'scene-5',
          urgency: 2,
        ),
      ];

      final scene5 = _buildContext(
        5,
        foreshadowings: foreshadowings,
        worldNodes: [
          const WorldNodeRecord(
            id: 'lantern',
            title: 'Lantern',
            type: 'location',
          ),
        ],
      );
      expect(scene5.overdueForeshadowing.map((card) => card.id), [
        'key',
        'same-scene',
      ]);
      final hints = _service.detectForeshadowingTriggers(
        currentText: '铜钥匙闪光。The LANTERN went out.',
        context: scene5,
      );
      expect(hints.map((hint) => hint.foreshadowingId), ['key', 'payoff']);
      expect(hints.first.isOverdue, isTrue);
      expect(hints.first.plantedInSceneLabel, '第 1 章 / 场景 01');
      expect(hints.first.matchedKeywords, contains('钥匙'));
      expect(hints.last.matchedKeywords, ['lantern']);
      expect(hints.last.isOverdue, isFalse);
      expect(
        _service.detectForeshadowingTriggers(
          currentText: '看见一个线索。The lanternfish moved.',
          context: scene5,
        ),
        isEmpty,
      );

      final scene6 = _buildContext(6, foreshadowings: foreshadowings);
      expect(scene6.overdueForeshadowing.map((card) => card.id), [
        'key',
        'payoff',
        'same-scene',
      ]);
    },
  );

  test('requires meaningful overlap or an exact short clue', () {
    final context = _buildContext(
      5,
      foreshadowings: [
        Foreshadowing(id: 'key', hint: '夜里铜钥匙', plantedInScene: 'scene-2'),
        Foreshadowing(id: 'short', hint: 'Sapphire', plantedInScene: 'scene-2'),
        Foreshadowing(id: 'two-chars', hint: '密信', plantedInScene: 'scene-2'),
      ],
    );
    final hints = _service.detectForeshadowingTriggers(
      currentText: '夜里找不到密信。A sapphire glittered.',
      context: context,
    );
    expect(hints.map((hint) => hint.foreshadowingId), ['short']);
    final key = _service
        .detectForeshadowingTriggers(currentText: '她翻出铜钥匙。', context: context)
        .single;
    expect(key.foreshadowingId, 'key');
    expect(key.matchedKeywords, unorderedEquals(['铜钥', '钥匙']));
  });

  test('returns the longest name or alias covering the UTF-16 offset', () {
    final context = _buildContext(
      5,
      props: [
        _dagger(status: 'held', holder: 'lin-mo', sourceSceneId: 'scene-2'),
      ],
      worldNodes: [
        const WorldNodeRecord(id: 'dock', title: '码头', type: 'location'),
      ],
    );
    const text = '🗝林默在码头找到伸缩匕首。';
    final daggerOffset = text.indexOf('匕首');
    final dagger = _service.findEntityHitAtOffset(
      text: text,
      offset: daggerOffset,
      context: context,
    )!;
    expect(dagger.card.id, 'dagger');
    expect(dagger.matchedText, '伸缩匕首');
    expect(dagger.startOffset, text.indexOf('伸缩'));
    expect(dagger.endOffset, daggerOffset + '匕首'.length);
    expect(_card(context, 'lin-mo').heldProps, ['折叠匕首']);
    expect(
      _service
          .findEntityHitAtOffset(
            text: text,
            offset: text.indexOf('码') + 1,
            context: context,
          )
          ?.card
          .kind,
      ContextEntityKind.location,
    );
    expect(
      _service.findEntityHitAtOffset(
        text: text,
        offset: text.indexOf('。'),
        context: context,
      ),
      isNull,
    );
  });

  test('records contradictory evidence without treating the prop as held', () {
    final context = _buildContext(
      8,
      props: [
        _dagger(
          status: 'destroyed',
          holder: 'lin-mo',
          sourceSceneId: 'scene-8',
        ),
      ],
      worldNodes: [
        const WorldNodeRecord(
          id: 'gate',
          title: '城门规则',
          type: '规则',
          detail: '城门开放。',
          ruleSummary: '城门不开放！',
        ),
      ],
    );

    final character = _card(context, 'lin-mo');
    expect(character.heldProps, isEmpty);
    expect(character.provenance.conflictNote, contains('折叠匕首'));
    expect(character.provenance.sourceSceneLabel, '第 8 章 / 场景 01');
    expect(_card(context, 'dagger').provenance.conflictNote, contains('林默'));
    final world = _card(context, 'gate');
    expect(world.provenance.kind, ContextProvenanceKind.authorBible);
    expect(world.provenance.conflictNote, contains('城门不开放'));
  });

  test('hover ignores clue and chapter titles and checks Latin boundaries', () {
    final context = _buildContext(
      5,
      characters: [
        _linMo,
        const CharacterRecord(id: 'al', name: 'Al'),
      ],
      foreshadowings: [
        Foreshadowing(id: 'clue', hint: '林默几乎走了', plantedInScene: 'scene-2'),
      ],
      summaries: [
        const ChapterSummary(
          chapterId: '第2章',
          chapterTitle: '林默几乎走了',
          sceneCount: 1,
          plotProgress: '林默出门',
        ),
      ],
    );
    const text = '林默几乎走了。He almost left before Al arrived.';
    expect(context.continuitySummaries, hasLength(1));
    expect(
      _service
          .findEntityHitAtOffset(text: text, offset: 0, context: context)
          ?.card
          .id,
      'lin-mo',
    );
    expect(
      _service.findEntityHitAtOffset(
        text: text,
        offset: text.indexOf('almost'),
        context: context,
      ),
      isNull,
    );
    expect(
      _service
          .findEntityHitAtOffset(
            text: text,
            offset: text.indexOf('Al'),
            context: context,
          )
          ?.card
          .id,
      'al',
    );
  });

  test(
    'uses only summaries of earlier chapters and retains author relationships',
    () {
      final context = _buildContext(
        5,
        characters: [
          _linMo,
          const CharacterRecord(id: 'luo', name: '罗宁'),
        ],
        relations: [
          const CharacterRelationRecord(
            id: 'partner',
            projectId: 'project',
            fromCharacterId: 'lin-mo',
            toCharacterId: 'luo',
            relationType: '搭档',
            note: '共同调查船票',
          ),
        ],
        summaries: [
          const ChapterSummary(
            chapterId: '第 2 章',
            chapterTitle: '旧船票',
            sceneCount: 1,
            plotProgress: '林默拿到船票',
            createdAtMs: 203,
          ),
          const ChapterSummary(
            chapterId: '第 5 章',
            chapterTitle: '当前章',
            sceneCount: 1,
            plotProgress: '本章结尾',
          ),
          const ChapterSummary(
            chapterId: '第 8 章 / 场景 01',
            chapterTitle: '后续章',
            sceneCount: 1,
            plotProgress: '后续情节',
          ),
        ],
      );

      final summary = context.continuitySummaries.single;
      expect(summary.title, '旧船票');
      expect(summary.summary, '林默拿到船票');
      expect(summary.provenance.sourceSceneLabel, '第 2 章 / 场景 01');
      expect(summary.provenance.lastConfirmedAtMs, 203);
      final character = _card(context, 'lin-mo');
      expect(character.details, ['与罗宁的关系：搭档（共同调查船票）']);
      expect(character.provenance.kind, ContextProvenanceKind.authorBible);
    },
  );

  test(
    'separates current-scene bound or mentioned entities from project-library entities',
    () {
      const ch1Char = CharacterRecord(
        id: 'ch1-char',
        name: '林默',
        linkedSceneIds: ['scene-1'],
      );
      const ch2OnlyChar = CharacterRecord(
        id: 'ch2-only',
        name: '周岚',
        linkedSceneIds: ['scene-2'],
      );
      const mentionedChar = CharacterRecord(id: 'mentioned', name: '沈青');
      const ch1World = WorldNodeRecord(
        id: 'dock',
        title: '旧码头',
        type: '地点',
        linkedSceneIds: ['scene-1'],
      );
      const otherWorld = WorldNodeRecord(
        id: 'tower',
        title: '白塔禁令',
        type: '规则',
        linkedSceneIds: ['scene-3'],
      );

      final scene1 = _service.buildPointInTimeContext(
        orderedScenes: _scenes,
        targetSceneId: 'scene-1',
        characters: const [ch1Char, ch2OnlyChar, mentionedChar],
        relations: const [],
        worldNodes: const [ch1World, otherWorld],
        committedPropsUpToScene: const [],
        committedMemoriesUpToScene: const [],
        foreshadowings: const [],
        priorSummaries: const [],
        currentSceneText: '雨落下来时，沈青停在石阶口。',
      );

      expect(scene1.currentSceneEntities.map((card) => card.id).toSet(), {
        'ch1-char',
        'mentioned',
        'dock',
      });
      expect(scene1.projectLibraryEntities.map((card) => card.id).toSet(), {
        'ch2-only',
        'tower',
      });

      final scene2 = _service.buildPointInTimeContext(
        orderedScenes: _scenes,
        targetSceneId: 'scene-2',
        characters: const [ch1Char, ch2OnlyChar, mentionedChar],
        relations: const [],
        worldNodes: const [ch1World, otherWorld],
        committedPropsUpToScene: const [],
        committedMemoriesUpToScene: const [],
        foreshadowings: const [],
        priorSummaries: const [],
        currentSceneText: '',
      );
      expect(scene2.currentSceneEntities.map((card) => card.id), ['ch2-only']);
    },
  );
}

ContextEntityCard _card(PointInTimeStoryContext context, String id) =>
    context.entities.singleWhere((card) => card.id == id);

NarrativeContinuityLedgerEntry _dagger({
  required String status,
  required String sourceSceneId,
  String holder = '',
}) => NarrativeContinuityLedgerEntry(
  entityId: 'dagger',
  aliases: ['折叠匕首', '匕首', '伸缩匕首'],
  holder: holder,
  status: status,
  sourceSceneId: sourceSceneId,
);

CharacterMemoryDelta _memory(
  CharacterMemoryDeltaKind kind,
  String content, {
  bool accepted = true,
}) => CharacterMemoryDelta(
  deltaId: content,
  characterId: 'lin-mo',
  kind: kind,
  content: content,
  acl: VisibilityAcl.authorOnly(),
  sourceRound: 1,
  sourceTurnId: 'role:lin-mo:1',
  accepted: accepted,
);

PointInTimeStoryContext _buildContext(
  int scene, {
  List<CharacterRecord> characters = const [_linMo],
  List<CharacterRelationRecord> relations = const [],
  List<WorldNodeRecord> worldNodes = const [],
  List<NarrativeContinuityLedgerEntry> props = const [],
  Map<String, String> memorySources = const {},
  List<CharacterMemoryDelta> memories = const [],
  List<Foreshadowing> foreshadowings = const [],
  List<ChapterSummary> summaries = const [],
  Map<String, int> confirmedAt = const {},
}) => _service.buildPointInTimeContext(
  orderedScenes: _scenes,
  targetSceneId: 'scene-$scene',
  characters: characters,
  relations: relations,
  worldNodes: worldNodes,
  committedPropsUpToScene: props,
  committedMemoriesUpToScene: memories,
  memorySourceSceneIds: memorySources,
  foreshadowings: foreshadowings,
  priorSummaries: summaries,
  sceneConfirmedAtMs: confirmedAt,
);
