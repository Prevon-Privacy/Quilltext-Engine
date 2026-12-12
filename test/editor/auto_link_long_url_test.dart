// Store links are long: an Amazon search or sponsored-product link carries base64 query blobs and passes 2000 characters. A cap on the
// word length used to leave them as plain text.
import 'package:flutter_test/flutter_test.dart';
import 'package:prevon_quilltext_engine/prevon_quilltext_engine.dart';

List<String> _linked(String text) =>
    findLinkSpans(text).map((s) => text.substring(s.start, s.end)).toList();

void main() {
  group('bare addresses', () {
    test('www and host.tld/path link, whatever the country domain', () {
      expect(_linked('www.amazon.com/dp/B08N5WRWNW'),
          ['www.amazon.com/dp/B08N5WRWNW']);
      expect(_linked('see amazon.in/dp/B0ABC?tag=x-21&th=1.'),
          ['amazon.in/dp/B0ABC?tag=x-21&th=1']);
      expect(_linked('amzn.to/3xYz9Q'), ['amzn.to/3xYz9Q']);
      expect(_linked('(amazon.it/dp/B0)'), ['amazon.it/dp/B0']);
      expect(findLinkSpans('amazon.in/dp/B0').single.href,
          'https://amazon.in/dp/B0');
    });

    test('words, files, versions, emails and sentences are not links', () {
      for (final t in [
        'amazon.in', // ends in a country domain, no path
        'this.is',
        'notes.txt/x2',
        'build.sh/run',
        'v1.2/3',
        '1.2.3',
        'and/or',
        'foo@amazon.in/x',
        'home.It/was',
        'file.md/',
      ]) {
        expect(_linked(t), isEmpty, reason: t);
      }
    });

    test('unicode, tracking parameters and trailing punctuation', () {
      expect(_linked('https://www.amazon.de/Käse/dp/B0?ref_=ast_sto_dp&psc=1…'),
          ['https://www.amazon.de/Käse/dp/B0?ref_=ast_sto_dp&psc=1']);
      expect(_linked('“https://amzn.eu/d/abc”'), ['https://amzn.eu/d/abc']);
      expect(_linked('Look: https://a.co/d/xyz?!'), ['https://a.co/d/xyz']);
      expect(_linked('https://example.com/a_(b)_(c)).'),
          ['https://example.com/a_(b)_(c)']);
    });
  });

  final blob = 'eyJ2IjoiMSIsImNyaWQiOiIxMjM0In0' * 90; // about 2800 chars
  final long =
      'https://www.amazon.com/s?k=usb+cable&dib=$blob&dib_tag=se&qid=1&sprefix=usb%2Caps%2C100&ref=nb_sb_noss_1';

  test('a link longer than 2048 characters is still a link', () {
    expect(long.length, greaterThan(2048));
    expect(_linked('look: $long'), [long]);
  });

  test('sentence punctuation after a long link is not part of it', () {
    expect(_linked('see $long.'), [long]);
    expect(_linked('($long)'), [long]);
  });

  test('a link followed by CJK punctuation is cut before it', () {
    expect(_linked('https://a.example/dp/B0。'), ['https://a.example/dp/B0']);
    expect(_linked('https://a.example/dp/B0）'), ['https://a.example/dp/B0']);
  });

  test('short Amazon share links', () {
    expect(_linked('https://amzn.eu/d/0abcXYZ'), ['https://amzn.eu/d/0abcXYZ']);
    expect(_linked('a.co/d/xyz'), ['a.co/d/xyz']);
    expect(_linked('https://www.amazon.co.uk/dp/B08N5WRWNW?th=1&psc=1'),
        ['https://www.amazon.co.uk/dp/B08N5WRWNW?th=1&psc=1']);
  });

  test('thirty thousand closing brackets do not cost quadratic time', () {
    final bad = 'https://a.com/x${')' * 30000}';
    final sw = Stopwatch()..start();
    findLinkSpans(bad);
    expect(sw.elapsedMilliseconds, lessThan(2000));
  });
}
