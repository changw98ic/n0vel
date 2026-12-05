import '../domain/dialogue_parser.dart';
import 'dialogue_speaker_storage_stub.dart'
    if (dart.library.io) 'dialogue_speaker_storage_io.dart';

abstract interface class DialogueSpeakerStorage {
  List<DialogueSpeakerOverride> load(String sceneScopeId);
  void save(DialogueSpeakerOverride override);
  void remove(String sceneScopeId, String id);
  void clearProject(String projectId);
}

class InMemoryDialogueSpeakerStorage implements DialogueSpeakerStorage {
  final _overrides = <String, DialogueSpeakerOverride>{};

  @override
  List<DialogueSpeakerOverride> load(String sceneScopeId) => [
    for (final override in _overrides.values)
      if (override.sceneScopeId == sceneScopeId) override,
  ];

  @override
  void save(DialogueSpeakerOverride override) {
    final existing = _overrides[override.id];
    if (existing != null && existing.sceneScopeId != override.sceneScopeId) {
      throw StateError(
        'Speaker override belongs to another scene: ${override.id}',
      );
    }
    _overrides[override.id] = override;
  }

  @override
  void remove(String sceneScopeId, String id) {
    if (_overrides[id]?.sceneScopeId == sceneScopeId) _overrides.remove(id);
  }

  @override
  void clearProject(String projectId) => _overrides.removeWhere(
    (_, override) => override.sceneScopeId.startsWith('$projectId::'),
  );
}

DialogueSpeakerStorage createDefaultDialogueSpeakerStorage() =>
    createDialogueSpeakerStorage();
