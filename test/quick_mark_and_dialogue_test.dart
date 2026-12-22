import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/state/app_workspace_storage.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/features/workbench/data/dialogue_speaker_storage.dart';
import 'package:novel_writer/features/workbench/data/dialogue_speaker_storage_io.dart';
import 'package:novel_writer/features/workbench/data/dialogue_speaker_store.dart';
import 'package:novel_writer/features/workbench/data/quick_mark_storage.dart';
import 'package:novel_writer/features/workbench/data/quick_mark_storage_io.dart';
import 'package:novel_writer/features/workbench/data/quick_mark_store.dart';
import 'package:novel_writer/features/workbench/domain/dialogue_parser.dart';
import 'package:novel_writer/features/workbench/domain/quick_mark_models.dart';
import 'package:novel_writer/features/workbench/domain/review_anchor.dart';

void main() {
  const sceneScopeId = 'book::scene';
  const parser = DialogueParser();
  late String dbPath;

  setUp(() async {
    final directory = await Directory.systemTemp.createTemp('workbench_v31_');
    addTearDown(() => directory.delete(recursive: true));
    dbPath = '${directory.path}/authoring.db';
  });

  QuickMarkStore quickMarks({String scope = sceneScopeId}) {
    final store = QuickMarkStore(
      storage: SqliteQuickMarkStorage(dbPath: dbPath),
      fallbackProjectId: scope,
    );
    addTearDown(store.dispose);
    return store;
  }

  DialogueSpeakerStore speakers({String scope = sceneScopeId}) {
    final store = DialogueSpeakerStore(
      storage: SqliteDialogueSpeakerStorage(dbPath: dbPath),
      fallbackProjectId: scope,
    );
    addTearDown(store.dispose);
    return store;
  }

  test('in-memory stores follow the active workspace scene', () async {
    const text = '“回来。”';
    final workspace = AppWorkspaceStore(storage: InMemoryAppWorkspaceStorage());
    addTearDown(workspace.dispose);
    final original = workspace.createProject();
    final marks = QuickMarkStore(
      storage: InMemoryQuickMarkStorage(),
      workspaceStore: workspace,
    );
    addTearDown(marks.dispose);
    final speakerStore = DialogueSpeakerStore(
      storage: InMemoryDialogueSpeakerStorage(),
      workspaceStore: workspace,
    );
    addTearDown(speakerStore.dispose);
    await marks.addAnnotation(
      category: QuickMarkCategory.dialogueRevision,
      documentText: text,
      startOffset: 0,
      endOffset: text.length,
    );
    await speakerStore.setManualSpeaker(
      speakerName: '陈雪',
      documentText: text,
      startOffset: 0,
      endOffset: text.length,
    );

    workspace.createProject();
    expect(marks.annotations, isEmpty);
    expect(speakerStore.overrides, isEmpty);
    workspace.selectProject(original.id);
    expect(
      marks.annotations.single.sceneScopeId,
      workspace.currentSceneScopeId,
    );
    expect(speakerStore.overrides.single.speakerName, '陈雪');
  });

  test(
    'SQLite annotations persist edits and removal within their scene',
    () async {
      final store = quickMarks();
      final added = await store.addAnnotation(
        category: QuickMarkCategory.typo,
        documentText: '雨滴敲着窗台。',
        startOffset: 2,
        endOffset: 4,
      );
      expect(added.sceneScopeId, sceneScopeId);
      expect(added.anchor.quotedText, '敲着');
      expect(added.note, isEmpty);
      expect(store.openAnnotations.single.id, added.id);
      expect(
        QuickMarkAnnotation.fromJson(added.toJson()).toJson(),
        added.toJson(),
      );
      expect(QuickMarkCategory.values.map((category) => category.label), [
        '错别字',
        '表达不自然',
        '人物性格不符',
        '对话需要修改',
        '剧情逻辑问题',
        '节奏问题',
        '需要补充描写',
        '需要删除冗余内容',
        '自定义修改要求',
      ]);

      final updated = await store.updateAnnotation(
        id: added.id,
        category: QuickMarkCategory.unnaturalExpression,
        note: '改成“打在”。',
        status: QuickMarkStatus.resolved,
      );
      expect(updated.createdAtMs, added.createdAtMs);
      expect(store.openAnnotations, isEmpty);
      expect(store.annotationsByCategory(QuickMarkCategory.typo), isEmpty);
      expect(
        store
            .annotationsByCategory(QuickMarkCategory.unnaturalExpression)
            .single,
        same(updated),
      );
      expect(quickMarks().annotations.single.toJson(), updated.toJson());

      final otherScene = quickMarks(scope: 'book::another');
      expect(otherScene.annotations, isEmpty);
      await otherScene.removeAnnotation(added.id);
      expect(quickMarks().annotations.single.id, added.id);

      await store.removeAnnotation(added.id);
      expect(store.annotations, isEmpty);
      expect(quickMarks().annotations, isEmpty);
    },
  );

  test(
    'DialogueSpeakerStore does not remove duplicate overrides before save succeeds',
    () async {
      const text = '“先等等。”';
      final backing = InMemoryDialogueSpeakerStorage();
      DialogueSpeakerOverride override(String id, int updatedAtMs) =>
          DialogueSpeakerOverride(
            id: id,
            sceneScopeId: sceneScopeId,
            speakerName: '旧说话人',
            anchor: ReviewAnchor.fromSelection(
              id: id,
              sceneScopeId: sceneScopeId,
              documentText: text,
              startOffset: 0,
              endOffset: text.length,
            ),
            updatedAtMs: updatedAtMs,
            classification: DialogueClassification.written,
          );
      backing.save(override('existing', 2));
      backing.save(override('duplicate', 1));
      final storage = _FailingDialogueSpeakerStorage(backing);
      final store = DialogueSpeakerStore(
        storage: storage,
        fallbackProjectId: sceneScopeId,
      );
      addTearDown(store.dispose);

      await expectLater(
        store.setManualSpeaker(
          speakerName: '陈雪',
          documentText: text,
          startOffset: 0,
          endOffset: text.length,
        ),
        throwsA(isA<StateError>()),
      );
      expect(
        store.overrides.map((item) => item.id),
        unorderedEquals(['existing', 'duplicate']),
      );
      expect(
        backing.load(sceneScopeId).map((item) => item.id),
        unorderedEquals(['existing', 'duplicate']),
      );

      await expectLater(
        store.setClassification(
          classification: DialogueClassification.excluded,
          documentText: text,
          startOffset: 0,
          endOffset: text.length,
        ),
        throwsA(isA<StateError>()),
      );
      expect(
        store.overrides.map((item) => item.id),
        unorderedEquals(['existing', 'duplicate']),
      );
      expect(
        backing.load(sceneScopeId).map((item) => item.id),
        unorderedEquals(['existing', 'duplicate']),
      );
    },
  );

  test(
    'QuickMarkStore rejects empty sceneScopeId on importAnnotation and returns empty for empty query',
    () async {
      final store = QuickMarkStore(
        storage: InMemoryQuickMarkStorage(),
        fallbackProjectId: '',
      );
      addTearDown(store.dispose);
      expect(store.annotationsForScene(''), isEmpty);
      await expectLater(
        store.importAnnotation(
          sceneScopeId: '',
          category: QuickMarkCategory.typo,
          note: '',
          status: QuickMarkStatus.open,
          documentText: '正文。',
          startOffset: 0,
          endOffset: 2,
          createdAtMs: 1,
          updatedAtMs: 1,
        ),
        throwsStateError,
      );
    },
  );

  test(
    'automatic relocation is transient and manual re-anchoring persists',
    () async {
      const original = '长街尽头积着落叶，透着点点灯光。';
      const selected = '积着落叶';
      const prefix = '🌧️初冬，';
      final store = quickMarks();
      final start = original.indexOf(selected);
      final annotation = await store.addAnnotation(
        category: QuickMarkCategory.expandDescription,
        documentText: original,
        startOffset: start,
        endOffset: start + selected.length,
      );
      store.relocateForText(original);
      expect(
        store.annotations.single.anchor.matchState,
        AnchorMatchState.exact,
      );

      const edited = '$prefix$original';
      store.relocateForText(edited);
      final moved = store.annotations.single.anchor;
      expect(moved.matchState, AnchorMatchState.reanchored);
      expect(moved.effectiveStart, start + prefix.length);
      expect(
        edited.substring(moved.effectiveStart!, moved.effectiveEnd!),
        selected,
      );

      final deleted = original.replaceFirst(selected, '');
      store.relocateForText(deleted);
      final missing = store.annotations.single.anchor;
      expect(missing.matchState, AnchorMatchState.needsRelocation);
      expect(missing.effectiveStart, isNull);
      expect(missing.effectiveEnd, isNull);
      await store.updateAnnotation(id: annotation.id, note: '待扩写');
      expect(store.annotations.single.anchor, missing);
      expect(quickMarks().annotations.single.anchor, annotation.anchor);

      final repaired = await store.manuallyRelocate(
        id: annotation.id,
        documentText: deleted,
        startOffset: 0,
        endOffset: '长街尽头'.length,
      );
      expect(repaired.anchor.matchState, AnchorMatchState.exact);
      expect(repaired.anchor.quotedText, '长街尽头');
      expect(quickMarks().annotations.single.toJson(), repaired.toJson());
    },
  );

  test(
    'dialogue preserves UTF-16 spans and only attributes clear speakers',
    () {
      const text =
          '🌙林默把门推开。林默道：“谁在外面？”\r\n\r\n'
          '「别开门。」陈雪冷声道。『听我的。』\n'
          '"Stay here."\n'
          '林默道：“先等等。”陈雪冷声道。';
      final segments = parser.parse(text, knownCharacterNames: ['林默', '陈雪']);
      expect(segments.map((segment) => segment.index), [1, 2, 3, 4, 5]);
      expect(segments.map((segment) => segment.paragraphIndex), [
        1,
        2,
        2,
        3,
        4,
      ]);
      expect(segments.map((segment) => segment.quoteText), [
        '“谁在外面？”',
        '「别开门。」',
        '『听我的。』',
        '"Stay here."',
        '“先等等。”',
      ]);
      expect(segments.map((segment) => segment.innerText), [
        '谁在外面？',
        '别开门。',
        '听我的。',
        'Stay here.',
        '先等等。',
      ]);
      for (final segment in segments) {
        expect(segment.startOffset, text.indexOf(segment.quoteText));
        expect(
          text.substring(segment.startOffset, segment.endOffset),
          segment.quoteText,
        );
      }
      expect(segments.map((segment) => segment.speaker), [
        '林默',
        '陈雪',
        null,
        null,
        null,
      ]);
      expect(parser.filterBySpeaker(segments, '陈雪'), [segments[1]]);
      expect(parser.filterBySpeaker(segments, null), segments.sublist(2));
    },
  );

  test('an attribution belongs to the correct neighboring dialogue', () {
    final segments = parser.parse(
      '“我先走。”林默道：“等我。”\n陈雪说：\n“晚安。”\n'
      'Alice asked, "Ready?" "Yes," Ben replied.\n'
      '"Wait." Alice said, "I have an idea."',
      knownCharacterNames: ['林默', '陈雪', 'Alice', 'Ben'],
    );
    expect(segments.map((segment) => segment.speaker), [
      null,
      '林默',
      null,
      'Alice',
      'Ben',
      null,
      null,
    ]);
  });

  test('an unclosed straight quote cannot consume dialogue on later lines', () {
    final segments = parser.parse(
      '"Unfinished\r\nAlice said, "Ready?"\n"Yes," Ben replied.',
      knownCharacterNames: ['Alice', 'Ben'],
    );
    expect(segments.map((segment) => segment.quoteText), [
      '"Ready?"',
      '"Yes,"',
    ]);
    expect(segments.map((segment) => segment.speaker), ['Alice', 'Ben']);
  });

  test('a multiline CJK quote can name its speaker on the closing line', () {
    final segments = parser.parse(
      '「下雨了。\n先在屋里等等。」陈雪说。\n\n“别开门。\n听我说完。”林默道。',
      knownCharacterNames: ['陈雪', '林默'],
    );
    expect(segments.map((segment) => segment.speaker), ['陈雪', '林默']);
    expect(segments.map((segment) => segment.paragraphIndex), [1, 3]);
  });

  test(
    'manual speaker names are trimmed and blank names are rejected',
    () async {
      const text = '“先等等。”';
      final store = speakers();
      await expectLater(
        store.setManualSpeaker(
          speakerName: ' \t ',
          documentText: text,
          startOffset: 0,
          endOffset: text.length,
        ),
        throwsArgumentError,
      );
      expect(store.overrides, isEmpty);
      final saved = await store.setManualSpeaker(
        speakerName: ' 陈雪 ',
        documentText: text,
        startOffset: 0,
        endOffset: text.length,
      );
      expect(saved.speakerName, '陈雪');
    },
  );

  test(
    'changing a speaker removes older overrides for the same relocated quote',
    () async {
      const original = '“先等等。”';
      const revised = '林默停步。$original';
      final storage = SqliteDialogueSpeakerStorage(dbPath: dbPath);
      for (final (id, text, time) in [
        ('old', original, 1),
        ('new', revised, 2),
      ]) {
        storage.save(
          DialogueSpeakerOverride(
            id: id,
            sceneScopeId: sceneScopeId,
            speakerName: '旧说话人',
            anchor: ReviewAnchor.fromSelection(
              id: id,
              sceneScopeId: sceneScopeId,
              documentText: text,
              startOffset: text.indexOf(original),
              endOffset: text.length,
            ),
            updatedAtMs: time,
          ),
        );
      }
      final store = speakers();
      final changed = await store.setManualSpeaker(
        speakerName: '陈雪',
        documentText: revised,
        startOffset: revised.indexOf(original),
        endOffset: revised.length,
      );
      expect(changed.id, 'new');
      expect(storage.load(sceneScopeId).map((override) => override.id), [
        'new',
      ]);
      await store.clearManualSpeaker(changed.id);
      expect(speakers().overrides, isEmpty);
    },
  );

  test(
    'quick marks load in creation order and both stores clear exact projects',
    () async {
      const text = '“先等等。”';
      final marksStorage = SqliteQuickMarkStorage(dbPath: dbPath);
      final speakerStorage = SqliteDialogueSpeakerStorage(dbPath: dbPath);
      for (final (id, scope, time) in [
        ('z', 'p1::scene', 1),
        ('b', 'p1::scene', 2),
        ('a', 'p1::scene', 2),
        ('other', 'p10::scene', 1),
      ]) {
        marksStorage.insert(
          QuickMarkAnnotation(
            id: id,
            sceneScopeId: scope,
            category: QuickMarkCategory.dialogueRevision,
            note: '',
            status: QuickMarkStatus.open,
            anchor: ReviewAnchor.fromSelection(
              id: id,
              sceneScopeId: scope,
              documentText: text,
              startOffset: 0,
              endOffset: text.length,
            ),
            createdAtMs: time,
            updatedAtMs: 10 - time,
          ),
        );
      }
      expect(marksStorage.load('p1::scene').map((mark) => mark.id), [
        'z',
        'a',
        'b',
      ]);
      for (final scope in ['p1::scene', 'p10::scene']) {
        await speakers(scope: scope).setManualSpeaker(
          speakerName: '陈雪',
          documentText: text,
          startOffset: 0,
          endOffset: text.length,
        );
      }
      marksStorage.clearProject('p1');
      speakerStorage.clearProject('p1');
      expect(marksStorage.load('p1::scene'), isEmpty);
      expect(speakerStorage.load('p1::scene'), isEmpty);
      expect(marksStorage.load('p10::scene').single.id, 'other');
      expect(speakerStorage.load('p10::scene').single.speakerName, '陈雪');
    },
  );

  test(
    'manual speaker persists, relocates, takes priority, and can be cleared',
    () async {
      const original = '林默道：“把钥匙放在老地方。”';
      const known = ['林默', '陈雪'];
      final store = speakers();
      final originalSegment = parser
          .parse(original, knownCharacterNames: known)
          .single;
      expect(originalSegment.speaker, '林默');
      final override = await store.setManualSpeaker(
        speakerName: '陈雪',
        documentText: original,
        startOffset: originalSegment.startOffset,
        endOffset: originalSegment.endOffset,
      );
      expect(speakers(scope: 'book::other').overrides, isEmpty);

      const edited = '门外骤雨。$original';
      final reopened = speakers();
      final relocated = parser
          .parse(
            edited,
            knownCharacterNames: known,
            manualOverrides: reopened.overrides,
          )
          .single;
      expect(relocated.speaker, '陈雪');
      expect(relocated.isSpeakerManual, isTrue);
      expect(relocated.speakerOverrideId, override.id);
      expect(
        relocated.startOffset,
        originalSegment.startOffset + '门外骤雨。'.length,
      );
      final differentLine = parser
          .parse(
            '林默道：“天气转晴了。”',
            knownCharacterNames: known,
            manualOverrides: reopened.overrides,
          )
          .single;
      expect(differentLine.speaker, '林默');
      expect(differentLine.isSpeakerManual, isFalse);
      final ambiguous = parser.parse(
        '$original\n$original',
        manualOverrides: reopened.overrides,
      );
      expect(ambiguous.map((segment) => segment.isSpeakerManual), [
        false,
        false,
      ]);

      final changed = await reopened.setManualSpeaker(
        speakerName: '旁白',
        documentText: edited,
        startOffset: relocated.startOffset,
        endOffset: relocated.endOffset,
      );
      expect(changed.id, override.id);
      expect(speakers().overrides.single.speakerName, '旁白');
      await reopened.clearManualSpeaker(override.id);
      expect(speakers().overrides, isEmpty);
      expect(
        parser
            .parse(
              edited,
              knownCharacterNames: known,
              manualOverrides: reopened.overrides,
            )
            .single
            .speaker,
        '林默',
      );
    },
  );

  test('dialogue diagnostics detect repetition and the monologue boundary', () {
    final text =
        '“你听我说，先把门关上。”\n'
        '“你听我说，窗户也关上。”\n'
        '「你听我说，先把门关上。」\n'
        '『${'甲' * 200}』\n"${'乙' * 201}"';
    final segments = parser.parse(text);
    final issues = parser.detectIssues(segments);
    expect(issues.map((issue) => (issue.segmentIndex, issue.kind)), [
      (2, DialogueDiagnosticKind.repeatedOpening),
      (3, DialogueDiagnosticKind.repeatedLine),
      (5, DialogueDiagnosticKind.excessiveLength),
    ]);
    for (final issue in issues) {
      expect(
        text.substring(issue.startOffset, issue.endOffset),
        segments[issue.segmentIndex - 1].quoteText,
      );
      expect(issue.message, isNotEmpty);
    }
    final distant = parser.parse(
      '“你听我说，先把门关上。”'
      '${'“嗯。”' * 5}'
      '“你听我说，窗户也关上。”',
    );
    expect(
      parser.detectIssues(distant).map((issue) => issue.kind),
      isNot(contains(DialogueDiagnosticKind.repeatedOpening)),
    );
  });

  test(
    'dialogue segments can be classified as written, monologue, quote, or excluded',
    () async {
      const text =
          '“明天一早出发。”\n'
          '“明天一早出发。”\n'
          '林默道：“这是谁写的？”';
      final store = speakers();
      final segments = parser.parse(text, knownCharacterNames: const ['林默']);
      expect(segments, hasLength(3));
      expect(
        parser
            .detectIssues(segments)
            .map((issue) => (issue.segmentIndex, issue.kind)),
        contains((2, DialogueDiagnosticKind.repeatedLine)),
      );
      final written = await store.setClassification(
        classification: DialogueClassification.written,
        documentText: text,
        startOffset: segments[0].startOffset,
        endOffset: segments[0].endOffset,
      );
      expect(written!.classification, DialogueClassification.written);
      expect(written.speakerName, isEmpty);
      final excluded = await store.setClassification(
        classification: DialogueClassification.excluded,
        documentText: text,
        startOffset: segments[1].startOffset,
        endOffset: segments[1].endOffset,
      );
      expect(excluded!.classification, DialogueClassification.excluded);
      final classified = parser.parse(
        text,
        knownCharacterNames: const ['林默'],
        manualOverrides: store.overrides,
      );
      expect(classified[0].classification, DialogueClassification.written);
      expect(classified[0].speaker, isNull);
      expect(classified[1].isExcluded, isTrue);
      expect(classified[2].speaker, '林默');
      expect(parser.detectIssues(classified), isEmpty);
      final persisted = speakers();
      expect(
        persisted.overrides
            .firstWhere((override) => override.id == written.id)
            .classification,
        DialogueClassification.written,
      );
      await persisted.setClassification(
        classification: DialogueClassification.spoken,
        documentText: text,
        startOffset: segments[0].startOffset,
        endOffset: segments[0].endOffset,
      );
      expect(
        persisted.overrides.any((override) => override.id == written.id),
        isFalse,
      );
    },
  );
}

class _FailingDialogueSpeakerStorage implements DialogueSpeakerStorage {
  _FailingDialogueSpeakerStorage(this._inner);

  final InMemoryDialogueSpeakerStorage _inner;

  @override
  List<DialogueSpeakerOverride> load(String sceneScopeId) =>
      _inner.load(sceneScopeId);

  @override
  void save(DialogueSpeakerOverride override) =>
      throw StateError('Speaker save failed');

  @override
  void remove(String sceneScopeId, String id) =>
      _inner.remove(sceneScopeId, id);

  @override
  void clearProject(String projectId) => _inner.clearProject(projectId);
}
