import 'package:flutter_test/flutter_test.dart';

import 'package:novel_writer/app/llm/app_llm_canonical_hash.dart';
import 'package:novel_writer/app/state/app_version_storage.dart';
import 'package:novel_writer/app/state/app_version_store.dart';
import 'package:novel_writer/app/state/app_workspace_storage.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';

void main() {
  late AppVersionStore store;
  late InMemoryAppVersionStorage storage;
  late AppWorkspaceStore workspaceStore;

  setUp(() {
    storage = InMemoryAppVersionStorage();
    workspaceStore = AppWorkspaceStore(storage: InMemoryAppWorkspaceStorage());
    store = AppVersionStore(storage: storage, workspaceStore: workspaceStore);
  });

  tearDown(() {
    store.dispose();
    workspaceStore.dispose();
  });

  // ===========================================================================
  // VersionEntry model
  // ===========================================================================

  group('VersionEntry', () {
    test('toJson/fromJson round-trip preserves every kind and timestamp', () {
      final wireValues = [
        'manual',
        'auto',
        'pre_ai_batch',
        'ai_commit',
        'restore',
      ];
      for (final (index, kind) in VersionSnapshotKind.values.indexed) {
        final entry = VersionEntry(
          label: 'chapter-1-draft',
          content: 'Hello',
          createdAtMs: 123,
          kind: kind,
        );
        final json = entry.toJson();
        final restored = VersionEntry.fromJson(json);

        expect(restored.label, 'chapter-1-draft');
        expect(restored.content, 'Hello');
        expect(restored.createdAtMs, 123);
        expect(json['kind'], wireValues[index]);
        expect(restored.kind, kind);
        expect(
          restored.contentHash,
          AppLlmCanonicalHash.domainHash(
            'workbench.version.content.v1',
            'Hello',
          ),
        );
      }
    });

    test('fromJson with empty label defaults to 自动保存版本', () {
      final restored = VersionEntry.fromJson({
        'label': '',
        'content': 'some text',
      });

      expect(restored.label, '自动保存版本');
      expect(restored.content, 'some text');
    });

    test('fromJson with whitespace-only label defaults to 自动保存版本', () {
      final restored = VersionEntry.fromJson({
        'label': '   ',
        'content': 'text',
      });

      expect(restored.label, '自动保存版本');
    });

    test('fromJson with null values uses defaults', () {
      final restored = VersionEntry.fromJson({});

      expect(restored.label, '自动保存版本');
      expect(restored.content, '');
      expect(restored.createdAtMs, 0);
      expect(restored.kind, VersionSnapshotKind.auto);
      expect(restored.contentHash, VersionEntry.hashContent(''));
    });
  });

  // ===========================================================================
  // captureSnapshot
  // ===========================================================================

  group('captureSnapshot', () {
    test('prepends new entry to front', () {
      store.captureSnapshot(label: 'first', content: 'AAA');
      store.captureSnapshot(label: 'second', content: 'BBB');

      expect(store.entries.first.label, 'second');
      expect(store.entries.first.content, 'BBB');
      expect(store.entries[1].label, 'first');
      expect(store.entries[1].content, 'AAA');
    });

    test('retains 50 entries and evicts older auto snapshots first', () {
      for (final kind in VersionSnapshotKind.values) {
        if (kind == VersionSnapshotKind.auto) continue;
        store.captureSnapshot(
          label: kind.wireValue,
          content: kind.wireValue,
          kind: kind,
        );
      }
      for (var i = 0; i < 50; i++) {
        store.captureSnapshot(label: 'v$i', content: 'content-$i');
      }

      expect(store.entries, hasLength(50));
      expect(store.entries.first.label, 'v49');
      expect(store.entries[45].label, 'v4');
      expect(store.entries.skip(46).map((entry) => entry.kind), [
        VersionSnapshotKind.restore,
        VersionSnapshotKind.aiCommit,
        VersionSnapshotKind.preAiBatch,
        VersionSnapshotKind.manual,
      ]);
    });

    test('keeps the 50 newest protected snapshots when they fill history', () {
      for (var i = 0; i <= 50; i++) {
        store.captureSnapshot(
          label: 'v$i',
          content: 'content-$i',
          kind: VersionSnapshotKind.manual,
        );
      }
      expect(store.captureSnapshot(label: 'auto', content: 'auto'), isFalse);

      expect(store.entries, hasLength(50));
      expect(store.entries.first.label, 'v50');
      expect(store.entries.last.label, 'v1');
    });

    test(
      'both capture methods skip only consecutive duplicates unless forced',
      () async {
        var notifications = 0;
        store.addListener(() => notifications++);
        expect(
          await store.captureSnapshotAndPersist(
            label: 'first',
            content: 'text',
          ),
          isTrue,
        );
        expect(
          store.captureSnapshot(label: 'duplicate', content: 'text'),
          isFalse,
        );
        expect(
          await store.captureSnapshotAndPersist(
            label: 'duplicate',
            content: 'text',
          ),
          isFalse,
        );
        expect(notifications, 1);
        expect(store.entries.first.label, 'first');

        await store.captureSnapshotAndPersist(
          label: 'manual',
          content: 'text',
          kind: VersionSnapshotKind.manual,
          force: true,
        );
        store.captureSnapshot(label: 'other', content: 'other');
        await store.captureSnapshotAndPersist(label: 'again', content: 'text');

        final saved = await storage.load(projectId: store.activeProjectId);
        expect(saved, store.exportJson());
        expect(store.entries.take(4).map((entry) => entry.label), [
          'again',
          'other',
          'manual',
          'first',
        ]);
        expect(store.entries[2].kind, VersionSnapshotKind.manual);
        expect(store.entries.first.createdAtMs, greaterThan(0));
      },
    );

    test('updates listeners after capture', () {
      var notifyCount = 0;
      store.addListener(() => notifyCount++);

      store.captureSnapshot(label: 'snap', content: 'text');

      expect(notifyCount, 1);
    });
  });

  test(
    'replaying the committed version leaves the snapshot history unchanged',
    () {
      var notifications = 0;
      store.addListener(() => notifications++);

      void apply(String content) =>
          store.applyCommittedSnapshotFromAuthoringTransaction(
            sceneScopeId: store.activeProjectId,
            label: 'accepted',
            content: content,
            createdAtMs: 42,
          );

      apply('accepted prose');
      apply('accepted prose');
      expect(store.entries.single.kind, VersionSnapshotKind.aiCommit);
      expect(notifications, 1);

      apply('different prose');
      expect(store.entries, hasLength(2));
      expect(notifications, 2);
    },
  );

  // ===========================================================================
  // restoreEntry
  // ===========================================================================

  group('restoreEntry', () {
    test('creates entry with label 恢复版本 and the restored content', () {
      store.captureSnapshot(label: 'draft', content: 'original');
      final target = store.entries.first;

      store.restoreEntry(target);

      expect(store.entries.first.label, '恢复版本');
      expect(store.entries.first.content, 'original');
      expect(store.entries.first.kind, VersionSnapshotKind.restore);
    });

    test('prepends restored entry to front', () {
      store.captureSnapshot(label: 'old', content: 'old-text');
      store.captureSnapshot(label: 'new', content: 'new-text');
      final oldEntry = store.entries[1];

      store.restoreEntry(oldEntry);

      expect(store.entries.first.label, '恢复版本');
      expect(store.entries.first.content, 'old-text');
      expect(store.entries[1].label, 'new');
    });
  });

  // ===========================================================================
  // export/import round-trip
  // ===========================================================================

  group('export/import round-trip', () {
    test('exportJson and importJson preserve all entries', () {
      store.captureSnapshot(label: 'alpha', content: 'aaa');
      store.captureSnapshot(label: 'beta', content: 'bbb');

      final exported = store.exportJson();

      final restored = AppVersionStore(
        storage: InMemoryAppVersionStorage(),
        workspaceStore: workspaceStore,
      );
      addTearDown(restored.dispose);
      restored.importJson(exported);

      expect(restored.entries, hasLength(2));
      expect(restored.entries.first.label, 'beta');
      expect(restored.entries[1].label, 'alpha');
    });

    test('importJson with an empty entries list clears history', () {
      store.captureSnapshot(label: 'extra', content: 'text');
      expect(store.entries, hasLength(1));

      store.importJson({'entries': []});

      expect(store.entries, isEmpty);
    });

    test('importJson with no entries key is a no-op', () {
      store.captureSnapshot(label: 'kept', content: 'data');

      store.importJson({'other': 'stuff'});

      expect(store.entries.any((e) => e.label == 'kept'), isTrue);
    });
  });

  // ===========================================================================
  // project scope change
  // ===========================================================================

  group('project scope change', () {
    test('a new project with no stored snapshots has empty history', () {
      store.captureSnapshot(label: 'custom', content: 'custom-content');
      expect(store.entries.any((e) => e.label == 'custom'), isTrue);

      // Creating a new project changes currentProjectId, which triggers
      // onProjectScopeChanged on all scoped stores.
      workspaceStore.createProject();

      expect(store.entries, isEmpty);
    });
  });
}
