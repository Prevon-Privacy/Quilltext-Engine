// Copy from one note and paste into another keeps every format: the editor's own rich copy travels beside the plain text, and is
// trusted only while the system clipboard still holds that very text.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prevon_quilltext_engine/prevon_quilltext_engine.dart';

String? _board;

void _mockBoard() {
  _board = null;
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, (call) async {
    switch (call.method) {
      case 'Clipboard.setData':
        _board = (call.arguments as Map)['text'] as String?;
        return null;
      case 'Clipboard.getData':
        return _board == null ? null : <String, dynamic>{'text': _board};
      case 'Clipboard.hasStrings':
        return <String, dynamic>{'value': _board != null};
    }
    return null;
  });
}

Future<EditorState> _pump(WidgetTester tester, List<Node> start) async {
  final state = EditorState(document: Document.blank()..insert([0], start));
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: AppFlowyEditor(
          editorState: state,
          editorStyle: EditorStyle.desktop(),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return state;
}

Node _styled() => Node(
      type: ParagraphBlockKeys.type,
      attributes: {
        blockComponentDelta: (Delta()
              ..insert('plain ')
              ..insert('bold', attributes: {'bold': true})
              ..insert(' ')
              ..insert('link', attributes: {'href': 'https://a.example/x'}))
            .toJson(),
      },
    );

List<Map<String, Object?>> _runs(Node n) => [
      for (final op in n.delta!)
        {
          'text': (op as TextInsert).text,
          'attrs': op.attributes,
        },
    ];

void main() {
  setUp(() {
    _mockBoard();
    // Zero means never auto-clear: no 60 s timer outlives a test. The wipe
    // itself is still tested through clearIfOurs.
    EditorSensitiveClipboard.autoClearDelayResolver = () => Duration.zero;
  });
  tearDown(() {
    EditorSensitiveClipboard.autoClearDelayResolver = null;
    EditorSensitiveClipboard.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  testWidgets('copy then paste into another note keeps bold and links',
      (tester) async {
    final from = await _pump(tester, [_styled()]);
    from.selection = Selection(
      start: Position(path: [0]),
      end: Position(path: [0], offset: 'plain bold link'.length),
    );
    copyCommand.handler(from);
    await tester.pumpAndSettle();
    expect(_board, 'plain bold link');

    final to = await _pump(tester, [paragraphNode(text: 'x')]);
    to.selection = Selection.collapsed(Position(path: [0], offset: 1));
    pasteCommand.handler(to);
    await tester.pumpAndSettle();

    final pasted = to.document.root.children.first;
    expect(pasted.delta!.toPlainText(), 'xplain bold link');
    final attrs = {
      for (final r in _runs(pasted)) r['text']: r['attrs'],
    };
    expect(attrs['bold'], containsPair('bold', true));
    expect(attrs['link'], containsPair('href', 'https://a.example/x'));
  });

  testWidgets('a block type survives a multi-block copy', (tester) async {
    final from = await _pump(tester, [
      headingNode(level: 2, text: 'Title'),
      todoListNode(checked: true, text: 'done thing'),
    ]);
    from.selection = Selection(
      start: Position(path: [0]),
      end: Position(path: [1], offset: 'done thing'.length),
    );
    copyCommand.handler(from);
    await tester.pumpAndSettle();

    final to = await _pump(tester, [paragraphNode(text: '')]);
    to.selection = Selection.collapsed(Position(path: [0]));
    pasteCommand.handler(to);
    await tester.pumpAndSettle();

    final types = to.document.root.children.map((n) => n.type).toList();
    expect(types, [HeadingBlockKeys.type, TodoListBlockKeys.type]);
    expect(to.document.root.children[1].attributes[TodoListBlockKeys.checked],
        true);
  });

  testWidgets('text copied elsewhere pastes as plain text, never the old rich copy',
      (tester) async {
    final from = await _pump(tester, [_styled()]);
    from.selection = Selection(
      start: Position(path: [0]),
      end: Position(path: [0], offset: 4),
    );
    copyCommand.handler(from);
    await tester.pumpAndSettle();

    _board = 'something else'; // another app copied after us
    final to = await _pump(tester, [paragraphNode(text: '')]);
    to.selection = Selection.collapsed(Position(path: [0]));
    pasteCommand.handler(to);
    await tester.pumpAndSettle();

    expect(to.document.root.children.first.delta!.toPlainText(),
        'something else');
    expect(AppFlowyClipboard.lastText, 'plai');
  });

  testWidgets('a clipboard wipe retires the rich copy with the text',
      (tester) async {
    final from = await _pump(tester, [_styled()]);
    from.selection = Selection(
      start: Position(path: [0]),
      end: Position(path: [0], offset: 4),
    );
    copyCommand.handler(from);
    await tester.pumpAndSettle();
    await EditorSensitiveClipboard.clearIfOurs();

    // Gone from memory at the wipe itself, not only hidden at the next read.
    expect(AppFlowyClipboard.hasRichCopy, isFalse);
    final data = await AppFlowyClipboard.getData();
    expect(data.richNodes, isNull);
  });

  testWidgets('the same text copied elsewhere later never revives an older rich copy',
      (tester) async {
    final from = await _pump(tester, [_styled()]);
    from.selection = Selection(
      start: Position(path: [0]),
      end: Position(path: [0], offset: 4),
    );
    copyCommand.handler(from);
    await tester.pumpAndSettle();
    expect(AppFlowyClipboard.hasRichCopy, isTrue);

    await EditorSensitiveClipboard.clear(); // the auto-clear or a lock
    _board = 'plai'; // another app copies the very same words afterwards
    final data = await AppFlowyClipboard.getData();
    expect(data.text, 'plai');
    expect(data.richNodes, isNull);
  });

  testWidgets('one copy pastes twice', (tester) async {
    final from = await _pump(tester, [_styled()]);
    from.selection = Selection(
      start: Position(path: [0]),
      end: Position(path: [0], offset: 10),
    );
    copyCommand.handler(from);
    await tester.pumpAndSettle();

    final to = await _pump(tester, [paragraphNode(text: '')]);
    to.selection = Selection.collapsed(Position(path: [0]));
    pasteCommand.handler(to);
    await tester.pumpAndSettle();
    to.selection = Selection.collapsed(Position(path: [0], offset: 10));
    pasteCommand.handler(to);
    await tester.pumpAndSettle();
    expect(to.document.root.children.first.delta!.toPlainText(),
        'plain boldplain bold');
  });
}
