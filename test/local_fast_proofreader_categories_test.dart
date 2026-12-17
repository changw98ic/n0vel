import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/features/workbench/domain/local_fast_proofreader.dart';

void main() {
  const proofreader = LocalFastProofreader();
  const scope = 'book::scene';

  test(
    'categories separate repetition, typo, collocation, voice and action logic',
    () {
      const text =
          '他自已走了。大约十点左右到了。\n'
          '赶明儿的事，赶明儿再说。\n'
          '“你听我说，先把门关上。”\n'
          '“你听我说，窗户也关上。”\n'
          '同一分钟，他出现在相距3公里的两地。';
      final report = proofreader.check(sceneScopeId: scope, documentText: text);

      expect(
        report.findings.map((finding) => finding.category).toSet(),
        containsAll([
          LocalProofreadCategory.repetition,
          LocalProofreadCategory.typo,
          LocalProofreadCategory.collocation,
          LocalProofreadCategory.characterVoice,
          LocalProofreadCategory.actionLogic,
        ]),
      );
      final typo = report.findings.singleWhere(
        (finding) => finding.category == LocalProofreadCategory.typo,
      );
      expect(typo.title, '疑似错别字');
      expect(typo.message, contains('自己'));
      expect(typo.anchor!.quotedText, '自已');
      expect(typo.anchor!.startOffset, text.indexOf('自已'));

      final collocation = report.findings.singleWhere(
        (finding) => finding.category == LocalProofreadCategory.collocation,
      );
      expect(collocation.title, '约数重复');
      expect(collocation.anchor!.quotedText, '大约十点左右');

      final voice = report.findings.singleWhere(
        (finding) => finding.category == LocalProofreadCategory.characterVoice,
      );
      expect(voice.title, '对白开头重复');
      expect(voice.anchor!.quotedText, '“你听我说，窗户也关上。”');

      final action = report.findings.singleWhere(
        (finding) => finding.category == LocalProofreadCategory.actionLogic,
      );
      expect(action.title, '物理连续性');

      expect(
        report.findings.any(
          (finding) => finding.category == LocalProofreadCategory.repetition,
        ),
        isTrue,
      );
    },
  );

  test('checking one category returns only that category', () {
    const text =
        '他自已走了。大约十点左右到了。\n'
        '“你听我说，先把门关上。”\n'
        '“你听我说，窗户也关上。”\n'
        '同一分钟，他出现在相距3公里的两地。';

    final typoOnly = proofreader.check(
      sceneScopeId: scope,
      documentText: text,
      categories: {LocalProofreadCategory.typo},
    );
    expect(typoOnly.findings, hasLength(1));
    expect(typoOnly.findings.single.category, LocalProofreadCategory.typo);

    final collocationOnly = proofreader.check(
      sceneScopeId: scope,
      documentText: text,
      categories: {LocalProofreadCategory.collocation},
    );
    expect(collocationOnly.findings, hasLength(1));
    expect(
      collocationOnly.findings.single.category,
      LocalProofreadCategory.collocation,
    );
    expect(collocationOnly.findings.single.title, '约数重复');

    final voiceOnly = proofreader.check(
      sceneScopeId: scope,
      documentText: text,
      categories: {LocalProofreadCategory.characterVoice},
    );
    expect(voiceOnly.findings, isNotEmpty);
    expect(
      voiceOnly.findings.every(
        (finding) => finding.category == LocalProofreadCategory.characterVoice,
      ),
      isTrue,
    );
    expect(
      voiceOnly.findings.map((finding) => finding.title),
      contains('对白开头重复'),
    );

    final actionOnly = proofreader.check(
      sceneScopeId: scope,
      documentText: text,
      categories: {LocalProofreadCategory.actionLogic},
    );
    expect(actionOnly.findings, hasLength(1));
    expect(actionOnly.findings.single.title, '物理连续性');

    final none = proofreader.check(
      sceneScopeId: scope,
      documentText: text,
      categories: const {},
    );
    expect(none.findings, isEmpty);
  });

  test('dai usage is offered as a review hint with a precise anchor', () {
    const text = '他带着眼镜走进来。';
    final report = proofreader.check(
      sceneScopeId: scope,
      documentText: text,
      categories: {LocalProofreadCategory.typo},
    );
    final finding = report.findings.single;
    expect(finding.title, '疑似错别字');
    expect(finding.message, contains('戴着眼镜'));
    expect(finding.anchor!.quotedText, '带着');
    expect(finding.anchor!.startOffset, text.indexOf('带着'));
  });
}
