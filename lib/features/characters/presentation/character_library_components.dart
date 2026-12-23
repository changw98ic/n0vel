import 'package:flutter/material.dart';

import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/desktop_shell.dart';
import '../../../domain/workspace_models.dart';

class CharacterListButton extends StatelessWidget {
  const CharacterListButton({
    this.buttonKey,
    required this.label,
    this.selected = false,
    required this.onPressed,
    super.key,
  });

  final Key? buttonKey;
  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    if (selected) {
      return SizedBox(
        width: double.infinity,
        child: FilledButton(
          key: buttonKey,
          onPressed: onPressed,
          child: Text(label),
        ),
      );
    }
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton(
        key: buttonKey,
        onPressed: onPressed,
        child: Text(label),
      ),
    );
  }
}

class CharacterInfoBlock extends StatelessWidget {
  const CharacterInfoBlock({
    required this.title,
    required this.message,
    super.key,
  });

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppDesignTokens.space12),
      decoration: appPanelDecoration(
        context,
        color: desktopPalette(context).subtle,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: AppDesignTokens.space4),
          Text(message, style: Theme.of(context).textTheme.bodyMedium),
        ],
      ),
    );
  }
}

class CharacterEditableTextField extends StatelessWidget {
  const CharacterEditableTextField({
    required this.fieldKey,
    required this.label,
    required this.initialValue,
    required this.onChanged,
    this.maxLines = 1,
    super.key,
  });

  final Key fieldKey;
  final String label;
  final String initialValue;
  final ValueChanged<String> onChanged;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      key: fieldKey,
      initialValue: initialValue,
      maxLines: maxLines,
      onChanged: onChanged,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
    );
  }
}

class CharacterStateCard extends StatelessWidget {
  const CharacterStateCard({
    required this.title,
    required this.message,
    super.key,
  });

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppDesignTokens.space12),
      decoration: appPanelDecoration(
        context,
        color: desktopPalette(context).subtle,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: AppDesignTokens.space8),
          Text(message, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}

class CharacterSceneLinkPickerDialog extends StatefulWidget {
  const CharacterSceneLinkPickerDialog({
    required this.candidateScenes,
    super.key,
  });

  static const searchFieldKey = ValueKey<String>(
    'character-library-scene-picker-search',
  );

  final List<SceneRecord> candidateScenes;

  @override
  State<CharacterSceneLinkPickerDialog> createState() =>
      _CharacterSceneLinkPickerDialogState();
}

class _CharacterSceneLinkPickerDialogState
    extends State<CharacterSceneLinkPickerDialog> {
  final TextEditingController _searchController = TextEditingController();
  final Set<String> _selectedSceneIds = <String>{};

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<SceneRecord> get _filteredScenes {
    final query = _searchController.text.trim().toLowerCase();
    if (query.isEmpty) {
      return widget.candidateScenes;
    }
    return [
      for (final scene in widget.candidateScenes)
        if (scene.displayLocation.toLowerCase().contains(query)) scene,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final filtered = _filteredScenes;
    return DesktopModalDialog(
      title: '添加关联场景',
      description: '搜索并选择要关联到当前角色的场景。',
      width: 520,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: CharacterSceneLinkPickerDialog.searchFieldKey,
            controller: _searchController,
            decoration: const InputDecoration(
              labelText: '搜索场景',
              hintText: '按章节或场景名搜索',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: AppDesignTokens.space12),
          if (widget.candidateScenes.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(
                vertical: AppDesignTokens.space16,
              ),
              child: Text('没有可添加的场景', style: theme.textTheme.bodyMedium),
            )
          else if (filtered.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(
                vertical: AppDesignTokens.space16,
              ),
              child: Text('没有匹配的场景', style: theme.textTheme.bodyMedium),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: ListView.builder(
                primary: false,
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                itemCount: filtered.length,
                itemBuilder: (context, index) {
                  final scene = filtered[index];
                  return CheckboxListTile(
                    key: ValueKey('character-library-scene-option-${scene.id}'),
                    value: _selectedSceneIds.contains(scene.id),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text(scene.displayLocation),
                    onChanged: (checked) {
                      setState(() {
                        if (checked == true) {
                          _selectedSceneIds.add(scene.id);
                        } else {
                          _selectedSceneIds.remove(scene.id);
                        }
                      });
                    },
                  );
                },
              ),
            ),
        ],
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _selectedSceneIds.isEmpty
              ? null
              : () => Navigator.of(context).pop(_selectedSceneIds.toList()),
          child: const Text('确定'),
        ),
      ],
    );
  }
}
