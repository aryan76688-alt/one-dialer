import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../core/haptics/haptics.dart';
import '../theme/one_ui_theme.dart';

/// Stretching Liquid Glass toggle switch matching the Personal Design System:
/// a compact 44×26 capsule track with a spring-driven optical glass knob that
/// stretches horizontally while sliding and settles cleanly into a 19×19 pill.
class OneUISwitch extends StatefulWidget {
  final bool value;
  final ValueChanged<bool> onChanged;
  final Color? activeTrackColor;

  /// Defaults to a dark slate on dark pages and ColorOS's light grey on light ones.
  final Color? inactiveTrackColor;

  const OneUISwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.activeTrackColor,
    this.inactiveTrackColor,
  });

  @override
  State<OneUISwitch> createState() => _OneUISwitchState();
}

class _OneUISwitchState extends State<OneUISwitch> with SingleTickerProviderStateMixin {
  static const double _trackWidth = 44;
  static const double _trackHeight = 26;
  static const double _padding = 3.5;
  static const double _knobSize = _trackHeight - _padding * 2; // 19
  static const double _maxKnobWidth = 27;
  static const double _innerWidth = _trackWidth - _padding * 2; // 37
  static final _spring = SpringDescription.withDampingRatio(mass: 1, stiffness: 380, ratio: 0.82);

  late final AnimationController _controller;
  bool _disableAnimations = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      value: widget.value ? 1.0 : 0.0,
      lowerBound: -0.2,
      upperBound: 1.2,
      duration: const Duration(milliseconds: 260),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _disableAnimations = MediaQuery.disableAnimationsOf(context);
  }

  @override
  void didUpdateWidget(OneUISwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value == oldWidget.value) return;
    final target = widget.value ? 1.0 : 0.0;
    if (_disableAnimations) {
      _controller.value = target;
    } else {
      _controller.animateWith(SpringSimulation(_spring, _controller.value, target, _controller.velocity));
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final light = palette.isLight;
    final inactiveColor = widget.inactiveTrackColor ?? palette.controls;
    final activeColor = widget.activeTrackColor ?? palette.accent;
    final inactiveBorder = light ? const Color(0x1E000000) : const Color(0x26FFFFFF);

    return Semantics(
      toggled: widget.value,
      child: GestureDetector(
        onTap: () {
          Haptics.select();
          widget.onChanged(!widget.value);
        },
        behavior: HitTestBehavior.opaque,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, knobRim) {
            final t = _controller.value;
            final clamped = t.clamp(0.0, 1.0);
            final stretch = math.sin(clamped * math.pi);
            final knobWidth = _knobSize + (_maxKnobWidth - _knobSize) * stretch;
            final left = (_padding + t * (_innerWidth - knobWidth)).clamp(1.5, _trackWidth - 1.5 - knobWidth);

            return SizedBox(
              width: _trackWidth,
              height: _trackHeight,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(_trackHeight / 2),
                  color: Color.lerp(inactiveColor, activeColor, clamped),
                  border: Border.all(
                    color: Color.lerp(inactiveBorder, const Color(0x38FFFFFF), clamped)!,
                    width: 0.75,
                  ),
                ),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: left,
                      top: _padding,
                      width: knobWidth,
                      height: _knobSize,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(_knobSize / 2),
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              Colors.white.withValues(alpha: 0.96),
                              Colors.white.withValues(alpha: 0.80),
                            ],
                          ),
                          boxShadow: const [
                            BoxShadow(color: Color(0x38000000), blurRadius: 4, offset: Offset(0, 1.5)),
                            BoxShadow(color: Color(0x1A000000), blurRadius: 1, offset: Offset(0, 0.5)),
                          ],
                        ),
                        child: knobRim,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
          child: const CustomPaint(painter: _KnobRimPainter()),
        ),
      ),
    );
  }
}

class _KnobRimPainter extends CustomPainter {
  const _KnobRimPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect.deflate(0.5), Radius.circular(size.height / 2));
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFFFFFFF), Color(0x4DFFFFFF), Color(0x99FFFFFF)],
        stops: [0.0, 0.55, 1.0],
      ).createShader(rect);
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(_KnobRimPainter oldDelegate) => false;
}
