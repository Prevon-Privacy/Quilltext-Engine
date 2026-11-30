import 'package:prevon_quilltext_engine/prevon_quilltext_engine.dart';

/// PREVON PATCH: typing a space after something that looks like a web
/// address (`https://x.y/z`, `www.x.y`, `example.org`) turns that word
/// into a link (what counts is decided in `auto_link.dart`; a phone keyboard
/// that commits the space with the word, and Enter, are caught by
/// [attachAutoLinkWatcher]). The link is a normal `href` run, so tapping
/// opens it and "Remove link" turns it back into plain text (it is not
/// re-linked until the user types another space after it).
final CharacterShortcutEvent autoLinkOnSpace = CharacterShortcutEvent(
  key: 'auto-link a typed web address',
  character: ' ',
  handler: (editorState) async => handleAutoLinkBeforeSpace(editorState),
);

/// Always returns false: the typed space is still inserted by the caller; this
/// only applies the link format to the word before the caret.
bool handleAutoLinkBeforeSpace(EditorState editorState) {
  final selection = editorState.selection;
  if (selection == null || !selection.isCollapsed) return false;
  final node = editorState.getNodeAtPath(selection.end.path);
  final delta = node?.delta;
  if (node == null || delta == null) return false;
  // No links inside code blocks.
  if (node.type == 'code') return false;

  final caret = selection.end.offset;
  final span = linkSpanEndingAt(delta.toPlainText(), caret);
  if (span != null) applyAutoLink(editorState, node, span);
  return false;
}
