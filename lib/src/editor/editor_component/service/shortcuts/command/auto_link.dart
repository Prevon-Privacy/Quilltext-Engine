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
//   * a bare `name.tld` whose tld is on the list below (any letter case; the
//     word-like country tlds `in it id no at be my is nu` only with a path,
//     kept conservative on purpose: `ok.it/was` is an address, `ok.it` is not).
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
// Sentence punctuation after an address, Latin and CJK (a Chinese or Japanese sentence has no space after the link).
const _sentenceEnd = '.,;:!?\'"”’>…。，、；：！？」』】》〉）';
const _closers = {')': '(', ']': '[', '}': '{'};

// Longer "words" are never addresses. Real ones run long: a store's share or
// search link (Amazon's sponsored and search links carry base64 query blobs)
// easily passes 2000 characters, and browsers allow far more. The bracket
// balance below is linear, so a big cap costs nothing.
const _maxToken = 32768;

final _token = RegExp(r'\S+');
final _scheme = RegExp(r'^(?:https?|ftp)://', caseSensitive: false);
// Country domains that are also common words or short names. Alone (`amazon.in`) they stay prose, but with a path after the host
// (`amazon.in/dp/B0...`, `amzn.in/d/x`) a word and a slash is an address. File extensions (`sh`, `py`, `md`, `rs`, `so`, `pl`) never.
const _pathTlds = {'in', 'it', 'id', 'no', 'at', 'be', 'my', 'is', 'nu'};
final _hostPart = RegExp(r'^([^/?#:@\s]+)(?::(\d{1,5}))?(?:[/?#]\S*)?$');
final _label =
    RegExp(r'^[\p{L}\p{N}](?:[\p{L}\p{N}-]*[\p{L}\p{N}])?$', unicode: true);
final _anyTld = RegExp(r'^(?:\p{L}{2,}|xn--[a-z0-9-]+)$',
    unicode: true, caseSensitive: false);
final _ipv4 = RegExp(r'^\d{1,3}(?:\.\d{1,3}){3}$');

bool _isSpace(String c) => c.trim().isEmpty;

bool _validName(String host, {required bool anyTld, bool hasPath = false}) {
  final labels = host.split('.');
  if (labels.length < 2 || !labels.every(_label.hasMatch)) return false;
  final tld = labels.last;
  if (anyTld) return _anyTld.hasMatch(tld);
  // Hosts are case-insensitive: every list check uses the lowercase tld
  // (`Example.Com`, `Amazon.COM/dp/x`). One shape stays prose: a Capitalised
  // WORD-LIKE tld (`home.It/was`) is a sentence typed without its space.
  final lower = tld.toLowerCase();
  if (_bareTlds.contains(lower)) return true;
  final capitalised = tld.length > 1 &&
      tld != lower &&
      tld.substring(1) == lower.substring(1);
  return hasPath && !capitalised && _pathTlds.contains(lower);
}

/// A `/` right after the host with something after it: `host.tld/x`.
final _hostThenPath = RegExp(r'^[^/?#\s]+/[^\s/]');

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
  final named = _validName(host,
      anyTld: www, hasPath: _hostThenPath.hasMatch(rest));
  return named ? 'https://$candidate' : null;
}

LinkSpan? _spanOfToken(String text, int tokenStart, int tokenEnd) {
  if (tokenEnd - tokenStart > _maxToken) return null;
  var s = tokenStart;
  while (s < tokenEnd && _openers.contains(text[s])) {
    s++;
  }
  // CJK text has no space around an address: `訪問www.a.com，然後`. An address
  // that starts right after CJK letters starts at its own scheme or `www.`, and
  // an address never runs on into CJK punctuation or an ideograph run in its
  // path (`https://a.com/x，然後`).
  final start = _addressStartAfterCjk(text, s, tokenEnd);
  if (start != null) s = start;
  final limit = _cjkCut(text, s, tokenEnd);
  final fullEnd = tokenEnd;
  tokenEnd = limit;
  // Brackets in the candidate, counted ONCE and kept up to date as the tail is
  // peeled (a megabyte of `)` must not cost quadratic time).
  final balance = <String, int>{};
  for (var i = s; i < tokenEnd; i++) {
    final ch = text[i];
    if (_closers.containsKey(ch) || _closers.containsValue(ch)) {
      balance[ch] = (balance[ch] ?? 0) + 1;
    }
  }
  var e = tokenEnd;
  while (e > s) {
    final c = text[e - 1];
    if (_sentenceEnd.contains(c)) {
      e--;
    } else if (_closers.containsKey(c)) {
      // A closer that nothing in the address opened belongs to the sentence
      // "(see https://a.com/x)", but "https://a.com/f_(x)" keeps its own.
      final closes = balance[c] ?? 0;
      final opens = balance[_closers[c]!] ?? 0;
      if (closes > opens) {
        balance[c] = closes - 1;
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
  return href == null ? null : LinkSpan(s, e, fullEnd, href);
}

bool _isCjkLetter(int u) =>
    (u >= 0x3040 && u <= 0x30FF) ||
    (u >= 0x3400 && u <= 0x4DBF) ||
    (u >= 0x4E00 && u <= 0x9FFF) ||
    (u >= 0xAC00 && u <= 0xD7AF) ||
    (u >= 0xF900 && u <= 0xFAFF);

bool _isCjkPunct(int u) =>
    u == 0x2026 ||
    (u >= 0x3001 && u <= 0x303F && !(u >= 0x3005 && u <= 0x3007)) ||
    (u >= 0xFF01 && u <= 0xFF0F) ||
    (u >= 0xFF1A && u <= 0xFF20) ||
    (u >= 0xFF3B && u <= 0xFF40) ||
    (u >= 0xFF5B && u <= 0xFF65);

final _addressHead = RegExp(r'(?:https?|ftp)://|www\.', caseSensitive: false);

/// Where an address begins when CJK letters run straight into it, else null.
int? _addressStartAfterCjk(String text, int s, int end) {
  if (s >= end || _isCjkLetter(text.codeUnitAt(s)) == false) return null;
  for (final m in _addressHead.allMatches(text.substring(s, end))) {
    final at = s + m.start;
    if (at > s && _isCjkLetter(text.codeUnitAt(at - 1))) return at;
  }
  return null;
}

/// Where the address ends at the latest: the first CJK punctuation, or the
/// first CJK letter once the path, query or fragment has begun (a host may be
/// an internationalised name, a path never carries bare ideographs).
int _cjkCut(String text, int s, int end) {
  var inPath = false;
  var from = s;
  final scheme = _scheme.firstMatch(text.substring(s, end));
  if (scheme != null) from += scheme.end;
  for (var i = from; i < end; i++) {
    final u = text.codeUnitAt(i);
    if (_isCjkPunct(u)) return i;
    if (u == 0x2F || u == 0x3F || u == 0x23) inPath = true;
    if (inPath && _isCjkLetter(u)) return i;
  }
  return end;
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
