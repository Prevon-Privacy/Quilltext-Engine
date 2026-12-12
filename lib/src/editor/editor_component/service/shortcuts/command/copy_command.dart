import 'package:prevon_quilltext_engine/prevon_quilltext_engine.dart';
import 'package:flutter/material.dart';

/// Copy.
///
/// - support
///   - desktop
///   - web
///
final CommandShortcutEvent copyCommand = CommandShortcutEvent(
  key: 'copy the selected content',
  getDescription: () => AppFlowyEditorL10n.current.cmdCopySelection,
  command: 'ctrl+c',
  macOSCommand: 'cmd+c',
  handler: _copyCommandHandler,
);

CommandShortcutEventHandler _copyCommandHandler = (editorState) {
  final selection = editorState.selection?.normalized;
  if (selection == null || selection.isCollapsed) {
    return KeyEventResult.ignored;
  }

  // plain text.
  final text = editorState.getTextInSelection(selection).join('\n');

  // html
  final nodes = editorState.getSelectedNodes(
    selection: selection,
  );
  // The rich twin: the blocks as the editor holds them, so a paste into another note keeps every format (see AppFlowyClipboard).
  final rich = [for (final n in nodes) n.copyWith()];
  final document = Document.blank()..insert([0], nodes);
  final html = documentToHTML(document);

  () async {
    await AppFlowyClipboard.setData(
      text: text.isEmpty ? null : text,
      html: html.isEmpty ? null : html,
      nodes: rich,
    );
  }();

  return KeyEventResult.handled;
};
