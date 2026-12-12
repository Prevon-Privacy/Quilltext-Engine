// Double and triple tap on a touch screen (the committed smart-word detector, patch 25): finger jitter, slow or far second taps, a hold
// in between, and the word a tap means in CJK, right-to-left and emoji text.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prevon_quilltext_engine/src/editor/util/smart_word_pick.dart';
import 'package:prevon_quilltext_engine/src/service/selection/mobile_selection_gesture.dart';

String _pick(String text, int offset, TextRange raw) {
  final r = smartWordRange(text, offset, raw);
  return text.substring(r.start, r.end);
}

void main() {
  late List<String> got;

  Future<void> pump(WidgetTester tester) async {
    got = [];
    await tester.pumpWidget(MaterialApp(
      home: MobileSelectionGestureDetector(
        onTapUp: (_) => got.add('single'),
        onDoubleTapUp: (_) => got.add('double'),
        onTripleTapUp: (_) => got.add('triple'),
        onLongPressStart: (_) => got.add('hold'),
        child: const SizedBox.expand(),
      ),
    ));
  }

  Future<void> tap(WidgetTester tester, Offset at,
      {Offset drift = Offset.zero, int downMs = 50}) async {
    final g = await tester.startGesture(at);
    await tester.pump(Duration(milliseconds: downMs ~/ 2));
    if (drift != Offset.zero) await g.moveBy(drift);
    await tester.pump(Duration(milliseconds: downMs ~/ 2));
    await g.up();
  }

  group('touch multi-tap', () {
    testWidgets('a finger that drifts a few pixels still double taps',
        (tester) async {
      await pump(tester);
      const at = Offset(100, 200);
      await tap(tester, at, drift: const Offset(5, 4));
      await tester.pump(const Duration(milliseconds: 120));
      await tap(tester, at + const Offset(12, -9), drift: const Offset(-6, 5));
      await tester.pump(const Duration(milliseconds: 600));
      expect(got, ['single', 'double']);
    });

    testWidgets('three quick taps are a triple, a fourth starts over',
        (tester) async {
      await pump(tester);
      const at = Offset(100, 200);
      for (var i = 0; i < 4; i++) {
        await tap(tester, at + Offset(i * 3.0, 0));
        await tester.pump(const Duration(milliseconds: 110));
      }
      await tester.pump(const Duration(milliseconds: 600));
      expect(got, ['single', 'double', 'triple', 'single']);
    });

    testWidgets('a second tap after a pause is a new single tap',
        (tester) async {
      await pump(tester);
      await tap(tester, const Offset(100, 200));
      await tester.pump(const Duration(milliseconds: 700));
      await tap(tester, const Offset(100, 200));
      await tester.pump(const Duration(milliseconds: 600));
      expect(got, ['single', 'single']);
    });

    testWidgets('a tap that slides far is a drag, never a double tap',
        (tester) async {
      await pump(tester);
      await tap(tester, const Offset(100, 200));
      await tester.pump(const Duration(milliseconds: 100));
      await tap(tester, const Offset(100, 200), drift: const Offset(60, 0));
      await tester.pump(const Duration(milliseconds: 600));
      expect(got, ['single']);
    });

    testWidgets('a long press between two taps is not part of a double tap',
        (tester) async {
      await pump(tester);
      await tap(tester, const Offset(100, 200));
      final g = await tester.startGesture(const Offset(100, 200));
      await tester.pump(const Duration(milliseconds: 700));
      await g.up();
      await tester.pump(const Duration(milliseconds: 100));
      await tap(tester, const Offset(100, 200));
      await tester.pump(const Duration(milliseconds: 600));
      expect(got.contains('double'), isFalse);
      expect(got.contains('hold'), isTrue);
    });
  });

  group('the word a tap means (CJK, right-to-left, emoji)', () {
    test('Chinese full-width punctuation is not a word', () {
      expect(_pick('你好，世界', 2, const TextRange(start: 2, end: 3)), '你好');
      expect(_pick('真的吗？好', 3, const TextRange(start: 3, end: 4)), '真的吗');
      expect(_pick('（你好）', 0, const TextRange(start: 0, end: 1)), '你好');
    });

    test('a Japanese 。 and the ideographic space are blanks', () {
      expect(_pick('今日は。　明日', 3, const TextRange(start: 3, end: 4)), '今日は');
      expect(_pick('々々 ok', 1, const TextRange(start: 0, end: 2)), '々々');
    });

    test('Hebrew and Arabic words with their own punctuation', () {
      expect(_pick('שלום, עולם', 4, const TextRange(start: 4, end: 5)), 'שלום');
      expect(
          _pick('مرحبا، عالم', 5, const TextRange(start: 5, end: 6)), 'مرحبا');
      expect(_pick('هل أنت؟ نعم', 6, const TextRange(start: 6, end: 7)), 'أنت');
    });

    test('Spanish ¿ and ¡ and « » are not words', () {
      expect(_pick('¿Qué tal?', 0, const TextRange(start: 0, end: 1)), 'Qué');
      expect(_pick('«hola»', 0, const TextRange(start: 0, end: 1)), 'hola');
    });

    test('× ÷ © and ° are symbols, not word characters', () {
      expect(_pick('5×3', 1, const TextRange(start: 1, end: 2)), '5');
      expect(_pick('6÷3', 1, const TextRange(start: 1, end: 2)), '6');
      expect(_pick('© 2024', 0, const TextRange(start: 0, end: 1)), '2024');
      expect(_pick('20°C', 2, const TextRange(start: 2, end: 3)), '20');
    });

    test('an emoji is selected whole, never half of its pair', () {
      expect(_pick('a 👍 b', 2, const TextRange(start: 2, end: 4)), '👍');
      expect(_pick('hi 👍', 3, const TextRange(start: 3, end: 5)), '👍');
    });
  });
}
