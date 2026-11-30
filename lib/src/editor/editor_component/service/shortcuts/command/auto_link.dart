// PREVON PATCH: the ONE place that decides what in a piece of text is a web
// address, and the one place that turns such a word into a link run.
//
// Typing (`autoLinkOnSpace`, [attachAutoLinkWatcher]), pasting
// (`paste_command.dart`) and the save-time pass (`linkifyDocument`) all ask
// [findLinkSpans] / [linkSpanEndingAt], so they can never disagree about what
// is a link. A word is a link when, after peeling off the brackets and quotes
// around it and the sentence punctuation after it, it is
//   * `http(s)://host[:port][/path|?query|#frag]` or `ftp://...`
//     (host: a dotted name, an IPv4 address, or `localhost`),
//   * `www.host...`, or
//   * a bare `name.tld` whose tld is on the list below (lowercase).
// File names (`notes.txt`, `build.sh`), versions (`v1.2`), `e.g.` and a
// sentence typed without its space (`home.It`) are not links.

import 'dart:async';

import 'package:prevon_quilltext_engine/prevon_quilltext_engine.dart';

/// A web address found in a text: [start]..[end] is the text to turn into a
/// link, [href] the address to store, [tokenEnd] where the whole
/// whitespace-delimited word ended (after any sentence punctuation).
class LinkSpan {
  const LinkSpan(this.start, this.end, this.tokenEnd, this.href);

  final int start;
  final int end;
  final int tokenEnd;
  final String href;
}

// Bare `name.tld` only counts for these (all lowercase). Left out on purpose:
// file extensions (`sh`, `so`, `py`, `md`, `rs`, `pl`) and plain English words
// (`is`, `it`, `in`, `no`, `at`, `be`, `my`, `id`), which would link prose.
const _bareTlds = {
  'com',
  'org',
  'net',
  'io',
  'app',
  'dev',
  'co',
  'ai',
  'edu',
  'gov',
  'me',
  'us',
  'uk',
  'de',
  'fr',
  'ca',
  'au',
  'info',
  'xyz',
  'tech',
  'site',
  'online',
  'store',
  'blog',
  'cloud',
  'privacy',
  'ly',
  'to',
  'tv',
  'eu',
  'nl',
  'jp',
  'ru',
  'es',
  'br',
  'ch',
  'se',
  'dk',
  'fi',
  'nz',
  'za',
  'mx',
  'ar',
  'cn',
  'kr',
  'tw',
  'hk',
  'sg',
  'pt',
  'cz',
  'gr',
  'tr',
  'il',
  'ua',
  'ph',
  'cc',
  'gg',
  'fm',
  'gl',
  'im',
  'li',
  'lt',
  'lu',
  'lv',
  'ee',
  'hu',
  'ro',
  'bg',
  'hr',
  'si',
  'sk',
  'rs',
  'ng',
  'ke',
  'ae',
  'sa',
  'pk',
  'bd',
  'lk',
  'vn',
  'th',
  'cl',
  'pe',
  've',
  'uy',
  'ec',
  'ws',
  'vc',
  'tk',
  'news',
  'link',
  'page',
  'wiki',
  'club',
  'live',
  'shop',
  'work',
  'design',
  'systems',
};

const _openers = '([{<"\'“‘';
const _sentenceEnd = '.,;:!?\'"”’>';
const _closers = {')': '(', ']': '[', '}': '{'};

// Longer "words" are never addresses, and the cap keeps a megabyte of `)`
// from costing quadratic time in the bracket balance below.
const _maxToken = 2048;

final _token = RegExp(r'\S+');
final _scheme = RegExp(r'^(?:https?|ftp)://', caseSensitive: false);
final _hostPart = RegExp(r'^([^/?#:@\s]+)(?::(\d{1,5}))?(?:[/?#]\S*)?$');
final _label =
    RegExp(r'^[\p{L}\p{N}](?:[\p{L}\p{N}-]*[\p{L}\p{N}])?$', unicode: true);
final _anyTld = RegExp(r'^(?:\p{L}{2,}|xn--[a-z0-9-]+)$',
    unicode: true, caseSensitive: false);
final _ipv4 = RegExp(r'^\d{1,3}(?:\.\d{1,3}){3}$');

bool _isSpace(String c) => c.trim().isEmpty;

bool _validName(String host, {required bool anyTld}) {
  final labels = host.split('.');
  if (labels.length < 2 || !labels.every(_label.hasMatch)) return false;
  final tld = labels.last;
  return anyTld ? _anyTld.hasMatch(tld) : _bareTlds.contains(tld);
}

String? _hrefFor(String candidate) {
  final scheme = _scheme.firstMatch(candidate);
  final rest = scheme == null ? candidate : candidate.substring(scheme.end);
  final host = _hostPart.firstMatch(rest)?.group(1);
  if (host == null) return null;
  if (scheme != null) {
    final ok = _validName(host, anyTld: true) ||
        _ipv4.hasMatch(host) ||
        host.toLowerCase() == 'localhost';
    return ok ? candidate : null;
  }
  final www = host.toLowerCase().startsWith('www.');
  return _validName(host, anyTld: www) ? 'https://$candidate' : null;
}

LinkSpan? _spanOfToken(String text, int tokenStart, int tokenEnd) {
  if (tokenEnd - tokenStart > _maxToken) return null;
  var s = tokenStart;
  while (s < tokenEnd && _openers.contains(text[s])) {
    s++;
  }
  var e = tokenEnd;
  while (e > s) {
    final c = text[e - 1];
    if (_sentenceEnd.contains(c)) {
      e--;
    } else if (_closers.containsKey(c)) {
      // A closer that nothing in the address opened belongs to the sentence
      // "(see https://a.com/x)", but "https://a.com/f_(x)" keeps its own.
      final inner = text.substring(s, e);
      final closes = c.allMatches(inner).length;
      final opens = _closers[c]!.allMatches(inner).length;
      if (closes > opens) {
        e--;
      } else {
        break;
      }
    } else {
      break;
    }
  }
  if (e <= s) return null;
  final href = _hrefFor(text.substring(s, e));
  return href == null ? null : LinkSpan(s, e, tokenEnd, href);
}

/// Every web address in [text], in order, never overlapping.
List<LinkSpan> findLinkSpans(String text) {
  final out = <LinkSpan>[];
  for (final m in _token.allMatches(text)) {
    final span = _spanOfToken(text, m.start, m.end);
    if (span != null) out.add(span);
  }
  return out;
}

/// The address in the last word of `text[0, boundary)`, only when that word
/// ends exactly at [boundary] (the caret sits right after it).
LinkSpan? linkSpanEndingAt(String text, int boundary) {
  if (boundary <= 0 || boundary > text.length) return null;
  if (_isSpace(text[boundary - 1])) return null;
  var start = boundary;
  while (start > 0 && !_isSpace(text[start - 1])) {
    start--;
  }
  return _spanOfToken(text, start, boundary);
}

/// Whether anything in [start, end) already is a link of any kind or inline
/// code; those runs are never touched.
bool rangeIsLinkedOrCode(Delta delta, int start, int end) {
  var at = 0;
  for (final op in delta) {
    final opStart = at;
    at += op.length;
    if (at <= start) continue;
    if (opStart >= end) break;
    final attrs = op.attributes;
    if (attrs == null) continue;
    if (attrs[AppFlowyRichTextKeys.href] != null ||
        attrs[AppFlowyRichTextKeys.noteLink] != null ||
        attrs[AppFlowyRichTextKeys.folderLink] != null ||
        attrs[AppFlowyRichTextKeys.appLink] != null ||
        attrs[AppFlowyRichTextKeys.code] == true) {
      return true;
    }
  }
  return false;
}

/// Turns [span] of [node] into a link unless it already is one. True when it
/// changed the document.
bool applyAutoLink(EditorState editorState, Node node, LinkSpan span) {
  final delta = node.delta;
  if (delta == null || node.type == 'code') return false;
  if (span.end > delta.length) return false;
  if (rangeIsLinkedOrCode(delta, span.start, span.end)) return false;
  editorState.apply(
    editorState.transaction
      ..formatText(node, span.start, span.end - span.start, {
        AppFlowyRichTextKeys.href: span.href,
      }),
  );
  return true;
}

/// Links the finished word just before the caret, however the space or the
/// line break that finished it got in (a key press, a phone keyboard that
/// commits "word " in one go, Enter). A word still being typed is left alone.
bool linkWordBeforeCaret(EditorState editorState) {
  final selection = editorState.selection;
  if (selection == null || !selection.isCollapsed) return false;
  var node = editorState.getNodeAtPath(selection.end.path);
  var offset = selection.end.offset;
  if (node?.delta == null) return false;

  if (offset == 0) {
    // Enter at the start of a fresh line: the word ended the line above.
    final path = selection.end.path;
    if (path.isEmpty || path.last == 0) return false;
    node = editorState.getNodeAtPath(
      [...path.sublist(0, path.length - 1), path.last - 1],
    );
    if (node?.delta == null) return false;
    offset = node!.delta!.length;
  } else {
    final text = node!.delta!.toPlainText();
    if (offset > text.length || !_isSpace(text[offset - 1])) return false;
  }

  final text = node!.delta!.toPlainText();
  var end = offset;
  while (end > 0 && _isSpace(text[end - 1])) {
    end--;
  }
  final span = linkSpanEndingAt(text, end);
  if (span == null) return false;
  return applyAutoLink(editorState, node, span);
}

bool _addsText(Transaction transaction) {
  for (final op in transaction.operations) {
    if (op is InsertOperation) return true;
    if (op is UpdateOperation) {
      final now = op.attributes['delta'];
      final was = op.oldAttributes['delta'];
      if (now is List && was is List) {
        if (Delta.fromJson(now).length > Delta.fromJson(was).length) {
          return true;
        }
      }
    }
  }
  return false;
}

/// Watches [editorState]: after anything that adds text (typing, a phone
/// keyboard's commit, a line break) the finished word before the caret is
/// linked. Undo, redo, removing a link and deleting never re-link, so
/// "Remove link" and Undo stick. Cancel the result when the editor goes away.
StreamSubscription<EditorTransactionValue> attachAutoLinkWatcher(
  EditorState editorState,
) {
  return editorState.transactionStream.listen((event) {
    final (time, transaction, options) = event;
    if (time != TransactionTime.after ||
        !options.recordUndo ||
        options.inMemoryUpdate ||
        !_addsText(transaction)) {
      return;
    }
    // The transaction's own selection update has landed by the next microtask.
    scheduleMicrotask(() => linkWordBeforeCaret(editorState));
  });
}
