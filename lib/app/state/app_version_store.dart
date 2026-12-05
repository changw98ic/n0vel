import 'dart:async';

import 'package:flutter/widgets.dart';

import 'app_project_scoped_store.dart';
import 'app_version_models.dart';
import 'app_version_storage.dart';
import 'persist_guard.dart';
import 'project_storage.dart';

export 'app_version_models.dart';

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

  bool captureSnapshot({
    required String label,
    required String content,
    VersionSnapshotKind kind = VersionSnapshotKind.auto,
    bool force = false,
  }) {
    if (!_captureSnapshot(label, content, kind, force: force)) return false;
    unawaited(safePersist(_persist, eventBus: eventBus));
    notifyListeners();
    return true;
  }

  Future<bool> captureSnapshotAndPersist({
    required String label,
    required String content,
    VersionSnapshotKind kind = VersionSnapshotKind.auto,
    bool force = false,
  }) async {
    final previousEntries = _entries;
    if (!_captureSnapshot(label, content, kind, force: force)) return false;
    final capturedEntries = _entries;
    try {
      await _persist();
      notifyListeners();
    } catch (_) {
      if (identical(_entries, capturedEntries)) _entries = previousEntries;
      rethrow;
    }
    return true;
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
    final entry = VersionEntry(
      label: label,
      content: content,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
      kind: kind,
      contentHash: hash,
    );
    final entries = _trimEntries([entry, ..._entries]);
    if (!identical(entries.first, entry)) return false;
    markMutated();
    _entries = entries;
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
    String? contentHash,
  }) {
    if (sceneScopeId != activeProjectId) {
      return;
    }
    final hash = contentHash ?? VersionEntry.hashContent(content);
    if (_entries.isNotEmpty) {
      final newest = _entries.first;
      if (newest.kind == VersionSnapshotKind.aiCommit &&
          newest.createdAtMs == createdAtMs &&
          newest.label == label &&
          newest.contentHash == hash) {
        return;
      }
    }
    markMutated();
    _entries = _trimEntries([
      VersionEntry(
        label: label,
        content: content,
        createdAtMs: createdAtMs,
        kind: VersionSnapshotKind.aiCommit,
        contentHash: hash,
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
    _entries = _trimEntries(decoded);
    unawaited(safePersist(_persist, eventBus: eventBus));
    notifyListeners();
  }

  @override
  void onProjectScopeChanged(String previousProjectId, String nextProjectId) {
    _entries = const [];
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
      _entries = _trimEntries(decoded);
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
