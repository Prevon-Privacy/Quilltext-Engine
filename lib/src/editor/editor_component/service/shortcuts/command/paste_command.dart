import 'dart:async';

import 'package:prevon_quilltext_engine/prevon_quilltext_engine.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'auto_link.dart';
import 'paste_lines.dart';
import 'url_phone_regex.dart';

final List<CommandShortcutEvent> pasteCommands = [
  pasteCommand,
  pasteTextWithoutFormattingCommand,
];

/// Paste.
///
/// - support
///   - desktop
///   - web
///
final CommandShortcutEvent pasteCommand = CommandShortcutEvent(
  key: 'paste the content',
  getDescription: () => AppFlowyEditorL10n.current.cmdPasteContent,
  command: 'ctrl+v',
  macOSCommand: 'cmd+v',
  handler: _pasteCommandHandler,
);

final CommandShortcutEvent pasteTextWithoutFormattingCommand =
    CommandShortcutEvent(
  key: 'paste the content as plain text',
  getDescription: () => AppFlowyEditorL10n.current.cmdPasteContentAsPlainText,
  command: 'ctrl+shift+v',
  macOSCommand: 'cmd+shift+v',
  handler: _pasteTextWithoutFormattingCommandHandler,
);

CommandShortcutEventHandler _pasteTextWithoutFormattingCommandHandler =
    (editorState) {
  final selection = editorState.selection;
  if (selection == null) {
    return KeyEventResult.ignored;
  }

  () async {
    final data = await AppFlowyClipboard.getData();
    final text = data.text;
    if (text != null && text.isNotEmpty) {
      await editorState.pastePlainText(text);
    }
  }();

  return KeyEventResult.handled;
};

/// Called after a paste whose whole clipboard text was ONE url and the url
/// landed as a link at [offset]..[offset]+[length] of [node]. The host app
/// uses it to offer "Paste as plain text" (see [unlinkPastedUrl]).
typedef UrlPasteListener = void Function(
  EditorState editorState,
  Node node,
  int offset,
  int length,
  String url,
);

UrlPasteListener? urlPasteListener;

/// The clipboard text when it is exactly one http(s) URL (trimmed, one
/// line, nothing else); otherwise null. Prose that merely contains a link
/// and multi-link pastes never qualify.
String? singleUrlOrNull(String? text) {
  final t = text?.trim();
  if (t == null || t.isEmpty || RegExp(r'\s').hasMatch(t)) {
    return null;
  }
  final span = linkSpanEndingAt(t, t.length);
  return (span != null &&
          span.start == 0 &&
          span.end == t.length &&
          RegExp('^[a-z][a-z0-9+.-]*://', caseSensitive: false).hasMatch(t))
      ? t
      : null;
}

/// Removes the link from [url] at [offset] in [node] if it is still there
/// unchanged (the user may have typed since the paste). Returns whether it
/// did anything.
Future<bool> unlinkPastedUrl(
  EditorState editorState,
  Node node,
  int offset,
  int length,
  String url,
) async {
  final delta = node.delta;
  if (node.parent == null ||
      delta == null ||
      offset + length > delta.length ||
      delta.toPlainText().substring(offset, offset + length) != url) {
    return false;
  }
  final transaction = editorState.transaction
    ..formatText(node, offset, length, {AppFlowyRichTextKeys.href: null});
  await editorState.apply(transaction);
  return true;
}

/// The reverse of [unlinkPastedUrl]: makes [url] at [offset] in [node] a link
/// again if it is still there unchanged.
Future<bool> relinkPastedUrl(
  EditorState editorState,
  Node node,
  int offset,
  int length,
  String url,
) async {
  final delta = node.delta;
  if (node.parent == null ||
      delta == null ||
      offset + length > delta.length ||
      delta.toPlainText().substring(offset, offset + length) != url) {
    return false;
  }
  final transaction = editorState.transaction
    ..formatText(node, offset, length, {AppFlowyRichTextKeys.href: url});
  await editorState.apply(transaction);
  return true;
}

final RegExp _htmlPicture = RegExp(r'<img\b', caseSensitive: false);

/// Offers the clipboard to the host's [ClipboardMediaPaster] when it may hold a picture. Plain
/// text pastes never reach it (no extra platform call); an HTML copy that carries a picture does,
/// so a picture copied from a web page becomes a local attachment, not a remote `<img>` link.
/// True when the host took the clipboard. With no host bridge, or no editor context, false.
Future<bool> _pasteClipboardMedia(
  EditorState editorState,
  String? text,
  String? html,
) async {
  final hasText = text != null && text.trim().isNotEmpty;
  final htmlHasPicture = html != null && _htmlPicture.hasMatch(html);
  if (hasText && !htmlHasPicture) {
    return false;
  }
  final context = editorState.service.scrollServiceKey.currentContext;
  if (context == null || !context.mounted) {
    return false;
  }
  final ClipboardMediaPaster paster;
  try {
    paster = context.read<ClipboardMediaPaster>();
  } on ProviderNotFoundException {
    return false;
  }
  try {
    return await paster.pasteMedia();
  } catch (_) {
    return false;
  }
}

CommandShortcutEventHandler _pasteCommandHandler = (editorState) {
  if (editorState.selection == null) {
    return KeyEventResult.ignored;
  }
  unawaited(pasteFromClipboard(editorState));
  return KeyEventResult.handled;
};

/// THE paste: the keyboard shortcut, the context menu and the touch toolbar all land here, so they can never disagree.
/// Order of preference: a picture on the clipboard, the editor's own rich copy (every format, from another note or this one), HTML,
/// then plain text (web addresses become links, see `auto_link.dart`).
Future<void> pasteFromClipboard(EditorState editorState) async {
  final selection = editorState.selection;
  if (selection == null) {
    return;
  }
  final start = selection.normalized.start;

  {
    final data = await AppFlowyClipboard.getData();
    final text = data.text;
    final html = data.html;
    if (await _pasteClipboardMedia(editorState, text, html)) {
      return;
    }
    final url = singleUrlOrNull(text);
    var pasted = false;
    final rich = data.richNodes;
    // A clipboard that is just one web address keeps the plain road: over selected words it makes them the link's text.
    if (rich != null && rich.isNotEmpty && url == null) {
      try {
        pasted = await editorState.pasteRichNodes(rich);
      } catch (_) {
        // A rich paste that fails falls back to the HTML or plain text below.
        pasted = false;
      }
    }
    if (!pasted && html != null && html.isNotEmpty) {
      // if the html is pasted successfully, then return
      // otherwise, paste the plain text
      try {
        pasted = await editorState.pasteHtml(html);
      } catch (_) {
        // Catches Errors too (StackOverflowError, OOM-adjacent): a failed HTML paste must fall
        // through to the plain-text paste below, never drop the paste.
        pasted = false;
      }
    }

    if (!pasted && text != null && text.isNotEmpty) {
      await editorState.pastePlainText(text);
      pasted = true;
    }

    final listener = urlPasteListener;
    if (!pasted || url == null || listener == null) {
      return;
    }
    // Only offer the choice when the url really landed as a link.
    final node = editorState.getNodeAtPath(start.path);
    final delta = node?.delta;
    if (node == null ||
        delta == null ||
        start.offset + url.length > delta.length) {
      return;
    }
    final landed = delta.toPlainText().substring(
              start.offset,
              start.offset + url.length,
            ) ==
        url;
    final linked = delta
        .slice(start.offset, start.offset + url.length)
        .any((op) => op.attributes?[AppFlowyRichTextKeys.href] != null);
    if (landed && linked) {
      listener(editorState, node, start.offset, url.length, url);
    }
  }
}

// Web addresses come from `auto_link.dart` and the phone regex from
// `url_phone_regex.dart`, shared with the save-time linkifier in
// `linkify_plain_text.dart` so the paths cannot drift.
final RegExp _phoneRegex = kPhoneRegex;

extension on EditorState {
  /// Pastes blocks copied by this editor (see [AppFlowyClipboard.setData]) with every format intact. Fresh nodes are built on
  /// every call, so one copy can be pasted any number of times.
  Future<bool> pasteRichNodes(List<Map<String, Object>> json) async {
    final nodes = [for (final j in json) Node.fromJson(j)];
    if (nodes.isEmpty) {
      return false;
    }
    if (nodes.length > 1) {
      await pasteMultiLineNodes(nodes);
    } else if (nodes.first.delta != null) {
      await pasteSingleLineNode(nodes.first);
    } else {
      // One block with no text of its own (a table, a divider): it goes in as its own block.
      final selection = await deleteSelectionIfNeeded();
      final node = selection == null ? null : getNodeAtPath(selection.start.path);
      if (node == null) {
        return false;
      }
      final replace =
          node.type == ParagraphBlockKeys.type && node.delta?.isEmpty == true;
      final transaction = this.transaction
        ..insertNode(replace ? node.path : node.path.next, nodes.first);
      if (replace) transaction.deleteNode(node);
      await apply(transaction);
    }
    return true;
  }

  Future<bool> pasteHtml(String html) async {
    final nodes = splitLineBreaks(htmlToDocument(html).root.children.toList());
    // remove the front and back empty line
    while (nodes.isNotEmpty &&
        nodes.first.delta?.isEmpty == true &&
        nodes.first.children.isEmpty) {
      nodes.removeAt(0);
    }
    while (nodes.isNotEmpty &&
        nodes.last.delta?.isEmpty == true &&
        nodes.last.children.isEmpty) {
      nodes.removeLast();
    }
    if (nodes.isEmpty) {
      return false;
    }
    if (nodes.length == 1) {
      await pasteSingleLineNode(nodes.first);
    } else {
      await pasteMultiLineNodes(nodes.toList());
    }
    return true;
  }

  Future<void> pastePlainText(String plainText) async {
    final selectionAttributes = getDeltaAttributesInSelectionStart();
    // TODO remove this deletion after refactoring pasteHtmlIfAvailable below
    final selection = await deleteSelectionIfNeeded();

    if (selection == null) {
      return;
    }

    if (await maybeConvertToUrlOrPhone(plainText)) {
      return;
    }

    final nodes = plainText
        .split(pasteLineBreak)
        .map((paragraph) {
          Delta delta = Delta();
          if (_phoneRegex.hasMatch(paragraph)) {
            delta.insert(paragraph,
                attributes: {AppFlowyRichTextKeys.href: 'tel:$paragraph'});
            return delta;
          }
          // Every address in the paragraph becomes a link, not only the first.
          final spans = findLinkSpans(paragraph);
          if (spans.isEmpty) {
            delta.insert(paragraph, attributes: selectionAttributes);
            return delta;
          }
          var at = 0;
          for (final span in spans) {
            if (span.start > at) {
              delta.insert(paragraph.substring(at, span.start));
            }
            delta.insert(
              paragraph.substring(span.start, span.end),
              attributes: {AppFlowyRichTextKeys.href: span.href},
            );
            at = span.end;
          }
          if (at < paragraph.length) {
            delta.insert(paragraph.substring(at));
          }
          return delta;
        })
        .map((paragraph) => paragraphNode(delta: paragraph))
        .toList();

    if (nodes.isEmpty) {
      return;
    }
    if (nodes.length == 1) {
      await pasteSingleLineNode(nodes.first);
    } else {
      await pasteMultiLineNodes(nodes.toList());
    }
  }

  Future<bool> maybeConvertToUrlOrPhone(String plainText) async {
    final selection = this.selection;
    if (selection == null || !selection.isSingle || selection.isCollapsed) {
      return false;
    }
    // Only a clipboard that is JUST an address (or phone) becomes the link
    // of the selected words; prose that contains one is pasted as text.
    final isPhone = _phoneRegex.hasMatch(plainText);
    final trimmed = plainText.trim();
    final span = isPhone ? null : linkSpanEndingAt(trimmed, trimmed.length);
    final whole = span != null && span.start == 0 && span.end == trimmed.length;
    if (!isPhone && !whole) {
      return false;
    }

    final node = getNodeAtPath(selection.start.path);
    if (node == null) {
      return false;
    }

    final transaction = this.transaction;
    transaction.formatText(node, selection.startIndex, selection.length, {
      AppFlowyRichTextKeys.href: isPhone ? 'tel:$plainText' : span!.href,
    });
    await apply(transaction);
    return true;
  }
}
