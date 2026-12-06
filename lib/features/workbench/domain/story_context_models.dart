enum ContextEntityKind {
  character,
  location,
  prop,
  worldRule,
  foreshadowing,
  continuitySummary,
}

enum ContextProvenanceKind { authorBible, committedProse }

enum ContextEntityScope { currentScene, projectLibrary }

class ContextEntityProvenance {
  const ContextEntityProvenance({
    required this.sourceSceneLabel,
    required this.kind,
    this.sourceSceneIndex,
    this.lastConfirmedAtMs,
    this.conflictNote,
  });

  final String sourceSceneLabel;
  final ContextProvenanceKind kind;
  final int? sourceSceneIndex;
  final int? lastConfirmedAtMs;
  final String? conflictNote;
}

class ContextEntityCard {
  const ContextEntityCard({
    required this.id,
    required this.kind,
    required this.title,
    required this.provenance,
    this.scope = ContextEntityScope.currentScene,
    this.subtitle = '',
    this.aliases = const [],
    this.summary = '',
    this.details = const [],
    this.heldProps = const [],
    this.relatedForeshadowing = const [],
  });

  final String id;
  final ContextEntityKind kind;
  final String title;
  final String subtitle;
  final List<String> aliases;
  final String summary;
  final List<String> details;
  final List<String> heldProps;
  final List<String> relatedForeshadowing;
  final ContextEntityProvenance provenance;
  final ContextEntityScope scope;
}

class ContextEntityHoverMatch {
  const ContextEntityHoverMatch({
    required this.card,
    required this.startOffset,
    required this.endOffset,
    required this.matchedText,
  });

  final ContextEntityCard card;
  final int startOffset;
  final int endOffset;
  final String matchedText;
}

class ForeshadowingTriggerHint {
  const ForeshadowingTriggerHint({
    required this.foreshadowingId,
    required this.hint,
    required this.plantedInSceneLabel,
    required this.matchedKeywords,
    required this.isOverdue,
  });

  final String foreshadowingId;
  final String hint;
  final String plantedInSceneLabel;
  final List<String> matchedKeywords;
  final bool isOverdue;
}

class PointInTimeStoryContext {
  const PointInTimeStoryContext({
    required this.sceneId,
    required this.sceneIndex,
    required this.entities,
    this.continuitySummaries = const [],
    this.unresolvedForeshadowing = const [],
    this.resolvedForeshadowing = const [],
    this.overdueForeshadowing = const [],
  });

  final String sceneId;
  final int sceneIndex;
  final List<ContextEntityCard> entities;
  final List<ContextEntityCard> continuitySummaries;
  final List<ContextEntityCard> unresolvedForeshadowing;
  final List<ContextEntityCard> resolvedForeshadowing;
  final List<ContextEntityCard> overdueForeshadowing;

  List<ContextEntityCard> get currentSceneEntities => [
    for (final card in entities)
      if (card.scope == ContextEntityScope.currentScene) card,
  ];

  List<ContextEntityCard> get projectLibraryEntities => [
    for (final card in entities)
      if (card.scope == ContextEntityScope.projectLibrary) card,
  ];
}
