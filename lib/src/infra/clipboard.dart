import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/document/node.dart';
import 'sensitive_clipboard.dart';

class AppFlowyClipboardData {
  const AppFlowyClipboardData({
    this.text,
    this.html,
    this.richNodes,
  });
  final String? text;
  final String? html;

  /// The copied blocks exactly as the editor holds them (every inline format,
  /// block type, link, mention, picture), as JSON that [Node.fromJson] reads.
  /// Only present while the system clipboard still holds the text this editor
  /// put there; null for anything copied elsewhere. See
  /// [AppFlowyClipboard.setData].
  final List<Map<String, Object>>? richNodes;
}

class AppFlowyClipboard {
  static AppFlowyClipboardData? _mockData;

  @visibleForTesting
  static String? lastText;

  /// The rich twin of the last editor copy. The system clipboard carries plain
  /// text only (one channel for every platform), so the editor's own format
  /// travels beside it, in memory, and is trusted only while the clipboard
  /// still holds the very text it was copied with and the sensitive-clipboard
  /// bookkeeping still says that text is ours: the auto-clear, a lock or a
  /// newer copy from anywhere retires it with the text. It never touches disk.
  static List<Map<String, Object>>? _richNodes;

  /// [EditorSensitiveClipboard.ownershipGeneration] when [_richNodes] was
  /// made; any wipe, lock or newer copy changes it and retires the rich copy.
  static int _richGeneration = -1;

  static Future<void> setData({
    String? text,
    String? html,
    List<Node>? nodes,
  }) async {
    if (text == null) {
      return;
    }

    lastText = text;
    _richNodes = null;
    EditorSensitiveClipboard.onOwnershipLost = () => _richNodes = null;

    // Single choke point for every editor copy path (keyboard cmd/ctrl+C,
    // context-menu copy/cut, link-menu copy). Routes through the editor's own
    // EditorSensitiveClipboard so the 60s auto-clear timer is armed and the
    // Android EXTRA_IS_SENSITIVE flag is set — never a bare Clipboard.setData write.
    final copied = await EditorSensitiveClipboard.copy(text);
    if (copied && nodes != null && nodes.isNotEmpty) {
      _richNodes = [for (final n in nodes) n.toJson()];
      _richGeneration = EditorSensitiveClipboard.ownershipGeneration;
    }
  }

  static Future<AppFlowyClipboardData> getData() async {
    if (_mockData != null) {
      return _mockData!;
    }

    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    final rich = _richNodes;
    final stillOurs = rich != null &&
        text != null &&
        text.isNotEmpty &&
        _richGeneration == EditorSensitiveClipboard.ownershipGeneration &&
        EditorSensitiveClipboard.lastCopiedText == text;
    if (!stillOurs) _richNodes = null;
    return AppFlowyClipboardData(
      text: text,
      html: null,
      richNodes: stillOurs ? rich : null,
    );
  }

  /// Whether a rich copy is still held in memory.
  @visibleForTesting
  static bool get hasRichCopy => _richNodes != null;

  @visibleForTesting
  static void mockSetData(AppFlowyClipboardData? data) {
    _mockData = data;
  }
}
