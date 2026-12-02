import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class SaveVersionIntent extends Intent {
  const SaveVersionIntent();
}

class ToggleChapterDrawerIntent extends Intent {
  const ToggleChapterDrawerIntent();
}

class OpenCommandPaletteIntent extends Intent {
  const OpenCommandPaletteIntent();
}

class ToggleDeepFocusIntent extends Intent {
  const ToggleDeepFocusIntent();
}

class FindInChapterIntent extends Intent {
  const FindInChapterIntent();
}

class ReplaceInChapterIntent extends Intent {
  const ReplaceInChapterIntent();
}

class OpenVersionHistoryIntent extends Intent {
  const OpenVersionHistoryIntent();
}

class ToggleResourcesPanelIntent extends Intent {
  const ToggleResourcesPanelIntent();
}

class ToggleAiPanelIntent extends Intent {
  const ToggleAiPanelIntent();
}

class ToggleSettingsPanelIntent extends Intent {
  const ToggleSettingsPanelIntent();
}

class OpenReadingModeIntent extends Intent {
  const OpenReadingModeIntent();
}

class CreateSceneIntent extends Intent {
  const CreateSceneIntent();
}

class CloseActivePanelIntent extends Intent {
  const CloseActivePanelIntent();
}

class SelectPreviousSceneIntent extends Intent {
  const SelectPreviousSceneIntent();
}

class SelectNextSceneIntent extends Intent {
  const SelectNextSceneIntent();
}

class ToggleDialogueModeIntent extends Intent {
  const ToggleDialogueModeIntent();
}

class NextDialogueIntent extends Intent {
  const NextDialogueIntent();
}

class PrevDialogueIntent extends Intent {
  const PrevDialogueIntent();
}

class NextReviewIssueIntent extends Intent {
  const NextReviewIssueIntent();
}

class PrevReviewIssueIntent extends Intent {
  const PrevReviewIssueIntent();
}

class QuickMarkIntent extends Intent {
  const QuickMarkIntent();
}

class ToggleRevisionStudioIntent extends Intent {
  const ToggleRevisionStudioIntent();
}

final Map<SingleActivator, Intent> workbenchShortcutMap = {
  const SingleActivator(LogicalKeyboardKey.keyS, meta: true):
      const SaveVersionIntent(),
  const SingleActivator(LogicalKeyboardKey.keyS, control: true):
      const SaveVersionIntent(),

  const SingleActivator(LogicalKeyboardKey.backslash, meta: true):
      const ToggleChapterDrawerIntent(),
  const SingleActivator(LogicalKeyboardKey.backslash, control: true):
      const ToggleChapterDrawerIntent(),

  const SingleActivator(LogicalKeyboardKey.keyK, meta: true):
      const OpenCommandPaletteIntent(),
  const SingleActivator(LogicalKeyboardKey.keyK, control: true):
      const OpenCommandPaletteIntent(),
  const SingleActivator(LogicalKeyboardKey.keyF, meta: true, shift: true):
      const ToggleDeepFocusIntent(),
  const SingleActivator(LogicalKeyboardKey.keyF, control: true, shift: true):
      const ToggleDeepFocusIntent(),
  const SingleActivator(LogicalKeyboardKey.keyF, meta: true):
      const FindInChapterIntent(),
  const SingleActivator(LogicalKeyboardKey.keyF, control: true):
      const FindInChapterIntent(),
  const SingleActivator(LogicalKeyboardKey.keyH, meta: true):
      const ReplaceInChapterIntent(),
  const SingleActivator(LogicalKeyboardKey.keyH, control: true):
      const ReplaceInChapterIntent(),
  const SingleActivator(LogicalKeyboardKey.keyF, meta: true, alt: true):
      const ReplaceInChapterIntent(),
  const SingleActivator(LogicalKeyboardKey.keyH, meta: true, shift: true):
      const OpenVersionHistoryIntent(),
  const SingleActivator(LogicalKeyboardKey.keyH, control: true, shift: true):
      const OpenVersionHistoryIntent(),

  const SingleActivator(LogicalKeyboardKey.keyP, meta: true, shift: true):
      const ToggleResourcesPanelIntent(),
  const SingleActivator(LogicalKeyboardKey.keyP, control: true, shift: true):
      const ToggleResourcesPanelIntent(),

  const SingleActivator(LogicalKeyboardKey.keyA, meta: true, shift: true):
      const ToggleAiPanelIntent(),
  const SingleActivator(LogicalKeyboardKey.keyA, control: true, shift: true):
      const ToggleAiPanelIntent(),

  const SingleActivator(LogicalKeyboardKey.comma, meta: true, shift: true):
      const ToggleSettingsPanelIntent(),
  const SingleActivator(LogicalKeyboardKey.comma, control: true, shift: true):
      const ToggleSettingsPanelIntent(),

  const SingleActivator(LogicalKeyboardKey.keyR, meta: true, shift: true):
      const OpenReadingModeIntent(),
  const SingleActivator(LogicalKeyboardKey.keyR, control: true, shift: true):
      const OpenReadingModeIntent(),

  const SingleActivator(LogicalKeyboardKey.keyN, meta: true):
      const CreateSceneIntent(),
  const SingleActivator(LogicalKeyboardKey.keyN, control: true):
      const CreateSceneIntent(),

  const SingleActivator(LogicalKeyboardKey.keyD, meta: true, shift: true):
      const ToggleDialogueModeIntent(),
  const SingleActivator(LogicalKeyboardKey.keyD, control: true, shift: true):
      const ToggleDialogueModeIntent(),
  const SingleActivator(LogicalKeyboardKey.f8): const NextDialogueIntent(),
  const SingleActivator(LogicalKeyboardKey.bracketRight, alt: true):
      const NextDialogueIntent(),
  const SingleActivator(LogicalKeyboardKey.f8, shift: true):
      const PrevDialogueIntent(),
  const SingleActivator(LogicalKeyboardKey.bracketLeft, alt: true):
      const PrevDialogueIntent(),
  const SingleActivator(LogicalKeyboardKey.f6): const NextReviewIssueIntent(),
  const SingleActivator(LogicalKeyboardKey.bracketRight, meta: true, alt: true):
      const NextReviewIssueIntent(),
  const SingleActivator(
    LogicalKeyboardKey.bracketRight,
    control: true,
    alt: true,
  ): const NextReviewIssueIntent(),
  const SingleActivator(LogicalKeyboardKey.f6, shift: true):
      const PrevReviewIssueIntent(),
  const SingleActivator(LogicalKeyboardKey.bracketLeft, meta: true, alt: true):
      const PrevReviewIssueIntent(),
  const SingleActivator(
    LogicalKeyboardKey.bracketLeft,
    control: true,
    alt: true,
  ): const PrevReviewIssueIntent(),
  const SingleActivator(LogicalKeyboardKey.keyM, meta: true, shift: true):
      const QuickMarkIntent(),
  const SingleActivator(LogicalKeyboardKey.keyM, control: true, shift: true):
      const QuickMarkIntent(),
  const SingleActivator(LogicalKeyboardKey.keyJ, meta: true, shift: true):
      const ToggleRevisionStudioIntent(),
  const SingleActivator(LogicalKeyboardKey.keyJ, control: true, shift: true):
      const ToggleRevisionStudioIntent(),

  const SingleActivator(LogicalKeyboardKey.escape):
      const CloseActivePanelIntent(),

  // Scene navigation leaves the document-selection shortcuts to the editor.
  const SingleActivator(LogicalKeyboardKey.arrowUp, meta: true, alt: true):
      const SelectPreviousSceneIntent(),
  const SingleActivator(LogicalKeyboardKey.arrowUp, control: true, alt: true):
      const SelectPreviousSceneIntent(),
  const SingleActivator(LogicalKeyboardKey.arrowDown, meta: true, alt: true):
      const SelectNextSceneIntent(),
  const SingleActivator(LogicalKeyboardKey.arrowDown, control: true, alt: true):
      const SelectNextSceneIntent(),
};

// macOS uses Control combinations such as Control+F for editing text.
final _macWorkbenchShortcuts = {
  for (final entry in workbenchShortcutMap.entries)
    if (!entry.key.control &&
        !(entry.key.alt &&
            !entry.key.meta &&
            (entry.key.trigger == LogicalKeyboardKey.bracketLeft ||
                entry.key.trigger == LogicalKeyboardKey.bracketRight)))
      entry.key: entry.value,
};

final _controlWorkbenchShortcuts = {
  for (final entry in workbenchShortcutMap.entries)
    if (!entry.key.meta) entry.key: entry.value,
};

typedef WorkbenchShortcutCallback = void Function();

CallbackAction<T> _shortcutAction<T extends Intent>(
  WorkbenchShortcutCallback callback,
) {
  return CallbackAction<T>(
    onInvoke: (_) {
      callback();
      return null;
    },
  );
}

class WorkbenchShortcutActions extends StatelessWidget {
  const WorkbenchShortcutActions({
    super.key,
    required this.child,
    required this.onSaveVersion,
    required this.onToggleResourcesPanel,
    required this.onToggleAiPanel,
    required this.onToggleSettingsPanel,
    required this.onOpenReadingMode,
    required this.onCreateScene,
    required this.onCloseActivePanel,
    required this.onSelectPreviousScene,
    required this.onSelectNextScene,
    required this.onOpenCommandPalette,
    required this.onToggleChapterDrawer,
    required this.onToggleDeepFocus,
    required this.onFindInChapter,
    required this.onReplaceInChapter,
    required this.onOpenVersionHistory,
    this.onToggleRevisionStudio,
    this.onQuickMark,
    this.onPrevReviewIssue,
    this.onNextReviewIssue,
    this.onPrevDialogue,
    this.onNextDialogue,
    this.onToggleDialogueMode,
  });

  final Widget child;
  final WorkbenchShortcutCallback onSaveVersion;
  final WorkbenchShortcutCallback onToggleResourcesPanel;
  final WorkbenchShortcutCallback onToggleAiPanel;
  final WorkbenchShortcutCallback onToggleSettingsPanel;
  final WorkbenchShortcutCallback onOpenReadingMode;
  final WorkbenchShortcutCallback onCreateScene;
  final WorkbenchShortcutCallback onCloseActivePanel;
  final WorkbenchShortcutCallback onSelectPreviousScene;
  final WorkbenchShortcutCallback onSelectNextScene;
  final WorkbenchShortcutCallback onOpenCommandPalette;
  final WorkbenchShortcutCallback onToggleChapterDrawer;
  final WorkbenchShortcutCallback onToggleDeepFocus;
  final WorkbenchShortcutCallback onFindInChapter;
  final WorkbenchShortcutCallback onReplaceInChapter;
  final WorkbenchShortcutCallback onOpenVersionHistory;
  final WorkbenchShortcutCallback? onToggleRevisionStudio;
  final WorkbenchShortcutCallback? onQuickMark;
  final WorkbenchShortcutCallback? onPrevReviewIssue;
  final WorkbenchShortcutCallback? onNextReviewIssue;
  final WorkbenchShortcutCallback? onPrevDialogue;
  final WorkbenchShortcutCallback? onNextDialogue;
  final WorkbenchShortcutCallback? onToggleDialogueMode;

  @override
  Widget build(BuildContext context) {
    return Shortcuts(
      shortcuts: defaultTargetPlatform == TargetPlatform.macOS
          ? _macWorkbenchShortcuts
          : _controlWorkbenchShortcuts,
      child: Actions(
        actions: <Type, Action<Intent>>{
          if (onToggleDialogueMode case final callback?)
            ToggleDialogueModeIntent: _shortcutAction<ToggleDialogueModeIntent>(
              callback,
            ),
          if (onNextDialogue case final callback?)
            NextDialogueIntent: _shortcutAction<NextDialogueIntent>(callback),
          if (onPrevDialogue case final callback?)
            PrevDialogueIntent: _shortcutAction<PrevDialogueIntent>(callback),
          if (onNextReviewIssue case final callback?)
            NextReviewIssueIntent: _shortcutAction<NextReviewIssueIntent>(
              callback,
            ),
          if (onPrevReviewIssue case final callback?)
            PrevReviewIssueIntent: _shortcutAction<PrevReviewIssueIntent>(
              callback,
            ),
          if (onQuickMark case final callback?)
            QuickMarkIntent: _shortcutAction<QuickMarkIntent>(callback),
          if (onToggleRevisionStudio case final callback?)
            ToggleRevisionStudioIntent:
                _shortcutAction<ToggleRevisionStudioIntent>(callback),
          SaveVersionIntent: _shortcutAction<SaveVersionIntent>(onSaveVersion),
          ToggleChapterDrawerIntent: _shortcutAction<ToggleChapterDrawerIntent>(
            onToggleChapterDrawer,
          ),
          ToggleResourcesPanelIntent:
              _shortcutAction<ToggleResourcesPanelIntent>(
                onToggleResourcesPanel,
              ),
          ToggleAiPanelIntent: _shortcutAction<ToggleAiPanelIntent>(
            onToggleAiPanel,
          ),
          ToggleSettingsPanelIntent: _shortcutAction<ToggleSettingsPanelIntent>(
            onToggleSettingsPanel,
          ),
          OpenReadingModeIntent: _shortcutAction<OpenReadingModeIntent>(
            onOpenReadingMode,
          ),
          CreateSceneIntent: _shortcutAction<CreateSceneIntent>(onCreateScene),
          CloseActivePanelIntent: _shortcutAction<CloseActivePanelIntent>(
            onCloseActivePanel,
          ),
          SelectPreviousSceneIntent: _shortcutAction<SelectPreviousSceneIntent>(
            onSelectPreviousScene,
          ),
          SelectNextSceneIntent: _shortcutAction<SelectNextSceneIntent>(
            onSelectNextScene,
          ),
          OpenCommandPaletteIntent: _shortcutAction<OpenCommandPaletteIntent>(
            onOpenCommandPalette,
          ),
          ToggleDeepFocusIntent: _shortcutAction<ToggleDeepFocusIntent>(
            onToggleDeepFocus,
          ),
          FindInChapterIntent: _shortcutAction<FindInChapterIntent>(
            onFindInChapter,
          ),
          ReplaceInChapterIntent: _shortcutAction<ReplaceInChapterIntent>(
            onReplaceInChapter,
          ),
          OpenVersionHistoryIntent: _shortcutAction<OpenVersionHistoryIntent>(
            onOpenVersionHistory,
          ),
        },
        child: child,
      ),
    );
  }
}
