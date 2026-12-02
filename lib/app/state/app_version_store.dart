import 'dart:async';

import 'package:flutter/widgets.dart';

import '../llm/app_llm_canonical_hash.dart';
import 'app_project_scoped_store.dart';
import 'app_version_storage.dart';
import 'persist_guard.dart';
import 'project_storage.dart';

enum VersionSnapshotKind {
  manual('manual'),
  auto('auto'),
  preAiBatch('pre_ai_batch'),
  aiCommit('ai_commit'),
  restore('restore');

  const VersionSnapshotKind(this.wireValue);

  final String wireValue;

  static VersionSnapshotKind fromWireValue(Object? value) =>
      values.firstWhere((kind) => kind.wireValue == value, orElse: () => auto);
}

class VersionEntry {
  const VersionEntry({
    required this.label,
    required this.content,
    this.createdAtMs = 0,
    this.kind = VersionSnapshotKind.auto,
    String? contentHash,
  }) : _contentHash = contentHash;

  final String label;
  final String content;
  final int createdAtMs;
  final VersionSnapshotKind kind;
  final String? _contentHash;

  String get contentHash => switch (_contentHash) {
    null || '' => hashContent(content),
    final hash => hash,
  };

  static String hashContent(String content) =>
      AppLlmCanonicalHash.domainHash('workbench.version.content.v1', content);

  Map<String, Object?> toJson() {
    return {
      'label': label,
      'content': content,
      'createdAtMs': createdAtMs,
      'kind': kind.wireValue,
      'contentHash': contentHash,
    };
  }

  static VersionEntry fromJson(Map<Object?, Object?> json) {
    final label = json['label']?.toString().trim() ?? '';
    final content = json['content']?.toString() ?? '';
    final hash = json['contentHash'];
    return VersionEntry(
      label: label.isEmpty ? '自动保存版本' : label,
      content: content,
      createdAtMs: json['createdAtMs'] as int? ?? 0,
      kind: VersionSnapshotKind.fromWireValue(json['kind']),
      contentHash: hash is String && hash.isNotEmpty
          ? hash
          : hashContent(content),
    );
  }
}

const List<VersionEntry> _defaultVersionEntries = <VersionEntry>[
  VersionEntry(label: '初始版本', content: ''),
];
const String _fallbackVersionProjectId =
    'project-yuechao::scene-05-witness-room';

class AppVersionStore extends AppProjectScopedStore {
  AppVersionStore({
    AppVersionStorage? storage,
    super.workspaceStore,
    super.eventBus,
  }) : _storage = storage ?? createDefaultAppVersionStorage(),
       _entries = const <VersionEntry>[],
       super(fallbackProjectId: _fallbackVersionProjectId) {
    onRestore();
  }

  final AppVersionStorage _storage;
  List<VersionEntry> _entries;

  static const maxEntriesPerScene = 50;

  @override
  ProjectStorage get persistenceStorage => _storage;

  List<VersionEntry> get entries => List.unmodifiable(_entries);

  Map<String, Object?> exportJson() {
    return {
      'entries': [for (final entry in _entries) entry.toJson()],
    };
  }

  void captureSnapshot({
    required String label,
    required String content,
    VersionSnapshotKind kind = VersionSnapshotKind.auto,
    bool force = false,
  }) {
    if (!_captureSnapshot(label, content, kind, force: force)) return;
    unawaited(safePersist(_persist, eventBus: eventBus));
    notifyListeners();
  }

  Future<void> captureSnapshotAndPersist({
    required String label,
    required String content,
    VersionSnapshotKind kind = VersionSnapshotKind.auto,
    bool force = false,
  }) async {
    final previousEntries = _entries;
    if (!_captureSnapshot(label, content, kind, force: force)) return;
    final capturedEntries = _entries;
    try {
      await _persist();
      notifyListeners();
    } catch (_) {
      if (identical(_entries, capturedEntries)) _entries = previousEntries;
      rethrow;
    }
  }

  bool _captureSnapshot(
    String label,
    String content,
    VersionSnapshotKind kind, {
    required bool force,
  }) {
    final hash = VersionEntry.hashContent(content);
    if (!force && _entries.isNotEmpty && _entries.first.contentHash == hash) {
      return false;
    }
    markMutated();
    _entries = _trimEntries([
      VersionEntry(
        label: label,
        content: content,
        createdAtMs: DateTime.now().millisecondsSinceEpoch,
        kind: kind,
        contentHash: hash,
      ),
      ...(_entries.isEmpty ? _defaultVersionEntries : _entries),
    ]);
    return true;
  }

  /// Mirrors a version already committed by the shared authoring-db
  /// transaction.  This must not call [_persist], because that would use a
  /// separate connection after the commit boundary.
  void applyCommittedSnapshotFromAuthoringTransaction({
    required String sceneScopeId,
    required String label,
    required String content,
    int createdAtMs = 0,
  }) {
    if (sceneScopeId != activeProjectId) {
      return;
    }
    markMutated();
    _entries = _trimEntries([
      VersionEntry(
        label: label,
        content: content,
        createdAtMs: createdAtMs,
        kind: VersionSnapshotKind.aiCommit,
        contentHash: VersionEntry.hashContent(content),
      ),
      ..._entries,
    ]);
    notifyListeners();
  }

  void restoreEntry(VersionEntry entry) {
    markMutated();
    _entries = _trimEntries([
      VersionEntry(
        label: '恢复版本',
        content: entry.content,
        createdAtMs: DateTime.now().millisecondsSinceEpoch,
        kind: VersionSnapshotKind.restore,
        contentHash: entry.contentHash,
      ),
      ..._entries,
    ]);
    unawaited(safePersist(_persist, eventBus: eventBus));
    notifyListeners();
  }

  void importJson(Map<String, Object?> data) {
    final rawEntries = data['entries'];
    if (rawEntries is! List) {
      return;
    }
    final decoded = <VersionEntry>[
      for (final item in rawEntries)
        if (item is Map<Object?, Object?>) VersionEntry.fromJson(item),
    ];
    markMutated();
    _entries = decoded.isEmpty
        ? List<VersionEntry>.from(_defaultVersionEntries)
        : _trimEntries(decoded);
    unawaited(safePersist(_persist, eventBus: eventBus));
    notifyListeners();
  }

  @override
  void onProjectScopeChanged(String previousProjectId, String nextProjectId) {
    _entries = List<VersionEntry>.from(_defaultVersionEntries);
  }

  @override
  Future<void> onRestore() async {
    final restoreVersion = mutationVersion;
    final restored = await _storage.load(projectId: activeProjectId);
    if (restoreVersion != mutationVersion || restored == null) {
      return;
    }

    final entries = restored['entries'];
    if (entries is List) {
      final decoded = <VersionEntry>[
        for (final item in entries)
          if (item is Map<Object?, Object?>) VersionEntry.fromJson(item),
      ];
      if (decoded.isNotEmpty) {
        _entries = _trimEntries(decoded);
      }
    }
    notifyListeners();
  }

  Future<void> _persist() async {
    await _storage.save(exportJson(), projectId: activeProjectId);
  }

  List<VersionEntry> _trimEntries(List<VersionEntry> entries) {
    if (entries.length <= maxEntriesPerScene) return entries;
    final protectedCount = entries
        .where((entry) => entry.kind != VersionSnapshotKind.auto)
        .length;
    var autoSlots = maxEntriesPerScene - protectedCount;
    return entries
        .where(
          (entry) => entry.kind != VersionSnapshotKind.auto || autoSlots-- > 0,
        )
        .take(maxEntriesPerScene)
        .toList();
  }

  @override
  Future<void> clearDeletedProjectScope(String projectId) =>
      _storage.clearProject(projectId);
}

class AppVersionScope extends InheritedNotifier<AppVersionStore> {
  const AppVersionScope({
    super.key,
    required AppVersionStore store,
    required super.child,
  }) : super(notifier: store);

  static AppVersionStore of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppVersionScope>();
    assert(scope != null, 'AppVersionScope is missing in the widget tree.');
    return scope!.notifier!;
  }
}
