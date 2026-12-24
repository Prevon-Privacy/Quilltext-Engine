// The editor's sensitive copy per platform: macOS and Windows go through the host's conceal channel once the host has wired its
// settings, a phone's timer never reads or wipes the board, and an overdue copy is wiped when the app comes back.
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:prevon_quilltext_engine/prevon_quilltext_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.prevon.pie/sensitive_clipboard');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  String? board;
  var reads = 0;
  final native = <Map<dynamic, dynamic>>[];

  setUp(() {
    board = null;
    reads = 0;
    native.clear();
    EditorSensitiveClipboard.debugReset();
    EditorSensitiveClipboard.secureEnabledResolver = () => true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      native.add(call.arguments as Map<dynamic, dynamic>);
      return null;
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        board = (call.arguments as Map)['text'] as String?;
      } else if (call.method == 'Clipboard.getData') {
        reads++;
        return board == null ? null : <String, dynamic>{'text': board};
      }
      return null;
    });
  });

  tearDown(() {
    EditorSensitiveClipboard.debugReset();
    EditorSensitiveClipboard.secureEnabledResolver = null;
    messenger.setMockMethodCallHandler(channel, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
  });

  for (final os in ['macos', 'windows']) {
    testWidgets('$os conceals the copy', (tester) async {
      EditorSensitiveClipboard.debugPlatformOverride = os;
      expect(await EditorSensitiveClipboard.copy('secret'), isTrue);
      expect(native.single['text'], 'secret');
      expect(board, isNull, reason: 'no plain write beside the concealed one');
      EditorSensitiveClipboard.cancelTimer();
    });

    testWidgets('$os without the channel falls back to a plain copy',
        (tester) async {
      EditorSensitiveClipboard.debugPlatformOverride = os;
      messenger.setMockMethodCallHandler(
          channel, (call) async => throw MissingPluginException());
      expect(await EditorSensitiveClipboard.copy('secret'), isTrue);
      expect(board, 'secret');
      EditorSensitiveClipboard.cancelTimer();
    });
  }

  testWidgets('a host that wired nothing is never asked for the channel',
      (tester) async {
    EditorSensitiveClipboard.secureEnabledResolver = null;
    EditorSensitiveClipboard.debugPlatformOverride = 'macos';
    await EditorSensitiveClipboard.copy('text');
    expect(native, isEmpty);
    expect(board, 'text');
    EditorSensitiveClipboard.cancelTimer();
  });

  testWidgets('a phone timer never reads or wipes the board', (tester) async {
    EditorSensitiveClipboard.debugPlatformOverride = 'android';
    await EditorSensitiveClipboard.copy('secret',
        timeout: const Duration(seconds: 1));
    board = 'foreign clip';
    await tester.pump(const Duration(seconds: 2));
    expect(reads, 0);
    expect(board, 'foreign clip');
    expect(EditorSensitiveClipboard.lastCopiedText, isNull);
  });

  testWidgets('an overdue copy is wiped on resume, a foreign one is not',
      (tester) async {
    EditorSensitiveClipboard.debugPlatformOverride = 'linux';
    final late = DateTime.now().add(const Duration(minutes: 5));
    await EditorSensitiveClipboard.copy('secret');
    await EditorSensitiveClipboard.clearIfExpired();
    expect(board, 'secret', reason: 'not due yet');
    await EditorSensitiveClipboard.clearIfExpired(now: late);
    expect(board, '');

    await EditorSensitiveClipboard.copy('secret');
    board = 'foreign clip';
    await EditorSensitiveClipboard.clearIfExpired(now: late);
    expect(board, 'foreign clip');
  });

  testWidgets('coming back to the app runs the check', (tester) async {
    EditorSensitiveClipboard.debugPlatformOverride = 'linux';
    // A real, already passed expiry whose timer has not fired (the fake clock of the test does not move).
    await EditorSensitiveClipboard.copy('secret',
        timeout: const Duration(microseconds: 1));
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    expect(board, 'secret');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.idle();
    expect(board, '');
  });
}
