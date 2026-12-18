import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/llm/app_llm_client_types.dart';
import 'package:novel_writer/app/llm/app_llm_prompt_invocation.dart';
import 'package:novel_writer/app/llm/app_llm_prompt_release.dart';
import 'package:novel_writer/app/llm/app_llm_prompt_version.dart';
import 'package:novel_writer/app/state/app_authoring_storage_io_support.dart';
import 'package:novel_writer/app/state/authoring_db_schema.dart';
import 'package:novel_writer/domain/prompt_language.dart';
import 'package:novel_writer/features/story_generation/data/scene_literary_quality_evaluator.dart';
import 'package:novel_writer/features/story_generation/domain/contracts/memory_policy.dart';
import 'package:novel_writer/features/story_generation/domain/contracts/settings_contract.dart';
import 'package:novel_writer/features/story_generation/domain/literary_quality_models.dart';
import 'package:novel_writer/features/story_generation/domain/memory_models.dart';
import 'package:novel_writer/features/workbench/data/chapter_quality_engine.dart';
import 'package:novel_writer/features/workbench/data/chapter_quality_report_storage.dart';
import 'package:novel_writer/features/workbench/data/chapter_quality_report_storage_io.dart';
import 'package:novel_writer/features/workbench/data/chapter_quality_report_store.dart';
import 'package:novel_writer/features/workbench/domain/chapter_quality_report_models.dart';
import 'package:novel_writer/features/workbench/domain/local_fast_proofreader.dart';
import 'package:novel_writer/features/workbench/domain/publishing_platform_rubric.dart';
import 'package:novel_writer/features/workbench/domain/review_anchor.dart';
import 'package:sqlite3/sqlite3.dart';

import 'test_support/literary_quality_test_data.dart';

const _project = 'owl';
const _scope = 'owl::tower';
const _otherScope = 'owl::harbor';
const _chapter = 'tower';
const _model = 'workbench-test-model';
const _prose = '柳溪打开塔门。“把钥匙还给我，风太大了。”';
const _revisedProse = '柳溪按住铁门。“把钥匙给我，别让风吹灭灯。”';
const _canon = StoryMemoryChunk(
  id: 'fact-tower-door',
  projectId: _project,
  scopeId: _scope,
  kind: MemorySourceKind.worldFact,
  content: '塔门是红色。',
  tier: MemoryTier.canon,
);

void main() {
  group('local proofreading', () {
    test(
      'anchors short sentences separated by NEL and skips escaped quotes',
      () {
        const run = '她推门。\u0085灯熄灭。人走远。风变冷。去哪里';
        final report = const LocalFastProofreader().check(
          sceneScopeId: _scope,
          documentText: '第一段。\n$run。\n${r'He wrote \" once.'}',
        );
        expect(
          report.findings
              .singleWhere((finding) => finding.title == '连续短句')
              .anchor
              ?.quotedText,
          run,
        );
        expect(
          report.findings.map((finding) => finding.title),
          isNot(contains('引号未闭合')),
        );
      },
    );

    test('keeps cross-scene findings whose excerpt cannot be located', () {
      final report = const LocalFastProofreader().check(
        sceneScopeId: _scope,
        documentText: '海上的信号灯 current 沿着漫长的 堤岸 recent9依次亮了起来。',
        recentSceneTexts: const ['海上的信号灯；current「沿着漫长的堤岸」；recent-9「依次亮了起来」。'],
      );
      final finding = report.findings.singleWhere(
        (finding) => finding.title == '跨场景重复片段',
      );
      expect(finding.anchor, isNull);
    });
    test(
      'anchors cliches, canon conflicts, quotes and punctuation in prose',
      () {
        const text =
            '📘 柳溪不由得停步。\n塔门是蓝色。她看了看，，慢慢走开……\n'
            'He saw the the door.\n「先等等';
        final report = const LocalFastProofreader().check(
          sceneScopeId: _scope,
          documentText: text,
          canonMemories: const [_canon],
        );
        final anchored = {
          for (final finding in report.findings)
            if (finding.anchor case final anchor?) anchor.quotedText: finding,
        };
        expect(report.clicheDensity, greaterThan(0));
        expect(anchored['不由得']!.source, LocalProofreadSource.cliche);
        expect(anchored['不由得']!.anchor!.startOffset, text.indexOf('不由得'));
        expect(anchored['塔门是蓝色']!.source, LocalProofreadSource.canon);
        expect(anchored['，，']!.title, '重复标点');
        expect(anchored['the the']!.title, '重复单词');
        expect(anchored['「']!.title, '引号未闭合');
        expect(anchored, isNot(contains('……')));
        for (final finding in anchored.values) {
          final anchor = finding.anchor!;
          expect(anchor.sceneScopeId, _scope);
          expect(anchor.sourceVersionHash, ReviewAnchor.hashDocument(text));
          expect(
            text.substring(anchor.startOffset, anchor.endOffset),
            anchor.quotedText,
          );
        }

        final narration = const LocalFastProofreader().check(
          sceneScopeId: _scope,
          documentText: '塔门是红色。外面风刮了一夜。',
          canonMemories: const [_canon],
        );
        expect(narration.dialogueRatio, 0);
        expect(
          narration.findings.map((finding) => finding.id),
          contains('hardGate.dialogueRatio'),
        );
        expect(
          narration.findings.map((finding) => finding.source),
          isNot(contains(LocalProofreadSource.canon)),
        );

        final mismatched = const LocalFastProofreader().check(
          sceneScopeId: _scope,
          documentText: '“甲」 「乙” "unfinished',
        );
        expect(
          mismatched.findings
              .where(
                (finding) => finding.source == LocalProofreadSource.punctuation,
              )
              .map((finding) => finding.title),
          containsAll(['引号不匹配', '引号未闭合']),
        );
      },
    );

    test(
      'binds paragraph-relative and cross-scene cliches to current text',
      () {
        const shortRun = '她推门。\t灯熄灭。  人走远。风变冷。去哪里';
        const repeated = '苍白色的，苍白色的，苍白色的。';
        const shared = '海上的信号灯沿着漫长的堤岸依次亮了起来';
        const text = '苍白色的墙靠着石阶。\n\n$shortRun。\n$repeated\n$shared。';
        final report = const LocalFastProofreader().check(
          sceneScopeId: _scope,
          documentText: text,
          recentSceneTexts: const ['潮水退下，$shared。'],
        );
        final cliches = report.findings
            .where((finding) => finding.source == LocalProofreadSource.cliche)
            .toList();
        expect(
          cliches
              .singleWhere((finding) => finding.title == '连续短句')
              .anchor!
              .quotedText,
          shortRun,
        );
        expect(
          cliches
              .singleWhere((finding) => finding.title == '重复形容词')
              .anchor!
              .startOffset,
          text.indexOf(repeated),
        );
        expect(
          cliches
              .singleWhere((finding) => finding.title == '跨场景重复片段')
              .anchor!
              .quotedText,
          shared,
        );
      },
    );
  });

  group('chapter quality', () {
    late String dbPath;
    late SqliteChapterQualityReportStorage storage;
    late ChapterQualityReportStore store;

    setUp(() {
      final directory = Directory.systemTemp.createTempSync('chapter-quality-');
      addTearDown(() => directory.deleteSync(recursive: true));
      dbPath = '${directory.path}/authoring.db';
      storage = SqliteChapterQualityReportStorage(dbPath: dbPath);
      store = ChapterQualityReportStore(
        storage: storage,
        fallbackProjectId: _scope,
      );
      addTearDown(store.dispose);
    });

    test(
      'V31 storage reloads newest first, isolates scenes and clears projects',
      () {
        final first = _storedReport('first', evaluatedAtMs: 1);
        final second = _storedReport('second', evaluatedAtMs: 2);
        final otherScene = _storedReport(
          'elsewhere',
          sceneScopeId: _otherScope,
        );
        final otherProject = _storedReport(
          'outside',
          projectId: 'fox',
          sceneScopeId: 'fox::tower',
        );
        for (final record in [first, second, otherScene, otherProject]) {
          store.upsertReport(record);
        }
        expect(store.reports.map((report) => report.id), ['second', 'first']);
        expect(store.latestReport!.id, 'second');
        store.markStaleIfContentChanged('second');
        expect(store.reports.map((report) => report.status), [
          QualityReportStatus.ready,
          QualityReportStatus.stale,
        ]);
        final reopenedStorage = SqliteChapterQualityReportStorage(
          dbPath: dbPath,
        );
        final reopened = ChapterQualityReportStore(
          storage: reopenedStorage,
          fallbackProjectId: _scope,
        );
        addTearDown(reopened.dispose);
        expect(
          reopened.reports.map((report) => report.toJson()).toList(),
          store.reports.map((report) => report.toJson()).toList(),
        );
        expect(
          reopenedStorage.loadForScene(_otherScope).single.toJson(),
          otherScene.toJson(),
        );
        expect(
          reopenedStorage.findByDedupKey(_scope, 'first', 'v1')!.status,
          QualityReportStatus.stale,
        );
        expect(
          withAuthoringDb(
            dbPath,
            (db) => db.select('PRAGMA user_version').single['user_version'],
          ),
          authoringDatabaseVersion,
        );
        reopenedStorage.clearProject(_project);
        expect(reopenedStorage.loadForScene(_scope), isEmpty);
        expect(reopenedStorage.loadForScene(_otherScope), isEmpty);
        expect(
          reopenedStorage.loadForScene('fox::tower').single.toJson(),
          otherProject.toJson(),
        );
      },
    );

    test(
      'standalone inputs bind to V2 authority and measured local evidence',
      () {
        final settings = _TestSettings((_) => _reply());
        final engine = _engine(store, settings);
        const draft = '塔门是蓝色。';
        final input = engine.buildWorkbenchEvaluationInput(
          projectId: _project,
          sceneScopeId: _scope,
          chapterKey: _chapter,
          prose: draft,
          canonMemories: const [_canon],
        );
        input.calibration.validateAuthority(
          rubricVersion: input.rubricVersion,
          promptReleaseHash: engine.promptReleaseHash,
        );
        expect(
          input.calibration.certification.status,
          EvaluatorPolicyCertificationStatus.development,
        );
        expect(input.calibration.overallConfidence, 0);
        expect(input.contractChain.sceneContract.chapterId, _chapter);
        expect(input.contractChain.sceneContract.sceneId, _scope);
        expect(input.contractChain.sceneContract.requiredFactRefs, [_canon.id]);
        expect(
          NarrativeContractChain.fromJson(
            input.contractChain.toJson(),
          ).chainHash,
          input.contractChain.chainHash,
        );
        expect(
          ProjectVoiceProfile.fromJson(input.voiceProfile.toJson()).profileHash,
          input.voiceProfile.profileHash,
        );
        expect(
          SceneCraftContract.fromJson(
            input.sceneCraftContract.toJson(),
          ).craftHash,
          input.sceneCraftContract.craftHash,
        );
        expect(
          input.ledgerSnapshotHash,
          input.contractChain.sceneContract.sourceLedgerHash,
        );
        expect(input.deterministicGate.passed, isFalse);
        expect(
          input.deterministicGate.failureCodes,
          unorderedEquals(['hardGate.dialogueRatio', 'canon']),
        );
        final result = const SceneLiteraryQualityOutputParser().parse(
          rawOutput: _reply().text!,
          input: input,
          promptReleaseHash: engine.promptReleaseHash,
          providerModel: _model,
        );
        expect(result.proseHash, input.proseHash);
        expect(result.evidenceHash, result.canonicalHash);
        expect(
          result.deterministicGate.evidenceHash,
          input.deterministicGate.evidenceHash,
        );
        expect(settings.calls, 0);
      },
    );

    test(
      'completion checks preference, AI readiness and nonblank prose',
      () async {
        var enabled = false;
        var ready = true;
        final settings = _TestSettings((_) => _reply());
        final engine = _engine(
          store,
          settings,
          enabled: () => enabled,
          ready: () => ready,
        );
        expect(_complete(engine, _prose), isNull);
        enabled = true;
        ready = false;
        expect(_complete(engine, _prose), isNull);
        ready = true;
        expect(_complete(engine, '  \n'), isNull);
        expect(
          () => _enqueue(engine, '  \n', force: true),
          throwsArgumentError,
        );
        expect(store.reports, isEmpty);
        expect(settings.calls, 0);

        final queued = _complete(engine, _prose)!;
        expect(queued.status, QualityReportStatus.queued);
        expect(store.latestReport!.id, queued.id);
        expect(settings.calls, 0);
        await engine.waitForIdle();
        expect(
          store.latestReport!.status,
          QualityReportStatus.ready,
          reason: store.latestReport!.errorSummary,
        );
        expect(settings.calls, 1);
        expect(
          store.latestReport!.contentHash,
          ReviewAnchor.hashDocument(_prose),
        );
        expect(
          store.latestReport!.layeredResult!.deterministicGate.passed,
          isTrue,
        );
      },
    );

    test(
      'undo restores the cached report without another model request',
      () async {
        final settings = _TestSettings((_) => _reply());
        final engine = _engine(store, settings);
        final first = _enqueue(engine, _prose, force: false);
        await engine.waitForIdle();
        engine.onDraftContentChanged(_scope, _revisedProse);
        expect(store.latestReport!.status, QualityReportStatus.stale);
        engine.onDraftContentChanged(_scope, _prose);
        expect(store.latestReport!.status, QualityReportStatus.ready);
        expect(_enqueue(engine, _prose, force: false).id, first.id);
        await engine.waitForIdle();
        expect(settings.calls, 1);
      },
    );

    test('model and canon changes invalidate the saved rating', () async {
      var model = _model;
      final settings = _TestSettings((_) => _reply(providerModel: model));
      final engine = _engine(store, settings, modelRelease: () => model);
      final first = _enqueue(engine, _prose, force: false);
      await engine.waitForIdle();
      model = 'revised-model';
      final second = _enqueue(engine, _prose, force: false);
      await engine.waitForIdle();
      final third = _enqueue(
        engine,
        _prose,
        force: false,
        canon: const [_canon],
      );
      await engine.waitForIdle();
      expect({
        first.evaluatorVersion,
        second.evaluatorVersion,
        third.evaluatorVersion,
      }, hasLength(3));
      expect(settings.calls, 3);
      expect(
        _enqueue(engine, _prose, force: false, canon: const [_canon]).id,
        third.id,
      );
      expect(
        store.reports.map((report) => report.status),
        everyElement(QualityReportStatus.ready),
      );
    });

    test(
      'standalone reviews use the requested model when the provider omits its model',
      () async {
        final settings = _TestSettings((_) => _reply(providerModel: '  '));
        final engine = _engine(store, settings);
        _complete(engine, _prose);
        await engine.waitForIdle();
        final report = store.latestReadyReport!;
        expect(report.tokenUsage!.providerModel, _model);
        expect(
          report.layeredResult!.evaluatorVerdicts.single.evaluatorRelease,
          _model,
        );
      },
    );

    test(
      'ready content deduplicates across reopen and force rerates',
      () async {
        final settings = _TestSettings((_) => _reply());
        final engine = _engine(store, settings);
        final first = _complete(engine, _prose)!;
        await engine.waitForIdle();

        final reopened = ChapterQualityReportStore(
          storage: storage,
          fallbackProjectId: _scope,
        );
        addTearDown(reopened.dispose);
        final reopenedEngine = _engine(reopened, settings);
        final duplicate = _complete(reopenedEngine, _prose)!;
        expect(duplicate.id, first.id);
        expect(duplicate.status, QualityReportStatus.ready);
        await reopenedEngine.waitForIdle();
        expect(settings.calls, 1);

        final forced = _enqueue(reopenedEngine, _prose, force: true);
        expect(forced.id, isNot(first.id));
        expect(forced.status, QualityReportStatus.queued);
        await reopenedEngine.waitForIdle();
        expect(settings.calls, 2);
        expect(reopened.latestReport!.id, forced.id);
        expect(reopened.latestReport!.status, QualityReportStatus.ready);
        expect(reopened.previousReadyReport!.id, first.id);
      },
    );

    test(
      'changes after scoring stale the report and preserve all seven deltas',
      () async {
        final previousScores = [83, 84, 85, 86, 87, 88, 89];
        final currentScores = [84, 86, 88, 90, 92, 94, 96];
        final settings = _TestSettings(
          (call) => call == 1
              ? _reply(
                  scores: previousScores,
                  findings: {
                    'f1': 'Resolved wording.',
                    'f2': 'Opening wording.',
                  },
                )
              : _reply(
                  scores: currentScores,
                  findings: {
                    'f1': '  opening   wording. ',
                    'f2': 'New phrasing.',
                  },
                ),
        );
        final engine = _engine(store, settings);
        final first = _complete(engine, _prose)!;
        await engine.waitForIdle();
        engine.onDraftContentChanged(_scope, _revisedProse);
        expect(store.latestReport!.status, QualityReportStatus.stale);

        _complete(engine, _revisedProse);
        await engine.waitForIdle();
        final reopened = ChapterQualityReportStore(
          storage: SqliteChapterQualityReportStorage(dbPath: dbPath),
          fallbackProjectId: _scope,
        );
        addTearDown(reopened.dispose);
        expect(reopened.latestReport!.toJson(), store.latestReport!.toJson());
        final report = reopened.latestReport!;
        expect(
          report.layeredResult!.evidenceHash,
          report.layeredResult!.canonicalHash,
        );
        expect(report.tokenUsage!.toJson(), {
          'promptTokens': 124,
          'completionTokens': 56,
          'totalTokens': 180,
          'providerModel': _model,
        });
        expect(reopened.previousReadyReport!.id, first.id);
        final comparison = reopened.comparison!;
        expect(comparison.dimensionDeltas, {
          'prosePrecision': 1.0,
          'paragraphFunction': 2.0,
          'scenePressure': 3.0,
          'characterVoice': 4.0,
          'informationControl': 5.0,
          'coherence': 6.0,
          'completenessAndTurn': 7.0,
        });
        expect(comparison.overallDelta, closeTo(3.73, 0.000001));
        expect(comparison.resolvedFindingsCount, 1);
        expect(comparison.newFindingsCount, 1);
        expect(
          () => ChapterQualityComparison(
            previous: comparison.previous,
            current: comparison.current.copyWith(layeredResult: null),
          ),
          throwsArgumentError,
        );
      },
    );

    test(
      'in-flight edits stale the old score and coalesce pending drafts',
      () async {
        final started = Completer<void>();
        final firstReply = Completer<AppLlmChatResult>();
        final settings = _TestSettings((call) {
          if (call == 1) {
            started.complete();
            return firstReply.future;
          }
          return _reply();
        });
        final engine = _engine(store, settings);
        final first = _complete(engine, _prose)!;
        await started.future;
        expect(store.latestReport!.status, QualityReportStatus.running);
        expect(_complete(engine, _prose)!.id, first.id);

        final middle = _complete(engine, _revisedProse)!;
        const newestProse = '柳溪关上门。“灯还亮着，别松手。”';
        final newest = _complete(engine, newestProse)!;
        expect(_complete(engine, newestProse)!.id, newest.id);
        expect(settings.calls, 1);
        firstReply.complete(_reply());
        await engine.waitForIdle();

        expect(settings.calls, 2);
        final history = {
          for (final report in storage.loadForScene(_scope)) report.id: report,
        };
        expect(history[first.id]!.status, QualityReportStatus.stale);
        expect(history[first.id]!.layeredResult, isNotNull);
        expect(history, isNot(contains(middle.id)));
        expect(history[newest.id]!.status, QualityReportStatus.ready);
        expect(store.latestReport!.id, newest.id);
      },
    );

    test(
      'keeps the latest score and comparison while rerating and after a failure',
      () async {
        final started = Completer<void>();
        final reply = Completer<AppLlmChatResult>();
        final settings = _TestSettings((call) {
          if (call < 3) return _reply();
          started.complete();
          return reply.future;
        });
        final engine = _engine(store, settings);
        final first = _enqueue(engine, _prose, force: false);
        await engine.waitForIdle();
        final second = _enqueue(engine, _revisedProse, force: false);
        await engine.waitForIdle();
        final rerate = _enqueue(engine, _revisedProse, force: true);
        expect(
          storage
              .loadForScene(_scope)
              .singleWhere((report) => report.id == rerate.id)
              .status,
          QualityReportStatus.queued,
        );
        expect(store.latestReadyReport!.id, second.id);
        await started.future;
        expect(store.comparison!.current.id, second.id);
        expect(store.previousReadyReport!.id, first.id);
        reply.complete(
          const AppLlmChatResult.failure(
            failureKind: AppLlmFailureKind.unauthorized,
          ),
        );
        await engine.waitForIdle();
        expect(
          storage
              .loadForScene(_scope)
              .singleWhere((report) => report.id == rerate.id)
              .status,
          QualityReportStatus.failed,
        );
        expect(store.latestReadyReport!.id, second.id);
        expect(store.comparison!.previous.id, first.id);
        expect(_enqueue(engine, _revisedProse, force: false).id, second.id);
      },
    );

    test(
      'a SQLite lock while saving failure leaves newer evaluations runnable',
      () async {
        final lockedStorage = _LockFailedWriteStorage(storage, dbPath);
        final lockedStore = ChapterQualityReportStore(
          storage: lockedStorage,
          fallbackProjectId: _scope,
        );
        addTearDown(lockedStore.dispose);
        final started = Completer<void>();
        final reply = Completer<AppLlmChatResult>();
        final settings = _TestSettings((call) {
          if (call == 2) return _reply();
          started.complete();
          return reply.future;
        });
        final engine = _engine(lockedStore, settings);
        final first = _enqueue(engine, _prose, force: false);
        await started.future;
        final next = _enqueue(engine, _revisedProse, force: false);
        reply.complete(
          const AppLlmChatResult.failure(
            failureKind: AppLlmFailureKind.unauthorized,
          ),
        );
        await engine.waitForIdle();

        final reports = {
          for (final report in storage.loadForScene(_scope)) report.id: report,
        };
        expect(lockedStorage.failureWriteAttempts, 1);
        expect(reports[first.id]!.status, QualityReportStatus.running);
        expect(reports[next.id]!.status, QualityReportStatus.ready);
        expect(settings.calls, 2);
      },
    );

    test(
      'draft event alone invalidates a running score for its own scene',
      () async {
        final started = Completer<void>();
        final reply = Completer<AppLlmChatResult>();
        final settings = _TestSettings((_) {
          started.complete();
          return reply.future;
        });
        final engine = _engine(store, settings);
        store.upsertReport(_storedReport('other', sceneScopeId: _otherScope));
        _complete(engine, _prose);
        await started.future;
        engine.onDraftContentChanged(_scope, _revisedProse);
        reply.complete(_reply());
        await engine.waitForIdle();
        expect(store.latestReport!.status, QualityReportStatus.stale);
        expect(store.latestReport!.layeredResult, isNotNull);
        expect(
          storage.loadForScene(_otherScope).single.status,
          QualityReportStatus.ready,
        );
      },
    );

    test('in-flight completion does not recreate a cleared project', () async {
      final started = Completer<void>();
      final reply = Completer<AppLlmChatResult>();
      final settings = _TestSettings((_) {
        started.complete();
        return reply.future;
      });
      final engine = _engine(store, settings);
      _complete(engine, _prose);
      await started.future;
      storage.clearProject(_project);
      reply.complete(_reply());
      await engine.waitForIdle();
      expect(storage.loadForScene(_scope), isEmpty);
    });

    test(
      'evaluator failures persist and the scene can be rated again',
      () async {
        final settings = _TestSettings(
          (call) => call == 1
              ? const AppLlmChatResult.failure(
                  failureKind: AppLlmFailureKind.unauthorized,
                  detail: 'test model denied the request',
                )
              : _reply(withUsage: false),
        );
        final engine = _engine(store, settings);
        final statuses = <QualityReportStatus>[];
        store.addListener(() => statuses.add(store.latestReport!.status));
        final initial = _complete(engine, _prose)!;
        await engine.waitForIdle();
        final failed = storage.loadForScene(_scope).single;
        expect(failed.id, initial.id);
        expect(failed.status, QualityReportStatus.failed);
        expect(failed.errorSummary, contains('test model denied the request'));
        expect(failed.layeredResult, isNull);
        expect(statuses, [
          QualityReportStatus.queued,
          QualityReportStatus.running,
          QualityReportStatus.failed,
        ]);

        _complete(engine, _prose);
        await engine.waitForIdle();
        expect(settings.calls, 2);
        expect(store.latestReport!.status, QualityReportStatus.ready);
        expect(store.latestReport!.tokenUsage, isNull);
        expect(
          store
              .latestReport!
              .layeredResult!
              .evaluatorVerdicts
              .single
              .evaluatorRelease,
          _model,
        );
      },
    );

    test('a failed running write leaves a persisted failed report', () async {
      withAuthoringDb(
        dbPath,
        (db) => db.execute('''
          CREATE TRIGGER reject_running_quality_report
          BEFORE INSERT ON workbench_quality_reports
          WHEN NEW.status = 'running'
          BEGIN
            SELECT RAISE(ABORT, 'test running write rejected');
          END
          '''),
      );
      final settings = _TestSettings((_) => _reply());
      final engine = _engine(store, settings);
      final statuses = <QualityReportStatus>[];
      store.addListener(() => statuses.add(store.latestReport!.status));

      final queued = _complete(engine, _prose)!;
      await engine.waitForIdle();

      final report = storage.loadForScene(_scope).single;
      expect(report.id, queued.id);
      expect(report.status, QualityReportStatus.failed);
      expect(report.errorSummary, contains('test running write rejected'));
      expect(settings.calls, 0);
      expect(statuses, [
        QualityReportStatus.queued,
        QualityReportStatus.failed,
      ]);
    });

    test(
      'comparison ignores cross-track reports and parses platformTrack from evaluatorVersion',
      () async {
        final settings = _TestSettings(
          (call) => _reply(
            scores: call == 1
                ? [80, 80, 80, 80, 80, 80, 80]
                : [90, 90, 90, 90, 90, 90, 90],
          ),
        );
        final engine = _engine(store, settings);

        engine.enqueueEvaluation(
          projectId: _project,
          sceneScopeId: _scope,
          chapterKey: _chapter,
          prose: _prose,
          platformTrack: PublishingPlatformTrack.qidian,
          force: true,
        );
        await engine.waitForIdle();
        expect(
          store.latestReadyReport!.platformTrack,
          PublishingPlatformTrack.qidian,
        );
        expect(store.comparison, isNull);

        engine.enqueueEvaluation(
          projectId: _project,
          sceneScopeId: _scope,
          chapterKey: _chapter,
          prose: _revisedProse,
          platformTrack: PublishingPlatformTrack.jjwxc,
          force: true,
        );
        await engine.waitForIdle();
        expect(
          store.latestReadyReport!.platformTrack,
          PublishingPlatformTrack.jjwxc,
        );
        // Cross-track history must not produce a misleading delta.
        expect(store.comparison, isNull);

        engine.enqueueEvaluation(
          projectId: _project,
          sceneScopeId: _scope,
          chapterKey: _chapter,
          prose: _prose,
          platformTrack: PublishingPlatformTrack.jjwxc,
          force: true,
        );
        await engine.waitForIdle();
        expect(store.comparison, isNotNull);
        expect(
          store.comparison!.previous.platformTrack,
          PublishingPlatformTrack.jjwxc,
        );
        expect(
          store.comparison!.current.platformTrack,
          PublishingPlatformTrack.jjwxc,
        );
      },
    );

    test('startup recovers persisted queued and running reports as failed', () {
      storage.save(
        _storedReport(
          'orphaned-queued',
          evaluatedAtMs: 100,
        ).copyWith(status: QualityReportStatus.queued),
      );
      storage.save(
        _storedReport(
          'orphaned-running',
          evaluatedAtMs: 200,
        ).copyWith(status: QualityReportStatus.running),
      );
      storage.save(
        _storedReport(
          'completed-ready',
          evaluatedAtMs: 50,
        ).copyWith(status: QualityReportStatus.ready),
      );

      final reopened = ChapterQualityReportStore(
        storage: SqliteChapterQualityReportStorage(dbPath: dbPath),
        fallbackProjectId: _scope,
      );
      addTearDown(reopened.dispose);

      final byId = {for (final r in reopened.reports) r.id: r};
      expect(byId['orphaned-queued']!.status, QualityReportStatus.failed);
      expect(byId['orphaned-queued']!.errorSummary, contains('中断'));
      expect(byId['orphaned-running']!.status, QualityReportStatus.failed);
      expect(byId['orphaned-running']!.errorSummary, contains('中断'));
      expect(byId['completed-ready']!.status, QualityReportStatus.ready);
    });

    test(
      'workbench tolerant JSON parser handles code fences, trailing text, extra keys, and shifted evidence offsets',
      () async {
        final payload = cleanLiteraryQualityModelOutput();
        (payload['craft'] as Map<String, Object?>)['craftOverall'] = 88.5;
        payload['findings'] = [
          {
            'findingId': 'f-offset',
            'findingClass': 'styleChoice',
            'severity': 'note',
            'axis': 'prose',
            'code': 'workbench-test-note',
            'claim': '开门动作可以更利落。',
            'evidence': [
              {'startOffset': 7, 'endOffset': 9, 'localExcerpt': '塔门'},
            ],
            'contractRefs': <String>[],
            'suggestedAction': 'acceptWithNote',
            'effectiveFunction': null,
            'expectedReturnCondition': null,
            'deviationAuthorizationRefs': <Object?>[],
          },
        ];
        final wrapped =
            '以下是评审结果：\n```json\n${jsonEncode(payload)}\n```\n希望这些建议有帮助。';
        final settings = _TestSettings(
          (_) => AppLlmChatResult.success(
            text: wrapped,
            promptTokens: 100,
            completionTokens: 50,
            totalTokens: 150,
            providerModel: _model,
          ),
        );
        final engine = _engine(store, settings);

        engine.enqueueEvaluation(
          projectId: _project,
          sceneScopeId: _scope,
          chapterKey: _chapter,
          prose: _prose,
          force: true,
        );
        await engine.waitForIdle();

        final report = store.latestReadyReport;
        expect(report, isNotNull);
        expect(report!.status, QualityReportStatus.ready);
        final evidence = report.layeredResult!.findings.single.evidence.single;
        expect(evidence.localExcerpt, '塔门');
        expect(
          _prose.substring(evidence.startOffset, evidence.endOffset),
          '塔门',
        );
      },
    );

    test(
      'different platform tracks run concurrently in parallel with isolated reports',
      () async {
        final qidianStarted = Completer<void>();
        final jjwxcStarted = Completer<void>();
        final qidianReply = Completer<AppLlmChatResult>();
        final jjwxcReply = Completer<AppLlmChatResult>();
        var inFlight = 0;
        var maxConcurrent = 0;

        final settings = _TestSettings((call) async {
          inFlight++;
          if (inFlight > maxConcurrent) maxConcurrent = inFlight;
          try {
            if (call == 1) {
              qidianStarted.complete();
              return await qidianReply.future;
            }
            jjwxcStarted.complete();
            return await jjwxcReply.future;
          } finally {
            inFlight--;
          }
        });
        final engine = _engine(store, settings);

        engine.enqueueEvaluation(
          projectId: _project,
          sceneScopeId: _scope,
          chapterKey: _chapter,
          prose: _prose,
          platformTrack: PublishingPlatformTrack.qidian,
          force: true,
        );
        engine.enqueueEvaluation(
          projectId: _project,
          sceneScopeId: _scope,
          chapterKey: _chapter,
          prose: _prose,
          platformTrack: PublishingPlatformTrack.jjwxc,
          force: true,
        );

        await Future.wait([qidianStarted.future, jjwxcStarted.future]);
        expect(maxConcurrent, 2);

        jjwxcReply.complete(_reply(scores: [94, 94, 94, 94, 94, 94, 94]));
        qidianReply.complete(_reply(scores: [88, 88, 88, 88, 88, 88, 88]));
        await engine.waitForIdle();

        final qidian = store.latestReadyReportForTrack(
          PublishingPlatformTrack.qidian,
        );
        final jjwxc = store.latestReadyReportForTrack(
          PublishingPlatformTrack.jjwxc,
        );
        expect(qidian, isNotNull);
        expect(jjwxc, isNotNull);
        expect(qidian!.overallScore, closeTo(88.0, 0.01));
        expect(jjwxc!.overallScore, closeTo(94.0, 0.01));
      },
    );

    test(
      'tomato track workbench tolerant parser filters unknown contractRefs while strict parser rejects them',
      () async {
        final settings = _TestSettings((_) => throw StateError('unused'));
        final helperEngine = _engine(store, settings);
        final input = helperEngine.buildWorkbenchEvaluationInput(
          projectId: _project,
          sceneScopeId: _scope,
          chapterKey: _chapter,
          prose: _prose,
          modelRelease: _model,
          platformTrack: PublishingPlatformTrack.tomato,
        );
        final validRef = input.contractRefAllowlist.first;
        final payload = cleanLiteraryQualityModelOutput();
        payload['findings'] = [
          {
            'findingId': 'f-tomato-ref',
            'findingClass': 'styleChoice',
            'severity': 'note',
            'axis': 'rhythm',
            'code': 'tomato-opening-hook',
            'claim': '前300字冲突节奏可再前置。',
            'evidence': [
              {'startOffset': 0, 'endOffset': 6, 'localExcerpt': '柳溪打开塔门'},
            ],
            'contractRefs': [validRef, 'tomato', '番茄小说-前300字冲突'],
            'suggestedAction': 'acceptWithNote',
            'effectiveFunction': null,
            'expectedReturnCondition': null,
            'deviationAuthorizationRefs': <Object?>[],
          },
        ];
        final rawJson = jsonEncode(payload);

        expect(
          () => const SceneLiteraryQualityOutputParser().parse(
            rawOutput: rawJson,
            input: input,
            promptReleaseHash: 'sha256:test-prompt-release',
            providerModel: _model,
            tolerant: false,
          ),
          throwsA(
            isA<SceneLiteraryQualityEvaluationException>().having(
              (e) => e.code,
              'code',
              'invalid_model_output',
            ),
          ),
        );

        final tomatoSettings = _TestSettings(
          (_) => AppLlmChatResult.success(
            text: rawJson,
            promptTokens: 100,
            completionTokens: 50,
            totalTokens: 150,
            providerModel: _model,
          ),
        );
        final engine = _engine(store, tomatoSettings);
        engine.enqueueEvaluation(
          projectId: _project,
          sceneScopeId: _scope,
          chapterKey: _chapter,
          prose: _prose,
          platformTrack: PublishingPlatformTrack.tomato,
          force: true,
        );
        await engine.waitForIdle();

        final report = store.latestReadyReportForTrack(
          PublishingPlatformTrack.tomato,
        );
        expect(report, isNotNull);
        expect(report!.status, QualityReportStatus.ready);
        expect(report.layeredResult!.findings.single.contractRefs, [validRef]);
      },
    );
  });
}

ChapterQualityEngine _engine(
  ChapterQualityReportStore store,
  _TestSettings settings, {
  bool Function()? enabled,
  bool Function()? ready,
  String Function()? modelRelease,
}) => ChapterQualityEngine(
  reportStore: store,
  evaluatorFactory: () =>
      SceneLiteraryQualityEvaluator(settingsStore: settings),
  evaluatorModelRelease: modelRelease ?? () => _model,
  proofreader: const LocalFastProofreader(),
  isAutoRatingEnabled: enabled ?? () => true,
  isAiReady: ready ?? () => true,
);

ChapterQualityReportRecord? _complete(
  ChapterQualityEngine engine,
  String prose,
) => engine.onSceneMarkedCompleted(
  projectId: _project,
  sceneScopeId: _scope,
  chapterKey: _chapter,
  prose: prose,
);

ChapterQualityReportRecord _enqueue(
  ChapterQualityEngine engine,
  String prose, {
  required bool force,
  List<StoryMemoryChunk> canon = const [],
}) => engine.enqueueEvaluation(
  projectId: _project,
  sceneScopeId: _scope,
  chapterKey: _chapter,
  prose: prose,
  force: force,
  canonMemories: canon,
);

ChapterQualityReportRecord _storedReport(
  String id, {
  String projectId = _project,
  String sceneScopeId = _scope,
  int evaluatedAtMs = 0,
}) => ChapterQualityReportRecord(
  id: id,
  projectId: projectId,
  sceneScopeId: sceneScopeId,
  chapterKey: _chapter,
  contentHash: id,
  evaluatorVersion: 'v1',
  status: QualityReportStatus.ready,
  evaluatedAtMs: evaluatedAtMs,
);

AppLlmChatResult _reply({
  List<int>? scores,
  Map<String, String> findings = const {},
  bool withUsage = true,
  String? providerModel = _model,
}) {
  final output = cleanLiteraryQualityModelOutput();
  if (scores != null) {
    output['craft'] = {
      'dimensions': Map.fromIterables(CraftScore.weights.keys, scores),
    };
  }
  output['findings'] = [
    for (final MapEntry(key: id, value: claim) in findings.entries)
      {
        'findingId': id,
        'findingClass': 'styleChoice',
        'severity': 'note',
        'axis': 'prose',
        'code': 'workbench-test-note',
        'claim': claim,
        'evidence': [
          {'startOffset': 0, 'endOffset': 2, 'localExcerpt': '柳溪'},
        ],
        'contractRefs': <String>[],
        'suggestedAction': 'acceptWithNote',
        'effectiveFunction': null,
        'expectedReturnCondition': null,
        'deviationAuthorizationRefs': <Object?>[],
      },
  ];
  return AppLlmChatResult.success(
    text: jsonEncode(output),
    promptTokens: withUsage ? 124 : null,
    completionTokens: withUsage ? 56 : null,
    totalTokens: withUsage ? 180 : null,
    providerModel: providerModel,
  );
}

final class _LockFailedWriteStorage implements ChapterQualityReportStorage {
  _LockFailedWriteStorage(this.storage, this.dbPath);

  final SqliteChapterQualityReportStorage storage;
  final String dbPath;
  int failureWriteAttempts = 0;

  @override
  bool save(ChapterQualityReportRecord report, {bool requireExisting = false}) {
    if (report.status != QualityReportStatus.failed) {
      return storage.save(report, requireExisting: requireExisting);
    }
    failureWriteAttempts++;
    final lock = sqlite3.open(dbPath);
    try {
      lock.execute('BEGIN IMMEDIATE');
      return storage.save(report, requireExisting: requireExisting);
    } finally {
      lock.dispose();
    }
  }

  @override
  List<ChapterQualityReportRecord> loadForScene(String sceneScopeId) =>
      storage.loadForScene(sceneScopeId);

  @override
  ChapterQualityReportRecord? findByDedupKey(
    String sceneScopeId,
    String contentHash,
    String evaluatorVersion,
  ) => storage.findByDedupKey(sceneScopeId, contentHash, evaluatorVersion);

  @override
  bool markStaleForScene(String sceneScopeId, String currentContentHash) =>
      storage.markStaleForScene(sceneScopeId, currentContentHash);

  @override
  bool recoverInterruptedReports({String reason = '上次评分在应用退出时中断，请重新评分'}) =>
      storage.recoverInterruptedReports(reason: reason);

  @override
  void deleteById(String sceneScopeId, String id) =>
      storage.deleteById(sceneScopeId, id);

  @override
  void clearProject(String projectId) => storage.clearProject(projectId);
}

final class _TestSettings implements StoryGenerationSettingsContract {
  _TestSettings(this.respond);

  final FutureOr<AppLlmChatResult> Function(int) respond;
  int calls = 0;

  @override
  PromptLanguage get promptLanguage => PromptLanguage.zh;

  @override
  Future<AppLlmChatResult> requestAiCompletion({
    required List<AppLlmChatMessage> messages,
    int? maxTokens,
    String? traceName,
    Map<String, Object?> traceMetadata = const {},
    PromptReleaseRef? promptReleaseRef,
    PromptInvocationEvidence? promptInvocationEvidence,
    PromptVersion? promptVersion,
    String? stageId,
    String? callSiteId,
    String? variantId,
    String? generationBundleHash,
    void Function(String)? onPartialText,
  }) async => respond(++calls);
}
