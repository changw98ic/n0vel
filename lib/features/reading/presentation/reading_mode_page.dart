import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/di/app_providers.dart';
import '../../../app/navigation/reading_route_data.dart';
import '../../../app/widgets/desktop_theme.dart';
import '../../../domain/scene_location_parts.dart';

import 'reading_mode_components.dart';
import 'reading_target_locator.dart';

class ReadingModePage extends ConsumerStatefulWidget {
  const ReadingModePage({super.key, this.session});

  static const double maxContentWidth = 720;
  static const pageBodyKey = ValueKey<String>('reading-mode-page-body');
  static const contentColumnKey = ValueKey<String>(
    'reading-mode-content-column',
  );
  static const contentTextKey = ValueKey<String>('reading-mode-content-text');
  static const footerBarKey = ValueKey<String>('reading-mode-footer-bar');
  static const closeButtonKey = ValueKey<String>('reading-mode-close-button');
  static const pageIndicatorKey = ValueKey<String>(
    'reading-mode-page-indicator',
  );
  static const boundaryHintKey = ValueKey<String>('reading-mode-boundary-hint');
  static const previousHotzoneKey = ValueKey<String>(
    'reading-mode-previous-hotzone',
  );
  static const nextHotzoneKey = ValueKey<String>('reading-mode-next-hotzone');

  final ReadingSessionData? session;

  @override
  ConsumerState<ReadingModePage> createState() => _ReadingModePageState();
}

class _ReadingModePageState extends ConsumerState<ReadingModePage> {
  static const int _pageCharThreshold = 220;
  static const double _highlightAlpha = 0.24;

  final FocusNode _pageFocusNode = FocusNode();
  final ScrollController _pageScrollController = ScrollController();
  ReadingSessionData? _activeSession;
  List<ReadingDocumentPages> _documents = const [];
  int _sceneIndex = 0;
  int _pageIndex = 0;
  String? _edgeFeedback;
  int? _targetSceneIndex;
  int? _targetHighlightStart;
  int? _targetHighlightEnd;
  bool _shouldScrollToHighlight = false;

  @override
  void dispose() {
    _pageFocusNode.dispose();
    _pageScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final session = widget.session ?? _fallbackSession(context);
    _synchronizeSession(session);

    final currentDocument = _documents[_sceneIndex];
    final currentPage = currentDocument.pages[_pageIndex];
    final footerHint = _edgeFeedback ?? _defaultFooterHint();
    final previousLabel = _previousHotzoneLabel();
    final nextLabel = _nextHotzoneLabel();
    final paperStyle = theme.textTheme.bodyLarge?.copyWith(
      color: palette.foregroundPrimary,
      height: 1.72,
    );
    final highlightRange = _highlightRangeForCurrentPage(currentPage);
    final highlightColor = palette.primary.withValues(alpha: _highlightAlpha);

    return Scaffold(
      backgroundColor: palette.canvas,
      body: SafeArea(
        child: Focus(
          autofocus: true,
          focusNode: _pageFocusNode,
          onKeyEvent: (node, event) {
            if (event is! KeyDownEvent) {
              return KeyEventResult.ignored;
            }
            if (event.logicalKey == LogicalKeyboardKey.escape) {
              Navigator.of(context).pop();
              return KeyEventResult.handled;
            }
            if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
              _goPreviousPage();
              return KeyEventResult.handled;
            }
            if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
              _goNextPage();
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 6),
            child: Column(
              children: [
                SizedBox(
                  height: 40,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 104),
                        child: Semantics(
                          header: true,
                          child: Text(
                            '${session.projectTitle} · ${chapterLocationLabel(currentDocument.locationLabel)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: palette.foregroundPrimary,
                            ),
                          ),
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: OutlinedButton(
                          key: ReadingModePage.closeButtonKey,
                          onPressed: () => Navigator.of(context).pop(),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: palette.primary,
                            side: BorderSide(color: palette.border),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          child: const Text('返回写作'),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ReadingHotzone(
                        zoneKey: ReadingModePage.previousHotzoneKey,
                        label: previousLabel,
                        enabled: _canGoPrevious(),
                        onTap: _goPreviousPage,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Semantics(
                          label: '阅读内容',
                          child: Container(
                            key: ReadingModePage.pageBodyKey,
                            width: double.infinity,
                            decoration: BoxDecoration(
                              color: palette.surface,
                              border: Border.all(color: palette.border),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Align(
                              alignment: Alignment.topCenter,
                              child: ConstrainedBox(
                                key: ReadingModePage.contentColumnKey,
                                constraints: const BoxConstraints(
                                  maxWidth: ReadingModePage.maxContentWidth,
                                ),
                                child: SizedBox(
                                  width: double.infinity,
                                  child: SingleChildScrollView(
                                    controller: _pageScrollController,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 36,
                                      vertical: 28,
                                    ),
                                    child: LayoutBuilder(
                                      builder: (context, constraints) {
                                        _scheduleHighlightScroll(
                                          context: context,
                                          text: currentPage,
                                          style: paperStyle,
                                          maxWidth: constraints.maxWidth,
                                          highlightRange: highlightRange,
                                          highlightColor: highlightColor,
                                        );
                                        return _buildPageText(
                                          text: currentPage,
                                          style: paperStyle,
                                          highlightRange: highlightRange,
                                          highlightColor: highlightColor,
                                        );
                                      },
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      ReadingHotzone(
                        zoneKey: ReadingModePage.nextHotzoneKey,
                        label: nextLabel,
                        enabled: _canGoNext(),
                        onTap: _goNextPage,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                Container(
                  key: ReadingModePage.footerBarKey,
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: palette.subtle,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Semantics(
                        liveRegion: true,
                        label: _pageIndicatorText(),
                        child: Text(
                          _pageIndicatorText(),
                          key: ReadingModePage.pageIndicatorKey,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: palette.secondaryText,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        key: ReadingModePage.boundaryHintKey,
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 180),
                          child: Text(
                            footerHint,
                            key: ValueKey<String>(
                              '${ReadingModePage.boundaryHintKey.value}-$footerHint',
                            ),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: palette.tertiaryText,
                              fontWeight: FontWeight.w500,
                            ),
                            textAlign: TextAlign.right,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPageText({
    required String text,
    required TextStyle? style,
    required ({int start, int end})? highlightRange,
    required Color highlightColor,
  }) {
    if (highlightRange == null) {
      return Text(text, key: ReadingModePage.contentTextKey, style: style);
    }
    final spans = <InlineSpan>[];
    if (highlightRange.start > 0) {
      spans.add(TextSpan(text: text.substring(0, highlightRange.start)));
    }
    spans.add(
      TextSpan(
        text: text.substring(highlightRange.start, highlightRange.end),
        style: TextStyle(
          backgroundColor: highlightColor,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
    if (highlightRange.end < text.length) {
      spans.add(TextSpan(text: text.substring(highlightRange.end)));
    }
    return Text.rich(
      TextSpan(children: spans),
      key: ReadingModePage.contentTextKey,
      style: style,
    );
  }

  void _scheduleHighlightScroll({
    required BuildContext context,
    required String text,
    required TextStyle? style,
    required double maxWidth,
    required ({int start, int end})? highlightRange,
    required Color highlightColor,
  }) {
    if (!_shouldScrollToHighlight || highlightRange == null) return;
    _shouldScrollToHighlight = false;
    final direction = Directionality.of(context);
    final textScaler = MediaQuery.textScalerOf(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_pageScrollController.hasClients) return;
      final spans = <InlineSpan>[];
      if (highlightRange.start > 0) {
        spans.add(TextSpan(text: text.substring(0, highlightRange.start)));
      }
      spans.add(
        TextSpan(
          text: text.substring(highlightRange.start, highlightRange.end),
          style: TextStyle(
            backgroundColor: highlightColor,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
      if (highlightRange.end < text.length) {
        spans.add(TextSpan(text: text.substring(highlightRange.end)));
      }
      final painter = TextPainter(
        text: TextSpan(style: style, children: spans),
        textDirection: direction,
        textScaler: textScaler,
        maxLines: null,
      )..layout(maxWidth: maxWidth);
      final caretOffset = painter.getOffsetForCaret(
        TextPosition(offset: highlightRange.start),
        Rect.zero,
      );
      painter.dispose();
      final position = _pageScrollController.position;
      final target = (caretOffset.dy - 16)
          .clamp(0.0, position.maxScrollExtent)
          .toDouble();
      if (target > 0 && (target - position.pixels).abs() > 0.5) {
        _pageScrollController.jumpTo(target);
      }
    });
  }

  void _synchronizeSession(ReadingSessionData session) {
    if (_activeSession?.signature == session.signature) {
      return;
    }
    _activeSession = session;
    final documents = <ReadingDocumentPages>[];
    for (final document in session.documents) {
      final paginated = _paginate(document.text);
      documents.add(
        ReadingDocumentPages(
          sceneId: document.sceneId,
          locationLabel: document.locationLabel,
          pages: paginated.pages,
          pageStartOffsets: paginated.starts,
        ),
      );
    }
    _documents = documents;
    if (_documents.isEmpty) {
      _documents = const [
        ReadingDocumentPages(
          sceneId: '',
          locationLabel: '暂无章节',
          pages: ['当前作品暂无章节。'],
          pageStartOffsets: [0],
        ),
      ];
    }
    final initialIndex = _documents.indexWhere(
      (document) => document.sceneId == session.initialSceneId,
    );
    _sceneIndex = initialIndex == -1 ? 0 : initialIndex;
    _pageIndex = 0;
    _edgeFeedback = null;
    _targetSceneIndex = null;
    _targetHighlightStart = null;
    _targetHighlightEnd = null;
    _shouldScrollToHighlight = false;

    if (initialIndex != -1 && session.documents.isNotEmpty) {
      final documentText = session.documents[initialIndex].text;
      final match = locateReadingTarget(
        text: documentText,
        query: session.targetQuery,
        matchText: session.targetMatchText,
        preferredOffset: session.targetOffset,
      );
      if (match != null) {
        final leadingTrim =
            documentText.length - documentText.trimLeft().length;
        final normalized = documentText.trim();
        final start = match.offset - leadingTrim;
        final rawEnd = start + match.text.length;
        final end = rawEnd > normalized.length ? normalized.length : rawEnd;
        if (start >= 0 && start < normalized.length && end > start) {
          _targetSceneIndex = initialIndex;
          _targetHighlightStart = start;
          _targetHighlightEnd = end;
          _pageIndex = _findPageForRange(initialIndex, start, end);
          _shouldScrollToHighlight = true;
        }
      }
    }
  }

  int _findPageForRange(int sceneIndex, int start, int end) {
    final document = _documents[sceneIndex];
    if (document.pageStartOffsets.length != document.pages.length) return 0;
    var bestPage = 0;
    var bestOverlap = 0;
    var containingPage = 0;
    for (var index = 0; index < document.pages.length; index += 1) {
      final pageStart = document.pageStartOffsets[index];
      final pageEnd = pageStart + document.pages[index].length;
      if (start >= pageStart && start < pageEnd) {
        containingPage = index;
      }
      final overlapStart = start > pageStart ? start : pageStart;
      final overlapEnd = end < pageEnd ? end : pageEnd;
      final overlap = overlapEnd - overlapStart;
      if (overlap > bestOverlap) {
        bestOverlap = overlap;
        bestPage = index;
      }
    }
    return bestOverlap > 0 ? bestPage : containingPage;
  }

  ({int start, int end})? _highlightRangeForCurrentPage(String currentPage) {
    final targetSceneIndex = _targetSceneIndex;
    final highlightStart = _targetHighlightStart;
    final highlightEnd = _targetHighlightEnd;
    if (targetSceneIndex != _sceneIndex ||
        highlightStart == null ||
        highlightEnd == null) {
      return null;
    }
    final document = _documents[_sceneIndex];
    if (document.pageStartOffsets.length != document.pages.length) return null;
    final pageStart = document.pageStartOffsets[_pageIndex];
    final pageEnd = pageStart + currentPage.length;
    final start = highlightStart > pageStart ? highlightStart : pageStart;
    final end = highlightEnd < pageEnd ? highlightEnd : pageEnd;
    if (end <= start) return null;
    final localStart = start - pageStart;
    final localEnd = end - pageStart;
    if (localStart < 0 || localEnd > currentPage.length) return null;
    return (start: localStart, end: localEnd);
  }

  ReadingSessionData _fallbackSession(BuildContext context) {
    final draft = ref.read(appDraftStoreProvider).snapshot;
    final workspace = ref.read(appWorkspaceStoreProvider);
    return ReadingSessionData(
      projectTitle: workspace.currentProject.title,
      initialSceneId: workspace.currentProject.sceneId,
      documents: [
        ReadingSceneDocument(
          sceneId: workspace.currentProject.sceneId,
          locationLabel: workspace.currentProject.displayRecentLocation,
          text: draft.text,
        ),
      ],
    );
  }

  ({List<String> pages, List<int> starts}) _paginate(String text) {
    final normalized = text.trim();
    if (normalized.isEmpty) {
      return (pages: const ['当前章节正文为空。'], starts: const [0]);
    }
    if (normalized.length <= _pageCharThreshold) {
      return (pages: [normalized], starts: const [0]);
    }

    final pages = <String>[];
    final starts = <int>[];
    var index = 0;
    while (index < normalized.length) {
      final end = index + _pageCharThreshold;
      var pageEnd = end;
      if (end >= normalized.length) {
        pageEnd = normalized.length;
      } else {
        var splitIndex = normalized.lastIndexOf(RegExp(r'[\s，。！？,.!?]'), end);
        if (splitIndex <= index + (_pageCharThreshold ~/ 2)) {
          splitIndex = end;
        } else {
          splitIndex += 1;
        }
        pageEnd = splitIndex;
      }
      final rawChunk = normalized.substring(index, pageEnd);
      final trimmed = rawChunk.trim();
      if (trimmed.isNotEmpty) {
        final leadingWhitespace = rawChunk.length - rawChunk.trimLeft().length;
        pages.add(trimmed);
        starts.add(index + leadingWhitespace);
      }
      if (pageEnd >= normalized.length) break;
      index = pageEnd;
      while (index < normalized.length &&
          normalized.substring(index, index + 1).trim().isEmpty) {
        index += 1;
      }
    }
    if (pages.isEmpty) {
      return (pages: const ['当前章节正文为空。'], starts: const [0]);
    }
    return (pages: pages, starts: starts);
  }

  void _goPreviousPage() {
    var pageChanged = false;
    setState(() {
      if (_pageIndex > 0) {
        _pageIndex -= 1;
        pageChanged = true;
        _edgeFeedback = _defaultFooterHint();
        return;
      }
      if (_sceneIndex > 0) {
        _sceneIndex -= 1;
        _pageIndex = _documents[_sceneIndex].pages.length - 1;
        pageChanged = true;
        _edgeFeedback = _defaultFooterHint();
        return;
      }
      _edgeFeedback = '已到第一章起点 · 再向前翻页无效';
    });
    if (pageChanged) _resetPageScroll();
  }

  void _goNextPage() {
    var pageChanged = false;
    setState(() {
      final currentDocument = _documents[_sceneIndex];
      if (_pageIndex < currentDocument.pages.length - 1) {
        _pageIndex += 1;
        pageChanged = true;
        _edgeFeedback = _defaultFooterHint();
        return;
      }
      if (_sceneIndex < _documents.length - 1) {
        _sceneIndex += 1;
        _pageIndex = 0;
        pageChanged = true;
        _edgeFeedback = _defaultFooterHint();
        return;
      }
      _edgeFeedback = '已到章节终点 · 再向后翻页无效';
    });
    if (pageChanged) _resetPageScroll();
  }

  void _resetPageScroll() {
    if (_pageScrollController.hasClients) {
      _pageScrollController.jumpTo(0);
    }
  }

  String _pageIndicatorText() {
    final currentDocument = _documents[_sceneIndex];
    if (currentDocument.pages.length == 1) {
      return '单页';
    }
    return '第 ${_pageIndex + 1} / ${currentDocument.pages.length} 页';
  }

  String _defaultFooterHint() {
    final currentDocument = _documents[_sceneIndex];
    final isSinglePage = currentDocument.pages.length == 1;
    final isFirstPage = _pageIndex == 0;
    final isLastPage = _pageIndex == currentDocument.pages.length - 1;
    final hasPreviousScene = _sceneIndex > 0;
    final hasNextScene = _sceneIndex < _documents.length - 1;

    if (isSinglePage) {
      if (!hasPreviousScene && !hasNextScene) {
        return '当前章节无法分页 · 退出后回到进入前位置';
      }
      if (hasPreviousScene && !hasNextScene) {
        return '单页可切换到上一章';
      }
      if (!hasPreviousScene && hasNextScene) {
        return '单页可切换到下一章';
      }
      return '单页可切换到相邻章节';
    }
    if (isFirstPage && !hasPreviousScene) {
      return '已到第一章起点 · 再向前翻页无效';
    }
    if (isLastPage && !hasNextScene) {
      return '已到章节终点 · 再向后翻页无效';
    }
    if (isFirstPage && hasPreviousScene) {
      return '再向前一页进入上一章最后一页';
    }
    if (isLastPage && hasNextScene) {
      return '再翻一页进入下一章第一页';
    }
    return '末页后进入下一章 · 退出后回到进入前位置';
  }

  bool _canGoPrevious() => _pageIndex > 0 || _sceneIndex > 0;

  bool _canGoNext() {
    final doc = _documents[_sceneIndex];
    return _pageIndex < doc.pages.length - 1 ||
        _sceneIndex < _documents.length - 1;
  }

  String _previousHotzoneLabel() {
    final currentDocument = _documents[_sceneIndex];
    final isSinglePage = currentDocument.pages.length == 1;
    final isFirstPage = _pageIndex == 0;
    final hasPreviousScene = _sceneIndex > 0;

    if (isSinglePage || isFirstPage) {
      return hasPreviousScene ? '上一章' : '';
    }
    return '上一页';
  }

  String _nextHotzoneLabel() {
    final currentDocument = _documents[_sceneIndex];
    final isSinglePage = currentDocument.pages.length == 1;
    final isLastPage = _pageIndex == currentDocument.pages.length - 1;
    final hasNextScene = _sceneIndex < _documents.length - 1;

    if (isSinglePage || isLastPage) {
      return hasNextScene ? '下一章' : '';
    }
    return '下一页';
  }
}
