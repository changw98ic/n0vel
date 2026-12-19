import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/llm/app_llm_canonical_hash.dart';
import 'package:novel_writer/features/story_generation/domain/literary_quality_models.dart';
import 'package:novel_writer/features/workbench/domain/review_anchor.dart';
import 'package:novel_writer/features/workbench/domain/review_anchor_relocator.dart';

const _relocator = ReviewAnchorRelocator();
const _sceneScopeId = 'project::scene';

ReviewAnchor _select(String text, String quote, {int contextRadius = 32}) {
  final start = text.indexOf(quote);
  return ReviewAnchor.fromSelection(
    id: 'review',
    sceneScopeId: _sceneScopeId,
    documentText: text,
    startOffset: start,
    endOffset: start + quote.length,
    contextRadius: contextRadius,
  );
}

void _expectRelocated(
  ReviewAnchorRelocationResult result,
  String text,
  String excerpt,
  int start,
) {
  expect(result.anchor.matchState, AnchorMatchState.reanchored);
  expect(result.anchor.isResolved, isTrue);
  expect(result.anchor.effectiveStart, start);
  expect(result.anchor.effectiveEnd, start + excerpt.length);
  final span = result.anchor.toTextEvidenceSpan()!;
  expect(text.substring(span.startOffset, span.endOffset), excerpt);
  expect(span.localExcerpt, excerpt);
  expect(
    span.excerptDigest,
    AppLlmCanonicalHash.domainHash('literary-text-evidence-span-v1', {
      'startOffset': start,
      'endOffset': start + excerpt.length,
      'localExcerpt': excerpt,
    }),
  );
}

void _expectUnresolved(
  ReviewAnchorRelocationResult result,
  ReviewAnchor source,
) {
  expect(result.strategy, AnchorRelocationStrategy.needsRelocation);
  expect(result.confidence, 0);
  expect(result.anchor.matchState, AnchorMatchState.needsRelocation);
  expect(result.anchor.isResolved, isFalse);
  expect(result.anchor.effectiveStart, isNull);
  expect(result.anchor.effectiveEnd, isNull);
  expect(result.anchor.lastResolvedStart, isNull);
  expect(result.anchor.lastResolvedEnd, isNull);
  expect(result.anchor.toTextEvidenceSpan(), isNull);
  expect(result.anchor.quotedText, source.quotedText);
  expect(result.anchor.startOffset, source.startOffset);
  expect(result.anchor.endOffset, source.endOffset);
  expect(result.anchor.sourceVersionHash, source.sourceVersionHash);
}

void main() {
  group('ReviewAnchor', () {
    test('uses UTF-16 offsets within the document', () {
      const text = '甲🪶乙';
      final anchor = ReviewAnchor.fromSelection(
        id: 'review',
        sceneScopeId: _sceneScopeId,
        documentText: text,
        startOffset: 0,
        endOffset: 3,
      );
      expect(anchor.quotedText, '甲🪶');
      expect(anchor.prefixContext, isEmpty);
      expect(anchor.suffixContext, '乙');
      expect(anchor.effectiveStart, 0);
      expect(anchor.effectiveEnd, 3);
      expect(
        anchor.sourceVersionHash,
        AppLlmCanonicalHash.domainHash('workbench.manuscript.v1', text),
      );

      final tail = _select(text, '乙', contextRadius: 1);
      expect(tail.startOffset, 3);
      expect(tail.prefixContext, isEmpty);
    });

    test('rejects invalid ranges and split surrogate pairs', () {
      const text = '甲🪶乙';
      ReviewAnchor select(int start, int end) => ReviewAnchor.fromSelection(
        id: 'review',
        sceneScopeId: _sceneScopeId,
        documentText: text,
        startOffset: start,
        endOffset: end,
      );
      expect(() => select(-5, 3), throwsRangeError);
      expect(() => select(3, 1), throwsRangeError);
      expect(() => select(3, 99), throwsRangeError);
      expect(() => select(2, 3), throwsArgumentError);
      expect(select(3, text.length).quotedText, '乙');
    });

    test('preserves imported evidence and round-trips JSON and wire state', () {
      const text = '门开了。有人走进来。灯灭了。';
      const quote = '有人走进来。';
      final span = TextEvidenceSpan(
        startOffset: text.indexOf(quote),
        endOffset: text.indexOf(quote) + quote.length,
        excerptDigest: 'sha256:original-evidence',
        localExcerpt: '有人走进来',
      );
      final anchor = ReviewAnchor.fromTextEvidenceSpan(
        id: 'review',
        sceneScopeId: _sceneScopeId,
        documentText: text,
        span: span,
        sourceVersionHash: 'provided-hash',
      );
      expect(anchor.quotedText, quote);
      expect(anchor.sourceVersionHash, 'provided-hash');
      expect(anchor.toTextEvidenceSpan()!.toJson(), span.toJson());
      expect(
        ReviewAnchor.fromJson(anchor.toJson()).toTextEvidenceSpan()!.toJson(),
        span.toJson(),
      );

      const updated = '先听到一声闷响。$text';
      final result = _relocator.relocate(anchor, currentText: updated);
      _expectRelocated(result, updated, quote, updated.indexOf(quote));
      final moved = result.anchor;
      final encoded = jsonDecode(jsonEncode(moved)) as Map<String, Object?>;
      expect(encoded['matchState'], 'reanchored');
      final decoded = ReviewAnchor.fromJson(encoded);
      expect(decoded, moved);
      expect(decoded.hashCode, moved.hashCode);
      expect(
        decoded.toTextEvidenceSpan()!.toJson(),
        moved.toTextEvidenceSpan()!.toJson(),
      );

      final selection = _select(text, quote);
      expect(
        ReviewAnchor.fromTextEvidenceSpan(
          id: selection.id,
          sceneScopeId: selection.sceneScopeId,
          documentText: text,
          span: selection.toTextEvidenceSpan()!,
        ),
        selection,
      );

      final cleared = decoded.copyWith(
        matchState: AnchorMatchState.needsRelocation,
        lastResolvedStart: null,
        lastResolvedEnd: null,
      );
      expect(cleared.toJson()['matchState'], 'needsRelocation');
      expect(ReviewAnchor.fromJson(cleared.toJson()), cleared);
      expect(cleared.toTextEvidenceSpan(), isNull);
    });
  });

  group('ReviewAnchorRelocator', () {
    test('takes the exact hash path even when the quote is repeated', () {
      const text = '她说：“坐下。”他也说：“坐下。”';
      final anchor = _select(text, '坐下。', contextRadius: 0).copyWith(
        matchState: AnchorMatchState.reanchored,
        lastResolvedStart: 99,
        lastResolvedEnd: 102,
      );
      final result = _relocator.relocate(anchor, currentText: text);
      expect(result.strategy, AnchorRelocationStrategy.exactHash);
      expect(result.confidence, 1);
      expect(result.anchor.matchState, AnchorMatchState.exact);
      expect(result.anchor.toJson()['matchState'], 'exact');
      expect(result.anchor.effectiveStart, anchor.startOffset);
      expect(result.anchor.effectiveEnd, anchor.endOffset);
      expect(result.anchor.lastResolvedStart, isNull);
      expect(result.anchor.lastResolvedEnd, isNull);
    });

    test('checks the original span even when a matching hash is supplied', () {
      const quote = 'Hold the door.';
      const updated = 'A voice said, “$quote”';
      final anchor = _select(quote, quote);
      final result = _relocator.relocate(
        anchor,
        currentText: updated,
        currentHash: anchor.sourceVersionHash,
      );
      expect(result.strategy, AnchorRelocationStrategy.exactContext);
      _expectRelocated(result, updated, quote, updated.indexOf(quote));

      final invalid = anchor.copyWith(startOffset: -1, endOffset: 1000);
      final recovered = _relocator.relocate(invalid, currentText: quote);
      _expectRelocated(recovered, quote, quote, 0);
    });

    test('moves anchors after an insertion or deletion before the span', () {
      const quote = '她把灯吹灭了。';
      const body = '门外的脚步声越来越近，$quote屋子一下子安静下来。';
      const text = '天已经黑透了。$body';
      final anchor = _select(text, quote, contextRadius: 8);
      for (final updated in ['远处忽然响起了钟声。$text', body]) {
        final result = _relocator.relocate(anchor, currentText: updated);
        expect(result.strategy, AnchorRelocationStrategy.exactContext);
        _expectRelocated(result, updated, quote, updated.indexOf(quote));
        expect(result.anchor.startOffset, anchor.startOffset);
        expect(result.anchor.endOffset, anchor.endOffset);
      }
    });

    test('finds a short quote after an insertion inside the selection', () {
      const quote = 'Wait here.';
      const edited = 'Wait there.';
      const text = 'She whispered, “$quote” He went still.';
      const updated = 'She whispered, “$edited” He went still.';
      final result = _relocator.relocate(
        _select(text, quote),
        currentText: updated,
      );
      expect(result.strategy, AnchorRelocationStrategy.fuzzy);
      _expectRelocated(result, updated, edited, updated.indexOf(edited));
      expect(result.anchor.quotedText, quote);
      final decoded = ReviewAnchor.fromJson(result.anchor.toJson());
      expect(decoded, result.anchor);
      expect(decoded.toTextEvidenceSpan()!.localExcerpt, edited);
    });

    test(
      'finds a quote edited at the budget despite earlier repeated seeds',
      () {
        const quote = '甲乙丙丁戊己庚辛壬癸';
        const edited = '甲乙木丁土己庚辛壬癸';
        const prefix = '庚辛壬癸藏在书信里。灯光微微亮起，';
        const suffix = '直到远处钟鸣响起。';
        const updated = '$prefix$edited$suffix';
        final result = _relocator.relocate(
          _select('$prefix$quote$suffix', quote),
          currentText: updated,
        );
        expect(result.strategy, AnchorRelocationStrategy.fuzzy);
        _expectRelocated(result, updated, edited, prefix.length);
      },
    );

    test('finds a long Chinese quote edited and moved far from its origin', () {
      const quote =
          '等到江面最后一道渔火熄灭，她才敢离开码头，沿着石阶走回镇上。'
          '深夜的巷口立着一把旧油纸伞，雨水顺着伞骨一点一点落进瓦缝。'
          '她想起祖母离开前叮嘱过的话，把钥匙在手心攥得更紧了。';
      final edited = quote.replaceFirst('渔火', '灯火').replaceFirst('瓦缝', '石缝');
      const prefix = '很久以后，她仍记得那场雨。';
      const suffix = '这个夜晚她将永远无法忘记。';
      final updated = '${'空' * 2300}$prefix$edited$suffix';
      expect(quote.length, greaterThan(60));
      final result = _relocator.relocate(
        _select('$prefix$quote$suffix', quote),
        currentText: updated,
      );
      expect(result.strategy, AnchorRelocationStrategy.fuzzy);
      _expectRelocated(result, updated, edited, updated.indexOf(edited));
    });

    test('enforces the 0.78 quote similarity boundary', () {
      final quote = '甲' * 50;
      const prefix = '暴雨过后，空气里都是潮气。';
      const suffix = '灯灭了，楼梯间重新暗下去。';
      final anchor = _select('$prefix$quote$suffix', quote);
      final atThreshold = '${'甲' * 19}${'乙' * 11}${'甲' * 20}';
      final aboveLimit = '${'甲' * 19}${'乙' * 12}${'甲' * 19}';
      _expectRelocated(
        _relocator.relocate(anchor, currentText: '$prefix$atThreshold$suffix'),
        '$prefix$atThreshold$suffix',
        atThreshold,
        prefix.length,
      );
      _expectUnresolved(
        _relocator.relocate(anchor, currentText: '$prefix$aboveLimit$suffix'),
        anchor,
      );
    });

    test(
      'uses the prefix and suffix to pick the correct duplicate dialogue',
      () {
        const quote = '我们走吧。';
        const line = '她指着大门轻声说道：“$quote”说完，她把钥匙藏进大衣。';
        const another = '男人从车窗里大喊：“$quote”司机立即发动了卡车。';
        final anchor = _select(line, quote);
        final updated = '$another\n${line.replaceFirst('轻声', '低声')}';
        final result = _relocator.relocate(anchor, currentText: updated);
        expect(result.strategy, AnchorRelocationStrategy.scoredContext);
        _expectRelocated(result, updated, quote, updated.lastIndexOf(quote));
      },
    );

    test('leaves exact duplicates with identical context unresolved', () {
      const quote = '我们走吧。';
      const line = '她指着大门说道：“$quote”说完，她把钥匙藏进大衣。';
      final anchor = _select(line, quote);
      _expectUnresolved(
        _relocator.relocate(anchor, currentText: '$line\n$line'),
        anchor,
      );
    });

    test(
      'leaves similarly edited duplicates unresolved even if one is far away',
      () {
        const quote = '我们今天就到这里等他吧。';
        const updated = '她招手说道：“我们今天就在那里等他吧。”说完转身离开。';
        final anchor = _select('她招手说道：“$quote”说完转身离开。', quote);
        for (final copy in [updated, updated.replaceFirst('那里', '这里')]) {
          _expectUnresolved(
            _relocator.relocate(
              anchor,
              currentText: '$updated${'空' * 2300}$copy',
            ),
            anchor,
          );
        }
      },
    );

    test('uses context to distinguish two equally similar edited quotes', () {
      const quote = '我们今天就到这里等他吧。';
      const edited = '我们今天就在那里等他吧。';
      const prefix = '她听见铁门咔嗒一声，低声说道：“';
      const suffix = '”说完她钻进旁边的屋子。';
      final anchor = _select('$prefix$quote$suffix', quote);
      const updated = '这是许久前的消息：$edited\n$prefix$edited$suffix';
      final result = _relocator.relocate(anchor, currentText: updated);
      expect(result.strategy, AnchorRelocationStrategy.fuzzy);
      _expectRelocated(result, updated, edited, updated.lastIndexOf(edited));
    });

    test(
      'prefers the edited original over an intact quote with one matching side',
      () {
        const quote = '我们今天就到这里等他吧。';
        const edited = '我们今天就在这里等他吧。';
        const prefix = '她听见铁门咔嗒一声，低声说道：“';
        const suffix = '”说完她钻进旁边的屋子。';
        const copy = '$prefix$quote”车厢依然震动，没人回话。';
        final anchor = _select('$prefix$quote$suffix', quote);
        const updated = '$copy\n$prefix$edited$suffix';
        final result = _relocator.relocate(anchor, currentText: updated);
        expect(result.strategy, AnchorRelocationStrategy.fuzzy);
        _expectRelocated(result, updated, edited, updated.indexOf(edited));

        final copyResult = _relocator.relocate(anchor, currentText: copy);
        expect(copyResult.strategy, AnchorRelocationStrategy.scoredContext);
        _expectRelocated(copyResult, copy, quote, copy.indexOf(quote));
      },
    );

    test('keeps a unique quote anchored after adjacent paragraphs change', () {
      const prefix = '门外的脚步声越来越近，';
      const quote = '她把灯吹灭了。';
      const suffix = '屋子一下子安静下来。';
      final anchor = _select('$prefix$quote$suffix', quote);
      const updated =
          '新写的上一段完全改换了人物和动作，气氛也更紧绷。$quote'
          '下一段则换成了窗外的雨声和远处的车鸣。';
      final result = _relocator.relocate(anchor, currentText: updated);
      expect(result.strategy, AnchorRelocationStrategy.scoredContext);
      _expectRelocated(result, updated, quote, updated.indexOf(quote));
    });

    test('resolves a unique quote when the prefix is deleted', () {
      final prefix = '甲' * 32;
      const quote = '她把灯吹灭了。';
      const suffix = '屋子一下子安静下来。';
      final anchor = _select('$prefix$quote$suffix', quote);
      const updated = '$quote$suffix';
      final result = _relocator.relocate(anchor, currentText: updated);
      expect(result.strategy, AnchorRelocationStrategy.scoredContext);
      _expectRelocated(result, updated, quote, updated.indexOf(quote));
    });

    test('resolves a unique quote when the suffix is deleted', () {
      const prefix = '门外的脚步声越来越近，';
      const quote = '她把灯吹灭了。';
      final suffix = '乙' * 32;
      final anchor = _select('$prefix$quote$suffix', quote);
      const updated = '$prefix$quote';
      final result = _relocator.relocate(anchor, currentText: updated);
      expect(result.strategy, AnchorRelocationStrategy.scoredContext);
      _expectRelocated(result, updated, quote, updated.indexOf(quote));
    });

    test('clears previous resolved offsets when the quote is deleted', () {
      const quote = '她从窗口翻了出去。';
      const text = '脚步声越来越近。$quote背后传来一声巨响。';
      final anchor = _select(text, quote).copyWith(
        matchState: AnchorMatchState.reanchored,
        lastResolvedStart: 42,
        lastResolvedEnd: 42 + quote.length,
      );
      final updated = text.replaceFirst(quote, '');
      _expectUnresolved(
        _relocator.relocate(anchor, currentText: updated),
        anchor,
      );
    });

    test('relocates start and end anchors with one empty context', () {
      const text = '铃响了。她跑过走廊。门没锁。';
      const updated = '远处传来声音。$text她扶着门把。';
      for (final quote in ['铃响了。', '门没锁。']) {
        final anchor = _select(text, quote);
        final result = _relocator.relocate(anchor, currentText: updated);
        _expectRelocated(result, updated, quote, updated.indexOf(quote));
      }
    });

    test('handles an empty document and moves a caret with unique context', () {
      final empty = _select('', '');
      final exact = _relocator.relocate(empty, currentText: '').anchor;
      expect(exact.matchState, AnchorMatchState.exact);
      expect(exact.isResolved, isTrue);
      expect(exact.effectiveStart, 0);
      expect(exact.effectiveEnd, 0);
      expect(exact.toTextEvidenceSpan(), isNull);
      _expectUnresolved(_relocator.relocate(empty, currentText: '开头。'), empty);

      const text = '门开了。有人进来。';
      final caret = ReviewAnchor.fromSelection(
        id: 'caret',
        sceneScopeId: _sceneScopeId,
        documentText: text,
        startOffset: 4,
        endOffset: 4,
      );
      final moved = _relocator.relocate(caret, currentText: '天亮了。$text').anchor;
      expect(moved.matchState, AnchorMatchState.reanchored);
      expect(moved.effectiveStart, 8);
      expect(moved.effectiveEnd, 8);
      expect(moved.toTextEvidenceSpan(), isNull);
    });

    test('keeps historical annotations unresolved when final text appears', () {
      const oldQuote = '“你今天还能回来吗？”';
      const finalQuote = '“你今晚能赶上末班车吗？”';
      const original = '甲问：$oldQuote\n乙答：“我尽量赶回来。”';
      final anchor = ReviewAnchor(
        id: 'review',
        sceneScopeId: _sceneScopeId,
        quotedText: oldQuote,
        prefixContext: '',
        suffixContext: '',
        startOffset: original.indexOf(oldQuote),
        endOffset: original.indexOf(oldQuote) + oldQuote.length,
        sourceVersionHash: ReviewAnchor.hashDocument(original),
        matchState: AnchorMatchState.needsRelocation,
        finalQuotedText: finalQuote,
        historicalOnly: true,
      );
      const later = '甲问：$finalQuote\n旁白：她没再说话。';
      final result = _relocator.relocate(anchor, currentText: later);
      _expectUnresolved(result, anchor);
      expect(result.anchor.historicalOnly, isTrue);
      expect(result.anchor.finalQuotedText, finalQuote);
    });

    test(
      'keeps restored original anchored after nearby edits with final text',
      () {
        const leftOld = '前一句旧话又长又拖沓。';
        const oldQuote = '中句旧话又长又拖沓。';
        const rightOld = '后一句旧话又长又拖沓。';
        const leftFinal = '他把门轻轻带上。';
        const finalQuote = '她低头收好钥匙。';
        const rightFinal = '窗外忽然下起雨。';
        const original =
            '甲说：“$leftOld”乙说：“$oldQuote”丙说：“$rightOld”'
            '远处有人说：“$finalQuote”';
        const revised =
            '甲说：“$leftFinal”乙说：“$finalQuote”丙说：“$rightFinal”'
            '远处有人说：“$finalQuote”';
        final base = _select(original, oldQuote);
        final finalStart = revised.indexOf(finalQuote);
        final accepted = base.withResolvedRange(
          documentText: revised,
          startOffset: finalStart,
          endOffset: finalStart + finalQuote.length,
          resolvedText: finalQuote,
        );
        final restoredAndEdited =
            '${original.replaceFirst('丙说：“$rightOld', '丙忽然说：“$rightOld')}'
            '\n尾声。';
        final result = _relocator.relocate(
          accepted,
          currentText: restoredAndEdited,
        );
        _expectRelocated(
          result,
          restoredAndEdited,
          oldQuote,
          restoredAndEdited.indexOf(oldQuote),
        );
        expect(result.anchor.finalQuotedText, finalQuote);
        expect(result.anchor.resolvedQuotedText, isNull);
      },
    );

    test('tracks small edits to accepted final text', () {
      const oldQuote = '他把门轻轻带上。';
      const finalQuote = '她低头收好钥匙。';
      const original = '夜色很深。$oldQuote远处有人咳嗽。';
      const revised = '夜色很深。$finalQuote远处有人咳嗽。';
      final finalStart = revised.indexOf(finalQuote);
      final accepted = _select(original, oldQuote).withResolvedRange(
        documentText: revised,
        startOffset: finalStart,
        endOffset: finalStart + finalQuote.length,
        resolvedText: finalQuote,
      );
      const editedQuote = '她低头收起钥匙。';
      const edited = '夜色很深。$editedQuote远处有人咳嗽。';
      final result = _relocator.relocate(accepted, currentText: edited);
      _expectRelocated(
        result,
        edited,
        editedQuote,
        edited.indexOf(editedQuote),
      );
      expect(result.anchor.finalQuotedText, finalQuote);
      expect(result.anchor.resolvedQuotedText, editedQuote);
    });

    test('tracks small edits to restored original sentence', () {
      const oldQuote = '他把门轻轻带上。';
      const finalQuote = '她低头收好钥匙。';
      const original = '夜色很深。$oldQuote远处有人咳嗽。';
      const revised = '夜色很深。$finalQuote远处有人咳嗽。';
      final finalStart = revised.indexOf(finalQuote);
      final accepted = _select(original, oldQuote).withResolvedRange(
        documentText: revised,
        startOffset: finalStart,
        endOffset: finalStart + finalQuote.length,
        resolvedText: finalQuote,
      );
      const editedOldQuote = '他把门轻轻关上。';
      final restoredEdited = original.replaceFirst(oldQuote, editedOldQuote);
      final result = _relocator.relocate(accepted, currentText: restoredEdited);
      _expectRelocated(
        result,
        restoredEdited,
        editedOldQuote,
        restoredEdited.indexOf(editedOldQuote),
      );
      expect(result.anchor.finalQuotedText, finalQuote);
      expect(result.anchor.resolvedQuotedText, editedOldQuote);
    });

    test('relocates a batch in input order with a shared hash', () {
      const text = '甲说完后，乙还在原地。';
      const updated = '雨停了。$text';
      final anchors = [_select(text, '乙还在原地。'), _select(text, '甲说完后')];
      final results = _relocator.relocateAll(
        anchors,
        currentText: updated,
        currentHash: ReviewAnchor.hashDocument(updated),
      );
      expect(
        results.map((result) => result.anchor.quotedText),
        anchors.map((anchor) => anchor.quotedText),
      );
      expect(results.map((result) => result.anchor.effectiveStart), [
        updated.indexOf('乙'),
        updated.indexOf('甲'),
      ]);
    });
  });
}
