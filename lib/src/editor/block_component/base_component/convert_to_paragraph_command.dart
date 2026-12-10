import 'package:prevon_quilltext_engine/prevon_quilltext_engine.dart';
import 'package:flutter/material.dart';

final convertibleBlockTypes = [
  BulletedListBlockKeys.type,
  NumberedListBlockKeys.type,
  TodoListBlockKeys.type,
  QuoteBlockKeys.type,
  CollapsibleBlockKeys.type,
  HeadingBlockKeys.type,
];

/// Convert to paragraph command.
///
/// - support
///   - desktop
///   - web
///   - mobile
///
/// convert the current block to paragraph.
final CommandShortcutEvent convertToParagraphCommand = CommandShortcutEvent(
  key: 'convert to paragraph',
  getDescription: () => AppFlowyEditorL10n.current.cmdConvertToParagraph,
  command: 'backspace',
  handler: _convertToParagraphCommandHandler,
);

CommandShortcutEventHandler _convertToParagraphCommandHandler = (editorState) {
  final selection = editorState.selection;
  if (selection == null || !selection.isCollapsed) {
    return KeyEventResult.ignored;
  }
  final node = editorState.getNodeAtPath(selection.end.path);
  final delta = node?.delta;
  if (node == null ||
      delta == null ||
      !convertibleBlockTypes.contains(node.type)) {
    return KeyEventResult.ignored;
  }
  final index = delta.prevRunePosition(selection.startIndex);
  if (index >= 0) {
    return KeyEventResult.ignored;
  }
  final textDirection = node.attributes[blockComponentTextDirection];
  final transaction = editorState.transaction;
  transaction
    ..insertNode(
      node.path,
      paragraphNode(
        // A kind change, not a copy: the block and its children keep their ids.
        id: node.id,
        attributes: {
          ParagraphBlockKeys.delta: delta.toJson(),
        },
        textDirection: textDirection,
        children: node.children.map((e) => e.copyWith(keepIds: true)).toList(),
      ),
      deepCopy: true,
      keepIds: true,
    )
    ..deleteNode(node)
    ..afterSelection = transaction.beforeSelection;
  editorState.apply(transaction);
  return KeyEventResult.handled;
};
