// Regrouping moves keep block ids (fold into a collapsible, convert to paragraph), and a block data key or a delta attribute this build
// does not know survives load, edit and save (a newer build's key must not be lost by an older one;
// docs/design/block-ids-spec-2026-11-05.md).
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prevon_quilltext_engine/prevon_quilltext_engine.dart';

EditorState _state(List<Node> nodes) {
  final state = EditorState(document: Document.blank()..insert([0], nodes))
    ..disableSealTimer = true;
  return state;
}

void main() {
  test('folding lines into a collapsible keeps every id', () {
    final state = _state([
      paragraphNode(text: 'Heading'),
      paragraphNode(text: 'one', children: [paragraphNode(text: 'kid')]),
      paragraphNode(text: 'two'),
    ]);
    final ids = state.document.root.children.map((n) => n.id).toList();
    final kidId = state.getNodeAtPath([1, 0])!.id;
    final done = wrapSelectionInCollapsible(
      state,
      Selection(
        start: Position(path: [0], offset: 1),
        end: Position(path: [2], offset: 1),
      ),
    );
    expect(done, isTrue);
    final block = state.getNodeAtPath([0])!;
    expect(block.id, ids[0], reason: 'the title is the first line, regrouped');
    expect(block.children.map((c) => c.id), [ids[1], ids[2]]);
    expect(block.children.first.children.single.id, kidId);
  });

  test('convert to paragraph keeps the block id and its children ids', () {
    final state = _state([
      bulletedListNode(text: 'item', children: [paragraphNode(text: 'kid')]),
    ]);
    final id = state.getNodeAtPath([0])!.id;
    final kidId = state.getNodeAtPath([0, 0])!.id;
    state.selection = Selection.collapsed(Position(path: [0], offset: 0));
    expect(convertToParagraphCommand.execute(state), KeyEventResult.handled);
    final node = state.getNodeAtPath([0])!;
    expect(node.type, ParagraphBlockKeys.type);
    expect(node.id, id);
    expect(node.children.single.id, kidId);
  });

  test('an unknown block type with data and children loads and saves unchanged',
      () {
    final stored = {
      'document': {
        'type': 'page',
        'children': [
          {
            'type': 'futureblock',
            'id': 'cccccccccccc',
            'data': {'x': 1, 'nested': {'k': [1, 2]}},
            'children': [
              {
                'type': 'paragraph',
                'id': 'dddddddddddd',
                'data': {'delta': [{'insert': 'in'}]},
              },
            ],
          },
        ],
      },
      'v': 2,
    };
    final doc = Document.fromJson(
        jsonDecode(jsonEncode(stored)) as Map<String, dynamic>);
    // Same content (the writer puts `children` before `data`; key order is not content).
    expect(jsonDecode(jsonEncode(doc.toJson(withIds: true))), stored);
    // And a second round gives the same bytes as the first.
    final once = jsonEncode(doc.toJson(withIds: true));
    expect(jsonEncode(Document.fromJson(jsonDecode(once) as Map<String, dynamic>).toJson(withIds: true)), once);
  });

  test('unknown block data keys and delta attributes survive load and save',
      () {
    final stored = {
      'document': {
        'type': 'page',
        'children': [
          {
            'type': 'paragraph',
            'id': 'aaaaaaaaaaaa',
            'data': {
              'keptFrom': {'note': 'n1', 'block': 'bbbbbbbbbbbb', 'n': 3},
              'futureFlag': true,
              'delta': [
                {'insert': 'plain '},
                {
                  'insert': 'marked',
                  'attributes': {
                    'bold': true,
                    'futureMark': {'k': 'v'},
                  },
                },
              ],
            },
          },
        ],
      },
    };
    final doc = Document.fromJson(
        jsonDecode(jsonEncode(stored)) as Map<String, dynamic>);
    final state = EditorState(document: doc)..disableSealTimer = true;

    // An edit in the same block (typing at the start) and in another one.
    final tr = state.transaction..insertText(state.getNodeAtPath([0])!, 0, 'X');
    state.apply(tr);

    final saved = jsonDecode(jsonEncode(state.document.toJson(withIds: true)))
        as Map<String, dynamic>;
    final block = (saved['document'] as Map)['children'].first as Map;
    expect(block['id'], 'aaaaaaaaaaaa');
    final data = block['data'] as Map;
    expect(data['keptFrom'], {'note': 'n1', 'block': 'bbbbbbbbbbbb', 'n': 3});
    expect(data['futureFlag'], true);
    final delta = data['delta'] as List;
    expect(delta.map((o) => o['insert']).join(), 'Xplain marked');
    final marked = delta.firstWhere((o) => o['insert'] == 'marked') as Map;
    expect(marked['attributes'], {
      'bold': true,
      'futureMark': {'k': 'v'},
    });
  });
}
