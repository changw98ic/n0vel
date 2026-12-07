import '../../../app/rag/agentic_rag_ranker.dart' show tokenizeForOverlap;
import '../../../domain/workspace_models.dart';
import '../../story_generation/data/canon_keeper.dart';
import '../../story_generation/data/character_memory_delta_models.dart';
import '../../story_generation/data/narrative_arc_models.dart';
import '../../story_generation/data/narrative_continuity_verifier.dart';
import '../../story_generation/domain/contracts/memory_policy.dart'
    show MemoryTier;
import '../../story_generation/domain/contracts/memory_writeback_gate.dart'
    show ProposedWrite;
import '../../story_generation/domain/memory_models.dart';
import '../domain/story_context_models.dart';

class StoryContextIndexService {
  const StoryContextIndexService();

  static const _namedEntityKinds = {
    ContextEntityKind.character,
    ContextEntityKind.prop,
    ContextEntityKind.location,
    ContextEntityKind.worldRule,
  };
  static final _labelWhitespace = RegExp(r'\s+');
  static final _terminalPunctuation = RegExp(r'\p{P}+$', unicode: true);

  PointInTimeStoryContext buildPointInTimeContext({
    required List<SceneRecord> orderedScenes,
    required String targetSceneId,
    required List<CharacterRecord> characters,
    required List<CharacterRelationRecord> relations,
    required List<WorldNodeRecord> worldNodes,
    required List<NarrativeContinuityLedgerEntry> committedPropsUpToScene,
    required List<CharacterMemoryDelta> committedMemoriesUpToScene,
    required List<Foreshadowing> foreshadowings,
    required List<ChapterSummary> priorSummaries,
    Map<String, String> memorySourceSceneIds = const {},
    Map<String, int> sceneConfirmedAtMs = const {},
    Set<String> authorForeshadowingIds = const {},
    String currentSceneText = '',
  }) {
    final targetIndex = orderedScenes.indexWhere(
      (scene) => scene.id == targetSceneId,
    );
    if (targetIndex == -1) {
      throw ArgumentError.value(targetSceneId, 'targetSceneId', '场景不在项目顺序中');
    }

    final sceneIndices = <String, int>{
      for (final (index, scene) in orderedScenes.indexed)
        '${scene.chapterLabel}/${scene.id}': index,
      for (final (index, scene) in orderedScenes.indexed) scene.id: index,
    };
    int? sceneIndexFor(String? sourceSceneId) {
      if (sourceSceneId == null) return null;
      return sceneIndices[sourceSceneId] ??
          sceneIndices[sourceSceneId.substring(
            sourceSceneId.lastIndexOf('/') + 1,
          )];
    }

    final chapterEndIndices = <String, int>{};
    for (final (index, scene) in orderedScenes.indexed) {
      final label = _normalizeChapterLabel(scene.chapterLabel);
      if (label.isEmpty) continue;
      chapterEndIndices[label] = index;
      chapterEndIndices[_normalizeChapterLabel(scene.chapterOnlyLabel)] = index;
    }

    String sceneLabel(int index) {
      final scene = orderedScenes[index];
      return scene.chapterLabel.isEmpty ? scene.id : scene.chapterLabel;
    }

    ContextEntityProvenance sceneProvenance(
      int index, {
      ContextProvenanceKind kind = ContextProvenanceKind.committedProse,
      String? conflictNote,
    }) {
      return ContextEntityProvenance(
        sourceSceneLabel: sceneLabel(index),
        sourceSceneIndex: index,
        kind: kind,
        lastConfirmedAtMs: kind == ContextProvenanceKind.committedProse
            ? sceneConfirmedAtMs[orderedScenes[index].id]
            : null,
        conflictNote: conflictNote,
      );
    }

    final latestProps =
        <String, ({NarrativeContinuityLedgerEntry entry, int sceneIndex})>{};
    for (final entry in committedPropsUpToScene) {
      final index = sceneIndexFor(entry.sourceSceneId);
      if (index == null || index > targetIndex) continue;
      final previous = latestProps[entry.entityId];
      if (previous == null || previous.sceneIndex <= index) {
        latestProps[entry.entityId] = (entry: entry, sceneIndex: index);
      }
    }

    final memoriesByCharacter =
        <String, List<({CharacterMemoryDelta delta, int sceneIndex})>>{};
    for (final delta in committedMemoriesUpToScene) {
      final index = sceneIndexFor(memorySourceSceneIds[delta.deltaId]);
      if (!delta.accepted || index == null || index > targetIndex) continue;
      (memoriesByCharacter[delta.characterId] ??= []).add((
        delta: delta,
        sceneIndex: index,
      ));
    }

    final unresolved = <ContextEntityCard>[];
    final resolved = <ContextEntityCard>[];
    final overdue = <ContextEntityCard>[];
    final foreshadowingCards = <ContextEntityCard>[];
    for (final item in foreshadowings) {
      final plantedIndex = sceneIndexFor(item.plantedInScene);
      if (plantedIndex == null || plantedIndex > targetIndex) continue;
      final plannedIndex = sceneIndexFor(item.plannedPayoff);
      final resolvedIndex = sceneIndexFor(item.resolvedInScene);
      final isResolved = resolvedIndex != null && resolvedIndex <= targetIndex;
      final isOverdue =
          !isResolved && (targetIndex - plantedIndex >= 5 || item.urgency >= 2);
      final card = ContextEntityCard(
        id: item.id,
        kind: ContextEntityKind.foreshadowing,
        title: item.hint,
        subtitle: isResolved ? '已回收' : (isOverdue ? '疑似遗忘' : '未回收'),
        summary: plannedIndex == null
            ? item.plannedPayoff
            : sceneLabel(plannedIndex),
        details: [
          '埋设场景：${sceneLabel(plantedIndex)}',
          if (isResolved) '回收场景：${sceneLabel(resolvedIndex)}',
        ],
        provenance: sceneProvenance(
          isResolved ? resolvedIndex : plantedIndex,
          kind: authorForeshadowingIds.contains(item.id)
              ? ContextProvenanceKind.authorBible
              : ContextProvenanceKind.committedProse,
        ),
      );
      foreshadowingCards.add(card);
      (isResolved ? resolved : unresolved).add(card);
      if (isOverdue) overdue.add(card);
    }

    final charactersById = {
      for (final character in characters) character.id: character,
    };
    final charactersByName = {
      for (final character in characters.reversed) character.name: character,
    };
    final heldPropsByCharacter = <String, List<String>>{};
    final propConflictsByCharacter = <String, List<String>>{};
    final propSourceByCharacter = <String, int>{};
    final props = <ContextEntityCard>[];
    for (final (:entry, :sceneIndex) in latestProps.values) {
      final title = entry.aliases.isEmpty
          ? entry.entityId
          : entry.aliases.first;
      final holder =
          charactersById[entry.holder] ?? charactersByName[entry.holder];
      final holderName = holder?.name ?? entry.holder;
      final conflictNote =
          holderName.isNotEmpty &&
              (entry.status == 'lost' || entry.status == 'destroyed')
          ? '「$title」的状态是 ${entry.status}，持有人仍记为「$holderName」。'
          : null;
      if (holder != null) {
        if (entry.status == 'held') {
          (heldPropsByCharacter[holder.id] ??= []).add(title);
        }
        if (conflictNote != null) {
          (propConflictsByCharacter[holder.id] ??= []).add(conflictNote);
        }
        if ((entry.status == 'held' || conflictNote != null) &&
            sceneIndex > (propSourceByCharacter[holder.id] ?? -1)) {
          propSourceByCharacter[holder.id] = sceneIndex;
        }
      }
      props.add(
        ContextEntityCard(
          id: entry.entityId,
          kind: ContextEntityKind.prop,
          title: title,
          subtitle: entry.status,
          aliases: entry.aliases,
          details: [
            if (holderName.isNotEmpty) '持有人：$holderName',
            if (entry.location.isNotEmpty) '位置：${entry.location}',
          ],
          provenance: sceneProvenance(sceneIndex, conflictNote: conflictNote),
        ),
      );
    }

    final currentSceneCharacterIds = <String>{};
    for (final character in characters) {
      final memories = memoriesByCharacter[character.id] ?? [];
      final hasTargetMemory = memories.any((m) => m.sceneIndex == targetIndex);
      final hasTargetProp = propSourceByCharacter[character.id] == targetIndex;
      if (character.linkedSceneIds.contains(targetSceneId) ||
          _mentionsName(currentSceneText, character.name) ||
          hasTargetMemory ||
          hasTargetProp) {
        currentSceneCharacterIds.add(character.id);
      }
    }
    for (var i = 0; i < props.length; i++) {
      final card = props[i];
      final entry = latestProps[card.id]!.entry;
      final sceneIndex = latestProps[card.id]!.sceneIndex;
      final holder =
          charactersById[entry.holder] ?? charactersByName[entry.holder];
      final isCurrentProp =
          sceneIndex == targetIndex ||
          (holder != null && currentSceneCharacterIds.contains(holder.id)) ||
          [
            card.title,
            ...card.aliases,
          ].any((name) => _mentionsName(currentSceneText, name));
      if (!isCurrentProp) {
        props[i] = ContextEntityCard(
          id: card.id,
          kind: card.kind,
          title: card.title,
          subtitle: card.subtitle,
          aliases: card.aliases,
          summary: card.summary,
          details: card.details,
          heldProps: card.heldProps,
          relatedForeshadowing: card.relatedForeshadowing,
          provenance: card.provenance,
          scope: ContextEntityScope.projectLibrary,
        );
      }
    }

    final characterCards = <ContextEntityCard>[];
    for (final character in characters) {
      final memories = memoriesByCharacter[character.id] ?? [];
      memories.sort((a, b) {
        final sceneOrder = a.sceneIndex.compareTo(b.sceneIndex);
        if (sceneOrder != 0) return sceneOrder;
        final roundOrder = a.delta.sourceRound.compareTo(b.delta.sourceRound);
        return roundOrder == 0
            ? a.delta.deltaId.compareTo(b.delta.deltaId)
            : roundOrder;
      });
      final latestStateKinds = <CharacterMemoryDeltaKind>{};
      final memoryDetails = <String>[];
      for (final (:delta, :sceneIndex) in memories.reversed) {
        if ((delta.kind == CharacterMemoryDeltaKind.emotion ||
                delta.kind == CharacterMemoryDeltaKind.intention) &&
            !latestStateKinds.add(delta.kind)) {
          continue;
        }
        memoryDetails.add(
          '${_memoryLabel(delta.kind)}（${sceneLabel(sceneIndex)}）：${delta.content}',
        );
      }
      final propConflicts = propConflictsByCharacter[character.id];
      final conflictNote = propConflicts?.join('\n');
      final memorySceneIndex = memories.isEmpty ? -1 : memories.last.sceneIndex;
      final propSceneIndex = propSourceByCharacter[character.id] ?? -1;
      final sourceIndex = memorySceneIndex > propSceneIndex
          ? memorySceneIndex
          : propSceneIndex;
      characterCards.add(
        ContextEntityCard(
          id: character.id,
          kind: ContextEntityKind.character,
          title: character.name,
          subtitle: character.role,
          summary: character.summary,
          details: [
            if (character.note.isNotEmpty) character.note,
            if (character.need.isNotEmpty) '目标：${character.need}',
            if (character.referenceSummary.isNotEmpty)
              character.referenceSummary,
            for (final relation in relations)
              if (relation.fromCharacterId == character.id &&
                  charactersById.containsKey(relation.toCharacterId))
                _relationDetail(
                  relation,
                  charactersById[relation.toCharacterId]!,
                ),
            ...memoryDetails,
          ],
          heldProps: heldPropsByCharacter[character.id] ?? const [],
          relatedForeshadowing: [
            for (final card in foreshadowingCards)
              if (_mentionsName(card.title, character.name) ||
                  _mentionsName(card.summary, character.name))
                card.title,
          ],
          provenance: sourceIndex == -1
              ? _authorBible(conflictNote: conflictNote)
              : sceneProvenance(sourceIndex, conflictNote: conflictNote),
          scope: currentSceneCharacterIds.contains(character.id)
              ? ContextEntityScope.currentScene
              : ContextEntityScope.projectLibrary,
        ),
      );
    }

    final worldCards = <ContextEntityCard>[];
    for (final node in worldNodes) {
      final normalizedType = node.type.trim().toLowerCase();
      final kind = switch (normalizedType) {
        '地点' || 'location' => ContextEntityKind.location,
        '道具' || '器物' || 'prop' => ContextEntityKind.prop,
        _ => ContextEntityKind.worldRule,
      };
      final locationText = node.location.trim();
      final isCurrentWorldNode =
          node.linkedSceneIds.contains(targetSceneId) ||
          _mentionsName(currentSceneText, node.title) ||
          (locationText.length >= 2 &&
              _mentionsName(currentSceneText, locationText));
      worldCards.add(
        ContextEntityCard(
          id: node.id,
          kind: kind,
          title: node.title,
          subtitle: node.location.isNotEmpty ? node.location : node.type,
          summary: node.summary,
          details: [
            if (node.detail.isNotEmpty) node.detail,
            if (node.ruleSummary.isNotEmpty) node.ruleSummary,
            if (node.referenceSummary.isNotEmpty) node.referenceSummary,
          ],
          provenance: _authorBible(
            conflictNote: kind == ContextEntityKind.worldRule
                ? _worldRuleConflict(node)
                : null,
          ),
          scope: isCurrentWorldNode
              ? ContextEntityScope.currentScene
              : ContextEntityScope.projectLibrary,
        ),
      );
    }

    final summaries = <ContextEntityCard>[];
    for (final summary in priorSummaries) {
      final index =
          chapterEndIndices[_normalizeChapterLabel(summary.chapterId)];
      if (index == null || index >= targetIndex) continue;
      summaries.add(
        ContextEntityCard(
          id: summary.chapterId,
          kind: ContextEntityKind.continuitySummary,
          title: summary.chapterTitle,
          summary: summary.plotProgress,
          details: [
            ...summary.characterStateChanges,
            ...summary.unresolvedThreads,
            if (summary.emotionalArcs.isNotEmpty) summary.emotionalArcs,
            if (summary.worldStateChanges.isNotEmpty) summary.worldStateChanges,
            if (summary.foreshadowingStatus.isNotEmpty)
              summary.foreshadowingStatus,
            if (summary.keyRevelations.isNotEmpty) summary.keyRevelations,
          ],
          provenance: ContextEntityProvenance(
            sourceSceneLabel: sceneLabel(index),
            sourceSceneIndex: index,
            kind: ContextProvenanceKind.committedProse,
            lastConfirmedAtMs: summary.createdAtMs == 0
                ? null
                : summary.createdAtMs,
          ),
        ),
      );
    }

    return PointInTimeStoryContext(
      sceneId: targetSceneId,
      sceneIndex: targetIndex,
      entities: [
        ...characterCards,
        ...worldCards,
        ...props,
        ...foreshadowingCards,
        ...summaries,
      ],
      continuitySummaries: summaries,
      unresolvedForeshadowing: unresolved,
      resolvedForeshadowing: resolved,
      overdueForeshadowing: overdue,
    );
  }

  ContextEntityHoverMatch? findEntityHitAtOffset({
    required String text,
    required int offset,
    required PointInTimeStoryContext context,
  }) {
    if (offset < 0 || offset >= text.length) return null;
    ContextEntityHoverMatch? best;
    for (final card in context.entities) {
      if (!_namedEntityKinds.contains(card.kind)) continue;
      for (final name in [card.title, ...card.aliases]) {
        if (name.length <= (best?.matchedText.length ?? 0)) continue;
        final firstStart = (offset - name.length + 1).clamp(0, offset);
        final Pattern pattern = _latin.hasMatch(name)
            ? _latinNamePattern(name)
            : name;
        var hit = offset;
        while (hit >= firstStart && !text.startsWith(pattern, hit)) {
          hit--;
        }
        if (hit < firstStart) continue;
        best = ContextEntityHoverMatch(
          card: card,
          startOffset: hit,
          endOffset: hit + name.length,
          matchedText: text.substring(hit, hit + name.length),
        );
      }
    }
    return best;
  }

  List<ForeshadowingTriggerHint> detectForeshadowingTriggers({
    required String currentText,
    required PointInTimeStoryContext context,
  }) {
    final currentKeywords = _keywords(currentText);
    final mentionedNames = {
      for (final entity in context.entities)
        if (_namedEntityKinds.contains(entity.kind))
          for (final name in [entity.title, ...entity.aliases])
            if (name.length >= 2 && _mentionsName(currentText, name)) name,
    };
    final overdueIds = {
      for (final card in context.overdueForeshadowing) card.id,
    };
    final hints = <ForeshadowingTriggerHint>[];
    for (final card in context.unresolvedForeshadowing) {
      final plantedIndex = card.provenance.sourceSceneIndex;
      if (plantedIndex == null || plantedIndex >= context.sceneIndex) continue;
      final clue = '${card.title} ${card.summary}';
      final clueKeywords = _keywords(clue);
      final matchedKeywords = clueKeywords
          .where(currentKeywords.contains)
          .toList();
      if (matchedKeywords.length < 2 &&
          !(clueKeywords.length == 1 &&
              matchedKeywords.length == 1 &&
              matchedKeywords.single.length >= 3 &&
              _mentionsName(currentText, matchedKeywords.single))) {
        final matchingName = mentionedNames
            .where((name) => _mentionsName(clue, name))
            .firstOrNull;
        if (matchingName == null) continue;
        if (!matchedKeywords.contains(matchingName.toLowerCase())) {
          matchedKeywords.add(matchingName);
        }
      }
      hints.add(
        ForeshadowingTriggerHint(
          foreshadowingId: card.id,
          hint: card.title,
          plantedInSceneLabel: card.provenance.sourceSceneLabel,
          matchedKeywords: matchedKeywords,
          isOverdue: overdueIds.contains(card.id),
        ),
      );
    }
    return hints;
  }

  static ContextEntityProvenance _authorBible({String? conflictNote}) =>
      ContextEntityProvenance(
        sourceSceneLabel: '作者设定',
        kind: ContextProvenanceKind.authorBible,
        conflictNote: conflictNote,
      );

  static String _memoryLabel(CharacterMemoryDeltaKind kind) => switch (kind) {
    CharacterMemoryDeltaKind.observation => '观察',
    CharacterMemoryDeltaKind.belief => '看法',
    CharacterMemoryDeltaKind.emotion => '情绪',
    CharacterMemoryDeltaKind.intention => '意图',
    CharacterMemoryDeltaKind.relationship => '关系',
    CharacterMemoryDeltaKind.worldFact => '世界事实',
  };

  static String _relationDetail(
    CharacterRelationRecord relation,
    CharacterRecord target,
  ) {
    final relationship = '与${target.name}的关系：${relation.relationType}';
    return relation.note.isEmpty
        ? relationship
        : '$relationship（${relation.note}）';
  }

  static String? _worldRuleConflict(WorldNodeRecord node) {
    final statements = [node.detail, node.ruleSummary, node.summary]
        .map(
          (statement) =>
              statement.trim().replaceFirst(_terminalPunctuation, ''),
        )
        .where((statement) => statement.isNotEmpty)
        .toList();
    for (final (index, statement) in statements.indexed) {
      for (final other in statements.skip(index + 1)) {
        final issues = const CanonKeeper().checkConsistency(
          ProposedWrite(tier: MemoryTier.canon, content: statement),
          [
            StoryMemoryChunk(
              id: node.id,
              projectId: '',
              scopeId: node.id,
              kind: MemorySourceKind.worldFact,
              content: other,
              tier: MemoryTier.canon,
            ),
          ],
        );
        if (issues.isNotEmpty) return '「$statement」与「$other」冲突。';
      }
    }
    return null;
  }

  static bool _mentionsName(String text, String name) {
    if (name.isEmpty) return false;
    if (!_latin.hasMatch(name)) return text.contains(name);
    return _latinNamePattern(name).hasMatch(text);
  }

  static RegExp _latinNamePattern(String name) => RegExp(
    '(?<!\\p{Script=Latin})${RegExp.escape(name)}(?!\\p{Script=Latin})',
    unicode: true,
    caseSensitive: false,
  );

  static String _normalizeChapterLabel(String label) =>
      label.replaceAll(_labelWhitespace, '');

  static final _latin = RegExp(r'\p{Script=Latin}', unicode: true);
  static final _keywordRuns = RegExp(
    r'[\u3400-\u4dbf\u4e00-\u9fff\u3040-\u30ff\uac00-\ud7af]+|\p{Script=Latin}+',
    unicode: true,
  );
  static const _cjkStopWords = {
    '一个',
    '一把',
    '一些',
    '这个',
    '那个',
    '他们',
    '她们',
    '看到',
    '看见',
    '发现',
    '找到',
    '出现',
    '说过',
    '提到',
    '后来',
    '已经',
    '还是',
    '线索',
    '伏笔',
    '回收',
  };
  static const _latinStopWords = {
    'an',
    'the',
    'and',
    'or',
    'but',
    'of',
    'to',
    'in',
    'on',
    'for',
    'from',
    'with',
    'is',
    'was',
    'were',
    'are',
    'has',
    'have',
    'he',
    'she',
    'they',
    'it',
    'his',
    'her',
    'its',
    'their',
    'this',
    'that',
    'there',
    'then',
    'will',
    'would',
    'can',
    'could',
    'find',
    'found',
    'clue',
    'hint',
    'later',
  };

  static Set<String> _keywords(String text) {
    return {
      for (final run in _keywordRuns.allMatches(text))
        for (final word in tokenizeForOverlap(run.group(0)!))
          if (word.length >= 2 &&
              !_latinStopWords.contains(word) &&
              !_cjkStopWords.contains(word))
            word,
    };
  }
}
