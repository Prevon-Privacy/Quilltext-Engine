// Apple keyboards report ONE Return twice: iOS sends performAction(newline) and
// then a "\n" delta, macOS the delta and then the action. Both reach the open
// `/` menu before it is gone; only one pick may happen.

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prevon_quilltext_engine/prevon_quilltext_engine.dart';

Future<void> _returnKey(WidgetTester tester, TargetPlatform platform) async {
  final finder = find.byType(SelectionMenuWidget);
  final menu = tester.state(finder) as AppFlowyKeyboardServiceInterceptor;
  final state = tester.widget<SelectionMenuWidget>(finder).editorState;
  Future<bool> delta() => menu.interceptInsert(
        const TextEditingDeltaInsertion(
          oldText: '/',
          textInserted: '\n',
          insertionOffset: 1,
          selection: TextSelection.collapsed(offset: 2),
          composing: TextRange.empty,
        ),
        state,
        const [],
      );
  Future<bool> action() =>
      menu.interceptPerformAction(TextInputAction.newline, state);
  final both =
      platform == TargetPlatform.iOS ? [action, delta] : [delta, action];
  for (final send in both) {
    expect(await send(), isTrue, reason: 'the menu owns this Return');
  }
}

void main() {
  for (final platform in [TargetPlatform.iOS, TargetPlatform.macOS]) {
    testWidgets('$platform: every / command survives a doubled Return',
        (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      final failures = <String>[];
      try {
        // The image row opens the system file picker (none in a test); it goes
        // through the same single pick.
        final items = standardSelectionMenuItems
            .where((i) => !identical(i, imageSelectionMenuItem));
        for (final item in items) {
          // One row only, so it is the highlighted one.
          final command = customSlashCommand([item]);
          final state = EditorState(
            document: Document.blank()..insert([0], [paragraphNode()]),
          );
          await tester.pumpWidget(
            MaterialApp(
              key: UniqueKey(),
              home: Scaffold(
                body: AppFlowyEditor(
                  editorState: state,
                  characterShortcutEvents: [command],
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          state.selection = Selection.collapsed(Position(path: [0]));
          await tester.pumpAndSettle();
          await command.handler(state);
          await tester.pumpAndSettle();

          await _returnKey(tester, platform);
          await tester.pumpAndSettle(const Duration(milliseconds: 100));

          final error = tester.takeException();
          final text = state.document.root.children
              .map((n) => n.delta?.toPlainText() ?? '')
              .join('|');
          // One Return, so at most one block was inserted.
          final blocks = state.document.root.children
              .where((n) => n.type != ParagraphBlockKeys.type)
              .length;
          if (error != null || text.contains('/') || blocks > 1) {
            failures.add('${item.name}: $error "$text" blocks=$blocks');
          }
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle(const Duration(seconds: 1));
        }
        expect(failures, isEmpty);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }
}
