// Save-time URL/phone linkifier. Mirrors what paste_command.dart does on
// paste, but applied at the moment the autosave debouncer flushes —
// so a URL the user TYPES (not pastes) becomes a live link the next time
// the buffer is sealed to disk.
//
// Pairs with `auto_link.dart` (what is a web address: typing, paste and this
// pass all ask it) and the phone regex in `url_phone_regex.dart`. Keep the
// definitions in ONE place; do not duplicate them here.
//
// The same skip rules from `_pasteCommandHandler` apply as
// **inviolable pre-conditions** here:
//
//   1. Already linkified (or inline code) — don't double-attribute.
//   2. Cursor lives INSIDE [matchStart, matchEnd) of the match — the user
//      is still composing that token, do NOT preempt them.
//   3. Terminator rule — a word that ends the paragraph while the cursor
//      sits at its end is still being typed: skip it, so an in-progress URL
//      survives the 3-second autosave flush unharmed.

import 'package:prevon_quilltext_engine/prevon_quilltext_engine.dart';

import 'auto_link.dart';
import 'url_phone_regex.dart';

/// Walks [editorState]'s document, applies the URL/phone linkification
/// transaction to plain-text runs that pass every safety filter, and
/// commits the result through [EditorState.apply] in a single undo group.
///
/// Returns `true` iff any run was linkified — caller can use this as a
/// "did the linkifier change anything" signal for tests and for the
/// "only write scratchpadLastActivityAt if work happened" future hook.
///
/// [recordUndo] false keeps the pass out of the undo stack (the on-open pass:
/// Undo must never be "unlink the addresses I never touched").
///
/// The function deliberately runs as a single `editorState.transaction`
/// + one `apply(...)` call rather than one transaction per match — a
/// burst of N URLs in a buffer becomes one undo step + one rebuild,
/// not N.
///
/// All child nodes of container-style parents (callout, toggle, etc.)
/// are recursed the same way as the document root, so a URL inside a
/// nested child paragraph is linkified identically to one at the top
/// level. Container parents with their own non-text delta (e.g. image
/// nodes) are skipped — `node.delta` is null on those.
Future<bool> linkifyDocument(
  EditorState editorState, {
  bool recordUndo = true,

  /// The links are shown but are not a change the person made: a host must not
  /// save, stamp or sync the note because of them (see [ApplyOptions]).
  bool inMemoryUpdate = false,
}) async {
  final doc = editorState.document;

  // Resolve the cursor's (path, offset-within-block) once for cheap
  // per-match skipping. If selection is null (no focus), nothing can be
  // "in progress" — every match is eligible excluding only the
  // already-linkified check.
  final selection = editorState.selection;
  Node? cursorNode;
  int? cursorOffset;
  if (selection != null) {
    cursorNode = editorState.getNodeAtPath(selection.start.path);
    cursorOffset = selection.start.offset;
  }
  final bool hasCursor = cursorNode != null && cursorOffset != null;

  // Decision matrix for a single match (start, end):
  //
  //   Cursor in (start, end)?  → skip (in-progress).
  //   Already linked / code?   → skip (no-op).
  //   Word ends the paragraph
  //     AND cursor at its end? → skip (mid-typing: the terminator has not
  //                                been typed yet).
  //   else                     → linkify.
  bool shouldLinkifyForMatch(
    Delta nodeDelta,
    Node node,
    int start,
    int end,
    int wordEnd,
  ) {
    final cursorHere =
        hasCursor && identical(node, cursorNode) ? cursorOffset : null;
    if (cursorHere != null && cursorHere > start && cursorHere < end) {
      return false;
    }
    if (rangeIsLinkedOrCode(nodeDelta, start, end)) return false;
    return !(wordEnd == nodeDelta.length && cursorHere == wordEnd);
  }

  final transaction = editorState.transaction;
  bool any = false;

  void visit(Node node) {
    final delta = node.delta;
    if (delta == null || node.type == 'code') {
      // Skip this node's content; recurse into children anyway.
      for (final child in node.children) {
        visit(child);
      }
      return;
    }

    final plain = delta.toPlainText();
    if (plain.isEmpty) {
      for (final child in node.children) {
        visit(child);
      }
      return;
    }

    // ─── Phone branch ──────────────────────────────────────────────
    // Pasted-phone parity: only fire when the WHOLE plain text matches
    // the anchored kPhoneRegex. Substring phone detection is too
    // ambiguous for "in-progress tokens like '1234'" (would catch any
    // 4+ digit run — false positives everywhere).
    if (kPhoneRegex.hasMatch(plain) &&
        shouldLinkifyForMatch(delta, node, 0, plain.length, plain.length)) {
      transaction.formatText(node, 0, plain.length, {
        AppFlowyRichTextKeys.href: 'tel:$plain',
      });
      any = true;
    }

    // ─── URL branch ────────────────────────────────────────────────
    // Every web address in the paragraph (http(s), www., a bare name.tld),
    // found by the shared detector. A span is a whole word, so it is always
    // bounded by whitespace or the paragraph's ends.
    for (final span in findLinkSpans(plain)) {
      if (shouldLinkifyForMatch(
        delta,
        node,
        span.start,
        span.end,
        span.tokenEnd,
      )) {
        transaction.formatText(
          node,
          span.start,
          span.end - span.start,
          {AppFlowyRichTextKeys.href: span.href},
        );
        any = true;
      }
    }

    for (final child in node.children) {
      visit(child);
    }
  }

  for (final node in doc.root.children) {
    visit(node);
  }

  if (any) {
    await editorState.apply(
      transaction,
      options: ApplyOptions(
        recordUndo: recordUndo,
        inMemoryUpdate: inMemoryUpdate,
      ),
    );
  }
  return any;
}
