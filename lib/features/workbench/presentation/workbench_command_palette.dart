import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/widgets/desktop_theme.dart';

class WorkbenchPaletteAction {
  const WorkbenchPaletteAction({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.group,
    required this.icon,
    required this.onSelect,
    this.shortcutHint,
  });

  final String id;
  final String title;
  final String subtitle;
  final String group;
  final String? shortcutHint;
  final IconData icon;
  final VoidCallback onSelect;
}

Future<void> showWorkbenchCommandPalette({
  required BuildContext context,
  required List<WorkbenchPaletteAction> actions,
}) async {
  final action = await showDialog<WorkbenchPaletteAction>(
    context: context,
    barrierLabel: '关闭命令面板',
    builder: (context) => WorkbenchCommandPalette(
      actions: actions,
      onClose: () => Navigator.of(context).pop(),
      onSelect: (action) => Navigator.of(context).pop(action),
    ),
  );
  action?.onSelect();
}

class WorkbenchCommandPalette extends StatefulWidget {
  const WorkbenchCommandPalette({
    super.key,
    required this.actions,
    required this.onClose,
    this.onSelect,
  });

  final List<WorkbenchPaletteAction> actions;
  final VoidCallback onClose;
  final ValueChanged<WorkbenchPaletteAction>? onSelect;

  @override
  State<WorkbenchCommandPalette> createState() =>
      _WorkbenchCommandPaletteState();
}

class _WorkbenchCommandPaletteState extends State<WorkbenchCommandPalette> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  final _highlightKey = GlobalKey();
  int _selectedIndex = 0;

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _moveSelection(int selectedIndex, int offset, int resultCount) {
    if (resultCount == 0) return;
    setState(() => _selectedIndex = (selectedIndex + offset) % resultCount);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final resultContext = _highlightKey.currentContext;
      if (resultContext != null) {
        Scrollable.ensureVisible(
          resultContext,
          alignment: 0.5,
          duration: const Duration(milliseconds: 120),
        );
      }
    });
  }

  void _select(WorkbenchPaletteAction action) {
    final onSelect = widget.onSelect;
    if (onSelect != null) {
      onSelect(action);
    } else {
      widget.onClose();
      action.onSelect();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final tokens = _search.text.toLowerCase().trim().split(RegExp(r'\s+'));
    final groups = <String, List<WorkbenchPaletteAction>>{};
    for (final action in widget.actions) {
      final fields = [action.title, action.subtitle, action.group];
      final searchText = fields.join(' ').toLowerCase();
      if (tokens.every(searchText.contains)) {
        groups.putIfAbsent(action.group, () => []).add(action);
      }
    }
    final results = groups.values.expand((group) => group).toList();
    final selectedIndex = results.isEmpty
        ? 0
        : _selectedIndex.clamp(0, results.length - 1);
    var index = 0;

    void selectHighlighted() {
      if (results.isNotEmpty) _select(results[selectedIndex]);
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            _moveSelection(selectedIndex, 1, results.length),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            _moveSelection(selectedIndex, -1, results.length),
        const SingleActivator(LogicalKeyboardKey.enter, includeRepeats: false):
            selectHighlighted,
        const SingleActivator(
          LogicalKeyboardKey.numpadEnter,
          includeRepeats: false,
        ): selectHighlighted,
        const SingleActivator(LogicalKeyboardKey.escape, includeRepeats: false):
            widget.onClose,
      },
      child: Dialog(
        backgroundColor: palette.surface,
        surfaceTintColor: Colors.transparent,
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 460),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          width: 560,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: TextField(
                  controller: _search,
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => selectHighlighted(),
                  onChanged: (_) {
                    setState(() => _selectedIndex = 0);
                    if (_scroll.hasClients) _scroll.jumpTo(0);
                  },
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: '搜索命令或场景',
                  ),
                ),
              ),
              if (results.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text('没有匹配的命令'),
                )
              else
                Flexible(
                  child: SingleChildScrollView(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final group in groups.entries) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                            child: Text(
                              group.key,
                              style: theme.textTheme.labelMedium,
                            ),
                          ),
                          for (final action in group.value)
                            _resultTile(
                              action,
                              selected: index++ == selectedIndex,
                              palette: palette,
                            ),
                        ],
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _resultTile(
    WorkbenchPaletteAction action, {
    required bool selected,
    required DesktopPalette palette,
  }) {
    final hint = action.shortcutHint;
    return ListTile(
      key: selected ? _highlightKey : ValueKey(action.id),
      leading: Icon(action.icon),
      title: Text(action.title),
      subtitle: action.subtitle.isEmpty ? null : Text(action.subtitle),
      trailing: hint == null
          ? null
          : DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(color: palette.border),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: Text(hint),
              ),
            ),
      selected: selected,
      selectedTileColor: palette.subtle,
      onTap: () => _select(action),
    );
  }
}
