import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prevon_quilltext_engine/prevon_quilltext_engine.dart';

Future<void> _pump(WidgetTester tester, Node divider) async {
  final state = EditorState(
    document: Document.blank()..insert([0], [paragraphNode(text: 'a'), divider]),
  );
  final builders = buildStandardBlockComponentBuilderMap();
  builders[DividerBlockKeys.type] = DividerBlockComponentBuilder(
    lineColor: Colors.grey,
    namedColor: (name) => name == 'red' ? Colors.red : null,
  );
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: AppFlowyEditor(
        editorState: state,
        blockComponentBuilders: builders,
        editorStyle: EditorStyle.desktop(),
      ),
    ),
  ));
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  testWidgets('a divider with a colour name draws in that colour',
      (tester) async {
    await _pump(
        tester, Node(type: DividerBlockKeys.type, attributes: {'color': 'red'}));
    expect(tester.widget<Divider>(find.byType(Divider)).color, Colors.red);
  });

  testWidgets('a divider without one, or with an unknown name, keeps the theme line',
      (tester) async {
    await _pump(tester, dividerNode());
    expect(tester.widget<Divider>(find.byType(Divider)).color, Colors.grey);
    await _pump(tester,
        Node(type: DividerBlockKeys.type, attributes: {'color': 'nope'}));
    expect(tester.widget<Divider>(find.byType(Divider)).color, Colors.grey);
  });
}
