import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../core/telecom/call_info.dart';
import '../core/telecom/telecom_bridge.dart';
import '../l10n/l10n.dart';
import '../theme/one_ui_theme.dart';
import '../widgets/call_glass.dart';

/// Draggable floating Liquid Glass in-call pill hosted inside `MainShell` while a call is active
/// or on hold. Shows live `tabular-nums` timer, quick Mute toggle, End button, and taps back to
/// the full call screen, snapping smoothly to screen edges on release.
class FloatingCallBubble extends StatefulWidget {
  const FloatingCallBubble({
    super.key,
    required this.call,
    required this.muted,
    required this.bottomClearance,
  });

  final CallInfo call;
  final bool muted;
  final double bottomClearance;

  @override
  State<FloatingCallBubble> createState() => _FloatingCallBubbleState();
}

class _FloatingCallBubbleState extends State<FloatingCallBubble> with SingleTickerProviderStateMixin {
  final ValueNotifier<Offset?> _offset = ValueNotifier(null);
  late final AnimationController _snapCtrl = AnimationController.unbounded(vsync: this)
    ..addListener(_onSnapTick);
  Offset _snapStart = Offset.zero;
  Offset _snapEnd = Offset.zero;

  static const _spring = SpringDescription(mass: 1, stiffness: 320, damping: 28);

  void _onSnapTick() {
    if (!mounted) return;
    _offset.value = Offset.lerp(_snapStart, _snapEnd, _snapCtrl.value);
  }

  @override
  void dispose() {
    _offset.dispose();
    _snapCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final topPad = MediaQuery.paddingOf(context).top + 64;
    final minY = topPad;
    final maxY = (size.height - widget.bottomClearance - 68).clamp(minY, size.height);
    const pillWidth = 228.0;
    const pillHeight = 50.0;
    final maxX = (size.width - pillWidth - 14).clamp(14.0, size.width);
    final initial = Offset((size.width - pillWidth) / 2, topPad);

    Offset clamp(Offset p) => Offset(p.dx.clamp(14.0, maxX), p.dy.clamp(minY, maxY));

    // Built once per call/mute change; dragging, edge-snapping and timer ticks never rebuild CallGlass.
    final pill = GestureDetector(
      onPanStart: (_) => _snapCtrl.stop(),
      onPanUpdate: (d) {
        final current = clamp(_offset.value ?? initial);
        _offset.value = clamp(current + d.delta);
      },
      onPanEnd: (_) {
        final current = clamp(_offset.value ?? initial);
        final snapLeft = current.dx + pillWidth / 2 < size.width / 2;
        _snapStart = current;
        _snapEnd = Offset(snapLeft ? 14.0 : maxX, current.dy);
        _snapCtrl.value = 0;
        _snapCtrl.animateWith(SpringSimulation(_spring, 0, 1, 0));
      },
      child: CallGlass(
        radius: 25,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: [
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: TelecomBridge.instance.showInCallScreen,
                  child: Row(
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        decoration: const BoxDecoration(color: OneUITheme.accentGreen, shape: BoxShape.circle),
                        child: const Icon(Icons.phone_in_talk_rounded, size: 15, color: Colors.white),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.call.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: context.palette.textPrimary,
                              ),
                            ),
                            _CallTimerText(state: widget.call.state, connectTime: widget.call.connectTime),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: widget.muted ? context.l10n.bubbleUnmute : context.l10n.bubbleMute,
                iconSize: 18,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(width: 32, height: 32),
                onPressed: () {
                  HapticFeedback.selectionClick();
                  TelecomBridge.instance.setMuted(!widget.muted);
                },
                icon: Icon(
                  widget.muted ? Icons.mic_off_rounded : Icons.mic_rounded,
                  color: widget.muted ? OneUITheme.accentRed : context.palette.textPrimary,
                ),
              ),
              IconButton(
                tooltip: context.l10n.bubbleEnd,
                iconSize: 18,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(width: 32, height: 32),
                onPressed: () {
                  HapticFeedback.mediumImpact();
                  TelecomBridge.instance.hangUp(widget.call.id);
                },
                icon: const Icon(Icons.call_end_rounded, color: Color(0xFFDB382C)),
              ),
            ],
          ),
        ),
      ),
    );

    return ValueListenableBuilder<Offset?>(
      valueListenable: _offset,
      child: pill,
      builder: (context, pos, child) {
        final clamped = clamp(pos ?? initial);
        return Positioned(
          left: clamped.dx,
          top: clamped.dy,
          width: pillWidth,
          height: pillHeight,
          child: child!,
        );
      },
    );
  }
}

/// Isolated 1-second timer so ticks only rebuild this label instead of the surrounding glass pill.
class _CallTimerText extends StatefulWidget {
  const _CallTimerText({required this.state, required this.connectTime});

  final CallState state;
  final DateTime? connectTime;

  @override
  State<_CallTimerText> createState() => _CallTimerTextState();
}

class _CallTimerTextState extends State<_CallTimerText> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _syncTicker();
  }

  @override
  void didUpdateWidget(_CallTimerText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.connectTime != widget.connectTime || oldWidget.state != widget.state) {
      _syncTicker();
    }
  }

  void _syncTicker() {
    final active = widget.state == CallState.active && widget.connectTime != null;
    if (active && _ticker == null) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else if (!active && _ticker != null) {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  String _label(BuildContext context) {
    final start = widget.connectTime;
    if (widget.state != CallState.active || start == null) {
      return widget.state == CallState.holding ? context.l10n.onHold : context.l10n.calling;
    }
    final secs = DateTime.now().difference(start).inSeconds.clamp(0, 86400);
    final mm = (secs ~/ 60 % 60).toString().padLeft(2, '0');
    final ss = (secs % 60).toString().padLeft(2, '0');
    return secs >= 3600 ? '${secs ~/ 3600}:$mm:$ss' : '$mm:$ss';
  }

  @override
  Widget build(BuildContext context) => Text(
    _label(context),
    maxLines: 1,
    style: const TextStyle(
      fontSize: 11,
      color: OneUITheme.accentGreen,
      fontFeatures: [FontFeature.tabularFigures()],
    ),
  );
}
