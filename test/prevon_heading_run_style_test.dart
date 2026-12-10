import 'package:prevon_quilltext_engine/prevon_quilltext_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A heading's block style must not wipe the color the person picked.
void main() {
  testWidgets('a colored run keeps its color inside a heading', (tester) async {
    final document = Document.blank()
      ..insert(
        [0],
        [
          headingNode(
            level: 1,
            delta: Delta()
              ..insert('red', attributes: {'font_color': '0xffff0000'})
              ..insert('plain'),
          ),
        ],
      );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppFlowyEditor(
            editorState: EditorState(document: document),
            blockComponentBuilders: {
              ...standardBlockComponentBuilderMap,
              HeadingBlockKeys.type: HeadingBlockComponentBuilder(
                textStyleBuilder: (_) =>
                    const TextStyle(color: Color(0xff000000), fontSize: 30),
              ),
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final colors = <String, Color?>{};
    for (final text in tester.widgetList<RichText>(find.byType(RichText))) {
      text.text.visitChildren((span) {
        if (span is TextSpan && span.text != null) {
          colors[span.text!] = span.style?.color;
        }
        return true;
      });
    }
    expect(colors['red'], const Color(0xffff0000));
    expect(colors['plain'], const Color(0xff000000));
  });
}
