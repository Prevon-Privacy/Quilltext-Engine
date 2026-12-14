import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prevon_quilltext_engine/src/editor/editor_component/service/ime/non_delta_input_service.dart';

class _Other with TextInputClient {
  @override
  AutofillScope? get currentAutofillScope => null;
  @override
  TextEditingValue? get currentTextEditingValue => null;
  @override
  void connectionClosed() {}
  @override
  void performAction(TextInputAction action) {}
  @override
  void performPrivateCommand(String action, Map<String, dynamic> data) {}
  @override
  void showAutocorrectionPromptRect(int start, int end) {}
  @override
  void updateEditingValue(TextEditingValue value) {}
  @override
  void updateFloatingCursor(RawFloatingCursorPoint point) {}
  @override
  void insertContent(KeyboardInsertedContent content) {}
  @override
  void didChangeInputControl(
      TextInputControl? oldControl, TextInputControl? newControl) {}
  @override
  void performSelector(String selectorName) {}
  @override
  void showToolbar() {}
  @override
  void insertTextPlaceholder(Size size) {}
  @override
  void removeTextPlaceholder() {}
  @override
  void inputControlAttached() {}
  @override
  void inputControlDetached() {}
}

void main() {
  testWidgets(
      'the same value on a connection the OS dropped attaches the keyboard again',
      (tester) async {
    tester.testTextInput.register();
    final service = NonDeltaTextInputService(
      onInsert: (_) async => true,
      onDelete: (_) async => true,
      onReplace: (_) async => true,
      onNonTextUpdate: (_) async => true,
      onPerformAction: (_) async {},
    );
    const value = TextEditingValue(
      text: 'hello',
      selection: TextSelection.collapsed(offset: 2),
    );
    const config = TextInputConfiguration();
    service.attach(value, config);
    expect(service.attached, isTrue);

    // Screen off: the OS drops the connection (another client taking the input has the same effect on `attached`).
    TextInput.attach(_Other(), config);
    expect(service.attached, isFalse);

    service.attach(value, config);
    expect(service.attached, isTrue,
        reason: 'an equal value must not skip the re-attach');
  });
}
