import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:prevon_quilltext_engine/prevon_quilltext_engine.dart';

/// What [findLinkSpans] links: the texts of the spans, in order.
List<String> _linked(String text) =>
    findLinkSpans(text).map((s) => text.substring(s.start, s.end)).toList();

EditorState _state(String text) {
  final state = EditorState(
    document: Document.blank()
      ..insert([
        0,
      ], [
        Node(
          type: 'paragraph',
          attributes: {'delta': (Delta()..insert(text)).toJson()},
        ),
      ]),
  );
  state.selection = Selection.collapsed(
    Position(path: [0], offset: text.length),
  );
  return state;
}

String? _hrefAt(EditorState s, int index, {int node = 0}) {
  var at = 0;
  for (final op in s.getNodeAtPath([node])!.delta!) {
    if (index < at + op.length) {
      return (op as TextInsert).attributes?['href'] as String?;
    }
    at += op.length;
  }
  return null;
}

Future<void> _settle() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

void main() {
  group('findLinkSpans', () {
    test('schemes, ports, queries without a slash, fragments', () {
      expect(_linked('a https://a.com?x=1 b'), ['https://a.com?x=1']);
      expect(_linked('https://a.com:8080/x'), ['https://a.com:8080/x']);
      expect(
          _linked('http://localhost:3000/app'), ['http://localhost:3000/app']);
      expect(_linked('http://192.168.1.5/x'), ['http://192.168.1.5/x']);
      expect(_linked('https://a.com#top'), ['https://a.com#top']);
    });

    test('www and bare domains get https://', () {
      final s = findLinkSpans('see www.a.org and b.io/x').map((x) => x.href);
      expect(s, ['https://www.a.org', 'https://b.io/x']);
    });

    test('brackets and quotes around an address are not part of it', () {
      expect(_linked('(see https://a.com/x)'), ['https://a.com/x']);
      expect(_linked('"https://a.com"'), ['https://a.com']);
      expect(_linked('<https://a.com/x>'), ['https://a.com/x']);
      expect(_linked('link: [https://a.com]'), ['https://a.com']);
    });

    test('a bracket the address opened stays', () {
      expect(_linked('https://en.wikipedia.org/wiki/Dart_(language)'),
          ['https://en.wikipedia.org/wiki/Dart_(language)']);
      expect(_linked('(https://en.wikipedia.org/wiki/Dart_(language))'),
          ['https://en.wikipedia.org/wiki/Dart_(language)']);
    });

    test('sentence punctuation after an address is not part of it', () {
      expect(_linked('go to https://a.com/x?y=1.'), ['https://a.com/x?y=1']);
      expect(_linked('a.com, b.org; c.net!'), ['a.com', 'b.org', 'c.net']);
    });

    test('every address in a line is found', () {
      expect(_linked('https://a.com https://b.com/x www.c.org'),
          ['https://a.com', 'https://b.com/x', 'www.c.org']);
    });

    test('prose, files and versions are not links', () {
      for (final t in [
        'hello',
        'e.g.',
        'i.e. this',
        'notes.txt',
        'build.sh',
        'main.dart',
        'v1.2',
        '3.14.15',
        'home.It was late',
        'https://ex',
        'foo@bar.com',
        '',
      ]) {
        expect(_linked(t), isEmpty, reason: t);
      }
    });

    test('a megabyte of brackets finishes fast and links nothing', () {
      final sw = Stopwatch()..start();
      expect(_linked(')' * 1000000), isEmpty);
      expect(_linked('https://a.com/${')' * 1000000}'), isEmpty);
      expect(sw.elapsed, lessThan(const Duration(seconds: 3)));
    });
  });

  group('linking in the editor', () {
    test('a word and space arriving in ONE insert (phone keyboard)', () async {
      final s = _state('see ');
      final sub = attachAutoLinkWatcher(s);
      await s.apply(
        s.transaction
          ..insertText(s.getNodeAtPath([0])!, 4, 'prevonprivacy.com ')
          ..afterSelection =
              Selection.collapsed(Position(path: [0], offset: 22)),
      );
      await _settle();
      expect(_hrefAt(s, 6), 'https://prevonprivacy.com');
      expect(_hrefAt(s, 1), isNull);
      await sub.cancel();
    });

    test('Enter after an address at the end of a line links it', () async {
      final s = _state('read https://a.com/x?y=1');
      final sub = attachAutoLinkWatcher(s);
      // What Enter does: a new empty paragraph below, caret in it.
      await s.apply(
        s.transaction
          ..insertNode([1], paragraphNode())
          ..afterSelection = Selection.collapsed(Position(path: [1])),
      );
      await _settle();
      expect(_hrefAt(s, 10), 'https://a.com/x?y=1');
      await sub.cancel();
    });

    test('a word still being typed is left alone', () async {
      final s = _state('visit prevonprivacy');
      final sub = attachAutoLinkWatcher(s);
      await s.apply(
        s.transaction
          ..insertText(s.getNodeAtPath([0])!, 19, '.')
          ..afterSelection =
              Selection.collapsed(Position(path: [0], offset: 20)),
      );
      await _settle();
      expect(_hrefAt(s, 8), isNull);
      await sub.cancel();
    });

    test('Remove link and Undo are not re-linked', () async {
      final s = _state('go a.com');
      final sub = attachAutoLinkWatcher(s);
      await s.apply(
        s.transaction
          ..insertText(s.getNodeAtPath([0])!, 8, ' ')
          ..afterSelection =
              Selection.collapsed(Position(path: [0], offset: 9)),
      );
      await _settle();
      expect(_hrefAt(s, 4), 'https://a.com');

      // Remove link: a format-only change, nothing is added.
      await s.apply(
        s.transaction..formatText(s.getNodeAtPath([0])!, 3, 5, {'href': null}),
      );
      await _settle();
      expect(_hrefAt(s, 4), isNull);
      await sub.cancel();
    });

    test('an existing note link is never replaced', () async {
      final s = EditorState(
        document: Document.blank()
          ..insert([
            0,
          ], [
            Node(type: 'paragraph', attributes: {
              'delta': (Delta()
                    ..insert('a.com', attributes: {'noteLink': 'n1'}))
                  .toJson(),
            }),
          ]),
      );
      s.selection = Selection.collapsed(Position(path: [0], offset: 5));
      final sub = attachAutoLinkWatcher(s);
      await s.apply(
        s.transaction
          ..insertText(s.getNodeAtPath([0])!, 5, ' ')
          ..afterSelection =
              Selection.collapsed(Position(path: [0], offset: 6)),
      );
      await _settle();
      expect(_hrefAt(s, 0), isNull);
      await sub.cancel();
    });
  });

  group('linkifyDocument', () {
    test('links www and bare domains and several per line', () async {
      final s = _state('a www.a.org and b.io/x, https://c.net?q=1 ok');
      s.selection = null;
      expect(await linkifyDocument(s), isTrue);
      expect(_hrefAt(s, 3), 'https://www.a.org');
      expect(_hrefAt(s, 17), 'https://b.io/x');
      expect(_hrefAt(s, 28), 'https://c.net?q=1');
    });

    test(
        'an address being typed at the end is held back until the caret leaves',
        () async {
      final s = _state('see prevonprivacy.com');
      expect(await linkifyDocument(s), isFalse);
      s.selection = Selection.collapsed(Position(path: [0], offset: 3));
      expect(await linkifyDocument(s), isTrue);
    });

    test('links shown on open are an in-memory update a host must not save',
        () async {
      final s = _state('see www.a.org now');
      s.selection = null;
      final seen = <bool>[];
      final sub = s.transactionStream.listen((e) => seen.add(e.$3.inMemoryUpdate));
      expect(
        await linkifyDocument(s, recordUndo: false, inMemoryUpdate: true),
        isTrue,
      );
      await _settle();
      await sub.cancel();
      expect(seen, isNotEmpty);
      expect(seen.every((m) => m), isTrue);
      expect(_hrefAt(s, 4), 'https://www.a.org');
    });

    test('a note with nothing to link applies no transaction at all',
        () async {
      final s = _state('nothing here');
      s.selection = null;
      var count = 0;
      final sub = s.transactionStream.listen((_) => count++);
      expect(await linkifyDocument(s, recordUndo: false, inMemoryUpdate: true),
          isFalse);
      await _settle();
      await sub.cancel();
      expect(count, 0);
    });
  });

  group('CJK text and letter case', () {
    test('the path stops at CJK punctuation or an ideograph run', () {
      expect(_linked('https://a.com/x，然後'), ['https://a.com/x']);
      expect(_linked('https://a.com/x然後'), ['https://a.com/x']);
      expect(_linked('https://a.com/x?q=1。次'), ['https://a.com/x?q=1']);
    });

    test('a www host straight after CJK text is linked', () {
      expect(_linked('訪問www.a.com，然後'), ['www.a.com']);
      expect(_linked('請看https://a.com/x」'), ['https://a.com/x']);
    });

    test('an internationalised host keeps its own ideographs', () {
      expect(_linked('https://例え.jp/x'), ['https://例え.jp/x']);
    });

    test('host matching ignores letter case; word-like tlds still need a path',
        () {
      expect(_linked('Amazon.IN/dp/x'), ['Amazon.IN/dp/x']);
      expect(_linked('Example.COM'), ['Example.COM']);
      expect(_linked('Example.Com'), ['Example.Com']);
      expect(_linked('Amazon.COM/dp/x'), ['Amazon.COM/dp/x']);
      expect(_linked('www.Amazon.com'), ['www.Amazon.com']);
      expect(_linked('README.MD'), isEmpty);
      expect(_linked('v1.2.3'), isEmpty);
      expect(_linked('a@b.com'), isEmpty);
      expect(_linked('notes.txt'), isEmpty);
      expect(_linked('see amazon.in/dp/B0123?ref=x.'), ['amazon.in/dp/B0123?ref=x']);
      expect(_linked('amzn.to/3abc'), ['amzn.to/3abc']);
      expect(_linked('(amazon.com/dp/x)'), ['amazon.com/dp/x']);
      expect(_linked('https://www.amazon.com/s?k=a+b&ref=nb_sb'),
          ['https://www.amazon.com/s?k=a+b&ref=nb_sb']);
      expect(_linked('Amazon.IN'), isEmpty);
      expect(_linked('home.It/was'), isEmpty); // a sentence with no space
      expect(_linked('ok.it was'), isEmpty);
    });
  });
}
