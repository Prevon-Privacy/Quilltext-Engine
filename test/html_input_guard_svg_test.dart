// F30: <style> inside <svg> is a real element for the parser, so it must count toward depth.
import 'package:flutter_test/flutter_test.dart';
import 'package:prevon_quilltext_engine/src/plugins/html/html_input_guard.dart';

void main() {
  test('svg style nesting is counted, deep input is rejected', () {
    final html = '<svg><style>${'<div>' * 50000}</style></svg>';
    expect(pasteHtmlWithinBudget(html), isFalse);
  });
  test('html style stays raw text', () {
    final html = '<style>${'<div>' * 50000}</style><p>x</p>';
    expect(pasteHtmlWithinBudget(html), isTrue);
  });
  test('normal svg page passes', () {
    expect(pasteHtmlWithinBudget('<div><p>a</p><svg><g/></svg></div>'),
        isTrue);
  });
}
