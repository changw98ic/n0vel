import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/state/app_settings_store.dart';
import '../../../app/widgets/desktop_shell.dart';
import '../../workbench/data/workbench_ai_controller.dart';
import '../data/book_discussion_store.dart';

class NewWorkCreationResult {
  const NewWorkCreationResult({
    required this.title,
    required this.genre,
    required this.summary,
    required this.scenes,
    required this.characters,
    required this.worldNodes,
  });

  final String title;
  final String genre;
  final String summary;
  final List<({String chapterLabel, String title, String summary})> scenes;
  final List<({String name, String role, String summary})> characters;
  final List<({String title, String type, String summary})> worldNodes;

  String get preview => [
    '《$title》',
    if (genre.isNotEmpty) '题材：$genre',
    summary,
    if (scenes.isNotEmpty) '\n章节大纲',
    for (final scene in scenes)
      '${scene.chapterLabel} ${scene.title}：${scene.summary}',
    if (characters.isNotEmpty) '\n人物',
    for (final c in characters) '${c.name}（${c.role}）：${c.summary}',
    if (worldNodes.isNotEmpty) '\n世界设定',
    for (final w in worldNodes) '${w.title}（${w.type}）：${w.summary}',
  ].join('\n');
}

sealed class NewWorkWizardResult {
  const NewWorkWizardResult();
}

final class NewWorkCreationChoice extends NewWorkWizardResult {
  const NewWorkCreationChoice({
    required this.discussionId,
    required this.proposal,
  });

  final String discussionId;
  final NewWorkCreationResult proposal;
}

final class NewWorkOpenSettingsRequest extends NewWorkWizardResult {
  const NewWorkOpenSettingsRequest({required this.discussionId});

  final String discussionId;
}

Future<NewWorkWizardResult?> showNewWorkWizardDialog({
  required BuildContext context,
  required AppSettingsStore settingsStore,
  required BookDiscussionStore discussions,
  required Set<String> createdDiscussionIds,
  String? initialDiscussionId,
}) => showDialog<NewWorkWizardResult>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _BookDiscussionDialog(
    settings: settingsStore,
    discussions: discussions,
    createdDiscussionIds: createdDiscussionIds,
    initialDiscussionId: initialDiscussionId,
  ),
);

class _BookDiscussionDialog extends StatefulWidget {
  const _BookDiscussionDialog({
    required this.settings,
    required this.discussions,
    required this.createdDiscussionIds,
    this.initialDiscussionId,
  });
  final AppSettingsStore settings;
  final BookDiscussionStore discussions;
  final Set<String> createdDiscussionIds;
  final String? initialDiscussionId;

  @override
  State<_BookDiscussionDialog> createState() => _BookDiscussionDialogState();
}

class _BookDiscussionDialogState extends State<_BookDiscussionDialog> {
  List<BookDiscussion> _discussions = const [];
  BookDiscussion? _selected;
  bool _editing = false;
  bool _loadFailed = false;
  String? _resumeDiscussionId;

  @override
  void initState() {
    super.initState();
    _resumeDiscussionId = widget.initialDiscussionId;
    _load(initial: true);
  }

  void _load({bool initial = false}) {
    _editing = false;
    _selected = null;
    try {
      _discussions = widget.discussions
          .list()
          .where((item) => !widget.createdDiscussionIds.contains(item.id))
          .toList();
      _loadFailed = false;
      final resumeId = _resumeDiscussionId;
      _resumeDiscussionId = null;
      if (resumeId != null) {
        _selected = _discussions
            .where((item) => item.id == resumeId)
            .firstOrNull;
        _editing = true;
        return;
      }
      _editing = initial && _discussions.isEmpty;
    } catch (_) {
      _loadFailed = true;
    }
  }

  void _select(BookDiscussion? discussion) => setState(() {
    _selected = discussion;
    _editing = true;
  });

  @override
  Widget build(BuildContext context) {
    if (_editing) {
      return _BookConversation(
        settings: widget.settings,
        discussions: widget.discussions,
        initial: _selected,
        onList: () => setState(_load),
      );
    }
    final locale = MaterialLocalizations.of(context);
    return Dialog(
      child: SizedBox(
        width: 620,
        height: 480,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '未完成的开书讨论',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const Divider(),
              if (_loadFailed)
                Expanded(
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('读取讨论失败，请重试。'),
                        TextButton(
                          onPressed: () => setState(_load),
                          child: const Text('重试'),
                        ),
                      ],
                    ),
                  ),
                )
              else ...[
                Expanded(
                  child: _discussions.isEmpty
                      ? const Center(child: Text('暂无未完成的讨论'))
                      : ListView.builder(
                          itemCount: _discussions.length,
                          itemBuilder: (context, index) {
                            final item = _discussions[index];
                            final title = item.title;
                            final excerpt = item.input.trim().isNotEmpty
                                ? item.input.trim()
                                : item.history
                                      .where((turn) => turn.isUser)
                                      .lastOrNull
                                      ?.text;
                            final updated = DateTime.fromMillisecondsSinceEpoch(
                              item.updatedAtMs,
                            );
                            final time = locale.formatTimeOfDay(
                              TimeOfDay.fromDateTime(updated),
                            );
                            final status = item.proposalJson != null
                                ? '方案待确认'
                                : item.input.isNotEmpty
                                ? '有未发送文字'
                                : '讨论中';
                            return ListTile(
                              title: Text(
                                title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (excerpt != null && excerpt != title)
                                    Text(
                                      excerpt,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  Text(
                                    '${locale.formatShortDate(updated)} $time · $status',
                                  ),
                                ],
                              ),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () => _select(item),
                            );
                          },
                        ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.icon(
                    onPressed: () => _select(null),
                    icon: const Icon(Icons.add),
                    label: const Text('新建讨论'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _BookConversation extends StatefulWidget {
  const _BookConversation({
    required this.settings,
    required this.discussions,
    required this.initial,
    required this.onList,
  });
  final AppSettingsStore settings;
  final BookDiscussionStore discussions;
  final BookDiscussion? initial;
  final VoidCallback onList;

  @override
  State<_BookConversation> createState() => _BookConversationState();
}

class _BookConversationState extends State<_BookConversation> {
  late final _input = TextEditingController(text: widget.initial?.input);
  final _focus = FocusNode();
  final _scroll = ScrollController();
  late final _id = widget.initial?.id ?? BookDiscussion.newId();
  late final _history = <EditorialChatMessage>[
    ...?widget.initial?.history,
    if (widget.initial == null)
      const EditorialChatMessage(
        isUser: false,
        text: '你想从什么开始？可以讲一个画面、一个人物，或一个还没想明白的问题。',
      ),
  ];
  String? _proposalJson;
  NewWorkCreationResult? _proposal;
  String? _pendingMessage;
  bool _busy = false;
  bool _leaving = false;
  String? _error;
  String? _saveError;
  Future<bool> _lastWrite = Future.value(true);
  int _saveRevision = 0;

  NewWorkCreationResult _decodeProposal(String raw) {
    final result = WorkbenchAiController.parseBookPlan(raw);
    return NewWorkCreationResult(
      title: result.title,
      genre: result.genre,
      summary: result.plan.summary,
      scenes: result.plan.scenes,
      characters: result.plan.characters,
      worldNodes: result.plan.worldNodes,
    );
  }

  @override
  void initState() {
    super.initState();
    _proposalJson = widget.initial?.proposalJson;
    if (_proposalJson case final raw?) {
      try {
        _proposal = _decodeProposal(raw);
      } on FormatException {
        _error = '开书方案无法恢复，请重新整理。';
      } on StateError {
        _error = '开书方案无法恢复，请重新整理。';
      }
    }
    _showLatest();
  }

  @override
  void dispose() {
    _scroll.dispose();
    _focus.dispose();
    _input.dispose();
    super.dispose();
  }

  Future<bool> _save() {
    final input = _pendingMessage ?? _input.text;
    final snapshot = BookDiscussion(
      id: _id,
      history: _history,
      input: input,
      proposalJson: _proposalJson,
      proposalTitle: _proposal?.title,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    return _lastWrite = _persist(snapshot, ++_saveRevision);
  }

  Future<bool> _persist(BookDiscussion snapshot, int revision) async {
    try {
      if (snapshot.history.length == 1 && snapshot.input.isEmpty) {
        await widget.discussions.remove(snapshot.id);
      } else {
        await widget.discussions.save(snapshot);
      }
      if (mounted && revision == _saveRevision && _saveError != null) {
        setState(() => _saveError = null);
      }
      return true;
    } catch (_) {
      if (mounted && revision == _saveRevision) {
        setState(() => _saveError = '讨论未保存，请重试。');
      }
      return false;
    }
  }

  String _friendlyRequestError(Object error, {required bool preparePlan}) {
    final raw = switch (error) {
      FormatException(:final message) => message,
      StateError(:final message) => message,
      _ => '',
    };
    final message = raw.trim();
    if (message.isNotEmpty) {
      return message;
    }
    return preparePlan ? '整理开书方案失败，请检查 AI 设置后重试。' : 'AI 暂时无法回复，请检查 AI 设置后重试。';
  }

  Future<void> _leave(VoidCallback action) async {
    if (_leaving) return;
    setState(() => _leaving = true);
    final saved = await (_saveError == null ? _lastWrite : _save());
    if (!mounted) return;
    if (saved) {
      action();
    } else {
      setState(() => _leaving = false);
    }
  }

  void _showLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  Future<void> _request({bool preparePlan = false}) async {
    if (_busy || _leaving) return;
    final message = _input.text.trim();
    if (!preparePlan && message.isEmpty) return;
    final settings = widget.settings;
    if (!settings.hasAnyReadyConfiguration || settings.hasPersistenceIssue) {
      setState(() => _error = '请先配置可用的 AI 连接，再继续对话。');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      if (!preparePlan) {
        _pendingMessage = message;
        _input.clear();
      }
    });
    _showLatest();
    try {
      if (!await _save() || !mounted || _leaving) return;
      final reply = await WorkbenchAiController.requestBookPlanningReply(
        settingsStore: settings,
        history: [
          ..._history,
          if (!preparePlan) EditorialChatMessage(isUser: true, text: message),
        ],
        preparePlan: preparePlan,
      );
      if (!mounted || _leaving) return;
      final proposal = preparePlan ? _decodeProposal(reply) : null;
      setState(() {
        if (!preparePlan) {
          _history.add(EditorialChatMessage(isUser: true, text: message));
        }
        _pendingMessage = null;
        _proposal = proposal;
        _proposalJson = preparePlan ? reply : null;
        _history.add(
          EditorialChatMessage(isUser: false, text: proposal?.preview ?? reply),
        );
      });
      await _save();
    } catch (error) {
      if (mounted && !_leaving) {
        setState(
          () => _error = _friendlyRequestError(error, preparePlan: preparePlan),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          if (_pendingMessage case final pending?) {
            _input.value = TextEditingValue(
              text: pending,
              selection: TextSelection.collapsed(offset: pending.length),
            );
            _pendingMessage = null;
          }
          _busy = false;
        });
        if (!_leaving) {
          _focus.requestFocus();
          _showLatest();
        }
      }
    }
  }

  Future<void> _openSettings() {
    return _leave(
      () =>
          Navigator.pop(context, NewWorkOpenSettingsRequest(discussionId: _id)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = desktopPalette(context);
    final theme = Theme.of(context);
    return PopScope<NewWorkWizardResult?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_leave(() => Navigator.pop(context)));
      },
      child: Dialog(
        backgroundColor: palette.surface,
        child: SizedBox(
          width: 620,
          height: 560,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text('构建完整作品', style: theme.textTheme.titleLarge),
                    ),
                    TextButton(
                      onPressed: () => _leave(widget.onList),
                      child: const Text('返回讨论列表'),
                    ),
                    IconButton(
                      tooltip: '关闭',
                      icon: const Icon(Icons.close),
                      onPressed: () => _leave(() => Navigator.pop(context)),
                    ),
                  ],
                ),
                const Divider(),
                Expanded(
                  child: ListView.builder(
                    controller: _scroll,
                    itemCount:
                        _history.length + (_pendingMessage == null ? 0 : 1),
                    itemBuilder: (context, index) {
                      final turn = index == _history.length
                          ? EditorialChatMessage(
                              isUser: true,
                              text: _pendingMessage!,
                            )
                          : _history[index];
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Align(
                          alignment: turn.isUser
                              ? Alignment.centerRight
                              : Alignment.centerLeft,
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: turn.isUser
                                  ? palette.subtle
                                  : palette.canvas,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  turn.isUser ? '你' : 'AI 编辑',
                                  style: theme.textTheme.labelSmall,
                                ),
                                const SizedBox(height: 4),
                                SelectableText(turn.text),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                if (_busy) const LinearProgressIndicator(),
                if (_saveError case final error?) ...[
                  Text(error, style: TextStyle(color: palette.danger)),
                  Wrap(
                    alignment: WrapAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () {
                          _leaving = true;
                          Navigator.pop(context);
                        },
                        child: const Text('放弃未保存改动并关闭'),
                      ),
                      TextButton(
                        onPressed: () => _save(),
                        child: const Text('重试保存'),
                      ),
                    ],
                  ),
                ],
                if (_error case final error?)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          error,
                          style: TextStyle(color: palette.danger),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      TextButton(
                        onPressed: _busy || _leaving ? null : _openSettings,
                        child: const Text('AI 设置'),
                      ),
                    ],
                  ),
                const SizedBox(height: 8),
                TextField(
                  key: const ValueKey('book-chat-input'),
                  controller: _input,
                  focusNode: _focus,
                  autofocus: true,
                  readOnly: _busy || _leaving,
                  onChanged: (_) => _save(),
                  minLines: 1,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    hintText: '说说你的想法…',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _input,
                  builder: (context, value, _) => Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    children: [
                      if (_history.length > 1 && _proposal == null)
                        OutlinedButton(
                          onPressed: _busy || value.text.trim().isNotEmpty
                              ? null
                              : () => _request(preparePlan: true),
                          child: const Text('整理开书方案'),
                        ),
                      if (_proposal case final proposal?)
                        FilledButton(
                          onPressed: _busy || value.text.trim().isNotEmpty
                              ? null
                              : () => _leave(
                                  () => Navigator.pop(
                                    context,
                                    NewWorkCreationChoice(
                                      discussionId: _id,
                                      proposal: proposal,
                                    ),
                                  ),
                                ),
                          child: const Text('创建作品'),
                        ),
                      FilledButton.tonal(
                        onPressed: _busy || value.text.trim().isEmpty
                            ? null
                            : () => _request(),
                        child: const Text('发送'),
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
}
