import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// Because the flutter's [DoubleTapGestureRecognizer] will block the [TapGestureRecognizer]
/// for a while. So we need to implement our own GestureDetector.
@immutable
class SelectionGestureDetector extends StatefulWidget {
  const SelectionGestureDetector({
    super.key,
    this.child,
    this.onTapDown,
    this.onDoubleTapDown,
    this.onTripleTapDown,
    this.onSecondaryTapDown,
    this.onPanStart,
    this.onPanUpdate,
    this.onPanEnd,
    this.enablePanImmediate = true,
  });

  @override
  State<SelectionGestureDetector> createState() =>
      SelectionGestureDetectorState();

  final Widget? child;

  final bool enablePanImmediate;

  final GestureTapDownCallback? onTapDown;
  final GestureTapDownCallback? onDoubleTapDown;
  final GestureTapDownCallback? onTripleTapDown;
  final GestureTapDownCallback? onSecondaryTapDown;
  final GestureDragStartCallback? onPanStart;
  final GestureDragUpdateCallback? onPanUpdate;
  final GestureDragEndCallback? onPanEnd;
}

class SelectionGestureDetectorState extends State<SelectionGestureDetector> {
  /// PREVON PATCH 25: multi-taps are timed by the clock the pointer events
  /// carry, never by a Timer (a busy frame delays a Timer-ended window but not
  /// the finger), and a second click far from the first is a new click, not a
  /// double click. Same rules as the touch detector.
  int _tapCount = 0;
  Offset? _lastTapAt;
  Duration? _lastDownAt;
  Duration? _thisDownAt;
  final Stopwatch _fallbackClock = Stopwatch()..start();

  static const double kDoubleTapSlop = 48;
  static const Duration kMultiTapTimeout = Duration(milliseconds: 400);

  Duration _stampOf(PointerEvent e) =>
      e.timeStamp == Duration.zero ? _fallbackClock.elapsed : e.timeStamp;

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) => _thisDownAt = _stampOf(e),
      child: _gestures(),
    );
  }

  Widget _gestures() {
    return RawGestureDetector(
      behavior: HitTestBehavior.translucent,
      gestures: {
        if (widget.enablePanImmediate)
          ImmediateMultiDragGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<
                  ImmediateMultiDragGestureRecognizer>(
            () => ImmediateMultiDragGestureRecognizer(),
            (recognizer) {
              recognizer.onStart = (offset) {
                return _ImmediateDrag(
                  offset: offset,
                  onStart: widget.onPanStart,
                  onUpdate: widget.onPanUpdate,
                  onEnd: widget.onPanEnd,
                );
              };
            },
          ),
        if (!widget.enablePanImmediate)
          PanGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<PanGestureRecognizer>(
            () => PanGestureRecognizer(
              supportedDevices: {
                // https://docs.flutter.dev/release/breaking-changes/trackpad-gestures#for-gesture-interactions-not-suitable-for-trackpad-usage
                // Exclude PointerDeviceKind.trackpad.
                PointerDeviceKind.touch,
                PointerDeviceKind.mouse,
                PointerDeviceKind.stylus,
                PointerDeviceKind.invertedStylus,
              },
            ),
            (recognizer) {
              recognizer
                // ..onStart = widget.onPanStart
                ..onUpdate = widget.onPanUpdate
                ..onEnd = widget.onPanEnd;
            },
          ),
        TapGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
          () => TapGestureRecognizer(),
          (recognizer) {
            recognizer.onTapDown = _tapDownDelegate;
            recognizer.onSecondaryTapDown = widget.onSecondaryTapDown;
          },
        ),
      },
      child: widget.child,
    );
  }

  void _tapDownDelegate(TapDownDetails details) {
    final now = _thisDownAt ?? _fallbackClock.elapsed;
    _thisDownAt = null;
    final lastAt = _lastDownAt;
    final lastPos = _lastTapAt;
    _lastDownAt = now;
    _lastTapAt = details.globalPosition;
    final continues = lastAt != null &&
        lastPos != null &&
        now >= lastAt &&
        now - lastAt <= kMultiTapTimeout &&
        (details.globalPosition - lastPos).distance <= kDoubleTapSlop;
    if (!continues) _tapCount = 0;
    _tapCount++;
    if (_tapCount == 2) {
      widget.onDoubleTapDown?.call(details);
    } else if (_tapCount == 3) {
      _tapCount = 0;
      widget.onTripleTapDown?.call(details);
    } else {
      widget.onTapDown?.call(details);
    }
  }
}

// Custom pan gesture recognizer to trigger immediately
// The callbacks in  _ImmediateDrag will be called immediately
class _ImmediateDrag extends Drag {
  _ImmediateDrag({
    required this.offset,
    this.onStart,
    this.onUpdate,
    this.onEnd,
  }) {
    onStart?.call(DragStartDetails(globalPosition: offset));
  }

  final Offset offset;

  final GestureDragStartCallback? onStart;
  final GestureDragUpdateCallback? onUpdate;
  final GestureDragEndCallback? onEnd;

  @override
  void update(DragUpdateDetails details) {
    onUpdate?.call(details);
  }

  @override
  void end(DragEndDetails details) {
    onEnd?.call(details);
  }
}
