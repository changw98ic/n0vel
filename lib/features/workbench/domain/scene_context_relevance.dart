import '../../../domain/chapter_outline_matcher.dart';
import '../../../domain/workspace_models.dart';

class SceneContextRelevance {
  SceneContextRelevance({
    required this.scene,
    required this.sceneText,
    required List<WorldNodeRecord> worldNodes,
    required String? pinnedOutlineNodeId,
  }) : _outline = scene == null
           ? null
           : detailedOutlineNodeForScene(
               scene: scene,
               worldNodes: worldNodes,
               pinnedNodeId: pinnedOutlineNodeId,
             );

  final SceneRecord? scene;
  final String sceneText;
  final WorldNodeRecord? _outline;

  late final String _relevanceText = [
    sceneText,
    if (scene case final currentScene?) currentScene.summary,
    if (_outline case final outline?) ...[
      outline.title,
      outline.summary,
      outline.detail,
      outline.ruleSummary,
    ],
  ].join('\n');

  bool includesCharacter(CharacterRecord character) {
    final currentScene = scene;
    if (currentScene != null &&
        character.linkedSceneIds.contains(currentScene.id)) {
      return true;
    }
    return _mentionsName(_relevanceText, character.name.trim());
  }

  bool includesWorldNode(WorldNodeRecord node) {
    final currentScene = scene;
    if (currentScene != null) {
      if (node.linkedSceneIds.contains(currentScene.id)) return true;
      if (_outline?.id == node.id) return true;
    }
    final title = node.title.trim();
    if (title.isNotEmpty && _mentionsName(_relevanceText, title)) return true;
    final location = node.location.trim();
    return location.length >= 2 && _mentionsName(_relevanceText, location);
  }

  static final _latin = RegExp(r'\p{Script=Latin}', unicode: true);

  static bool _mentionsName(String text, String name) {
    if (name.isEmpty) return false;
    if (!_latin.hasMatch(name)) return text.contains(name);
    return RegExp(
      '(?<!\\p{Script=Latin})${RegExp.escape(name)}(?!\\p{Script=Latin})',
      unicode: true,
      caseSensitive: false,
    ).hasMatch(text);
  }
}
