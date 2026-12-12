// The click detector (desktop) counts double and triple clicks by the clock the pointer events carry and by distance, never by a
// Timer: a busy frame cannot lose a double click, and two clicks on different words are two single clicks.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prevon_quilltext_engine/src/service/selection/selection_gesture.dart';

void main() {
  late List<String> got;

  Future<void> pump(WidgetTester tester) async {
    got = [];
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SelectionGestureDetector(
            enablePanImmediate: false,
            onTapDown: (_) => got.add('single'),
            onDoubleTapDown: (_) => got.add('double'),
            onTripleTapDown: (_) => got.add('triple'),
            child: const SizedBox(width: 400, height: 200),
          ),
        ),
      ),
    );
  }

  Future<void> click(WidgetTester tester, Offset at, int atMs) async {
    final g = await tester.createGesture();
    await g.down(at, timeStamp: Duration(milliseconds: atMs));
    await g.up(timeStamp: Duration(milliseconds: atMs + 40));
    await tester.pump();
  }

  testWidgets('two quick clicks on one spot are a double click', (tester) async {
    await pump(tester);
    final c = tester.getCenter(find.byType(SizedBox));
    await click(tester, c, 1000);
    await click(tester, c + const Offset(3, 2), 1180);
    expect(got, ['single', 'double']);
  });

  testWidgets('three quick clicks end in a triple, then start over',
      (tester) async {
    await pump(tester);
    final c = tester.getCenter(find.byType(SizedBox));
    await click(tester, c, 1000);
    await click(tester, c, 1150);
    await click(tester, c, 1300);
    await click(tester, c, 1450);
    expect(got, ['single', 'double', 'triple', 'single']);
  });

  testWidgets('a slow second click is a new single click', (tester) async {
    await pump(tester);
    final c = tester.getCenter(find.byType(SizedBox));
    await click(tester, c, 1000);
    await click(tester, c, 1700);
    expect(got, ['single', 'single']);
  });

  testWidgets('a second click far away is a new single click', (tester) async {
    await pump(tester);
    final c = tester.getCenter(find.byType(SizedBox));
    await click(tester, c, 1000);
    await click(tester, c + const Offset(120, 0), 1150);
    expect(got, ['single', 'single']);
  });
}
