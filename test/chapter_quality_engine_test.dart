import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/llm/app_llm_client_types.dart';
import 'package:novel_writer/app/llm/app_llm_prompt_invocation.dart';
import 'package:novel_writer/app/llm/app_llm_prompt_release.dart';
import 'package:novel_writer/app/llm/app_llm_prompt_version.dart';
import 'package:novel_writer/app/state/app_authoring_storage_io_support.dart';
import 'package:novel_writer/domain/prompt_language.dart';
import 'package:novel_writer/features/story_generation/data/scene_literary_quality_evaluator.dart';
import 'package:novel_writer/features/story_generation/domain/contracts/memory_policy.dart';
import 'package:novel_writer/features/story_generation/domain/contracts/settings_contract.dart';
import 'package:novel_writer/features/story_generation/domain/literary_quality_models.dart';
import 'package:novel_writer/features/story_generation/domain/memory_models.dart';
import 'package:novel_writer/features/workbench/data/chapter_quality_engine.dart';
import 'package:novel_writer/features/workbench/data/chapter_quality_report_storage_io.dart';
import 'package:novel_writer/features/workbench/data/chapter_quality_report_store.dart';
import 'package:novel_writer/features/workbench/domain/chapter_quality_report_models.dart';
import 'package:novel_writer/features/workbench/domain/local_fast_proofreader.dart';
import 'package:novel_writer/features/workbench/domain/review_anchor.dart';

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
          31,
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
                  findings: ['resolved', 'persistent'],
                )
              : _reply(scores: currentScores, findings: ['persistent', 'new']),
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
        expect(history[middle.id]!.status, QualityReportStatus.stale);
        expect(history[middle.id]!.layeredResult, isNull);
        expect(history[newest.id]!.status, QualityReportStatus.ready);
        expect(store.latestReport!.id, newest.id);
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
  });
}

ChapterQualityEngine _engine(
  ChapterQualityReportStore store,
  _TestSettings settings, {
  bool Function()? enabled,
  bool Function()? ready,
}) => ChapterQualityEngine(
  reportStore: store,
  evaluatorFactory: () =>
      SceneLiteraryQualityEvaluator(settingsStore: settings),
  evaluatorModelRelease: () => _model,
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
}) => engine.enqueueEvaluation(
  projectId: _project,
  sceneScopeId: _scope,
  chapterKey: _chapter,
  prose: prose,
  force: force,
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
  List<String> findings = const [],
  bool withUsage = true,
}) {
  final output = cleanLiteraryQualityModelOutput();
  if (scores != null) {
    output['craft'] = {
      'dimensions': Map.fromIterables(CraftScore.weights.keys, scores),
    };
  }
  output['findings'] = [
    for (final id in findings)
      {
        'findingId': id,
        'findingClass': 'styleChoice',
        'severity': 'note',
        'axis': 'prose',
        'code': 'workbench-test-note',
        'claim': 'Check the opening wording.',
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
    providerModel: _model,
  );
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
  }) async => respond(++calls);
}
