import 'dart:math' as math;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../core/haptics/haptics.dart';
import '../core/prefs/dialer_prefs.dart';
import '../l10n/l10n.dart';
import '../theme/one_ui_theme.dart';
import 'call_glass.dart' show CallGlass;
import 'call_glyph.dart';
import 'press_glow.dart' show LitButton;

/// Settings › Swipe to call or message: a row slides right to call (green) or left to message
/// (blue), acting on release past [_threshold] of its width, then springs back; never removed.
/// Its look is Settings › Swipe style ([DialerPrefs.swipeStyle], beta: `samsung` Samsung, `pill`
/// Glass button, `flat`).
/// No blur or opacity layers: colours carry their own alpha.
class SwipeAction extends StatefulWidget {
  const SwipeAction({
    super.key,
    required this.child,
    this.onCall,
    this.onMessage,
    this.onWhatsAppCall,
    this.onWhatsAppMessage,
    this.rowColor,
    this.clipRadius,
  });

  final Widget child;
  final VoidCallback? onCall, onMessage, onWhatsAppCall, onWhatsAppMessage;
  final Color? rowColor;
  final BorderRadius? clipRadius;

  @override
  State<SwipeAction> createState() => _SwipeActionState();
}

class _SwipeActionState extends State<SwipeAction> with TickerProviderStateMixin {
  static const _messageBlue = Color(0xFF3D8BFF);
  static const _whatsappCallGreen = Color(0xFF1FAF38);
  static const _whatsappMsgTeal = Color(0xFF128C7E);
  static const _threshold = 0.35;
  // Past the threshold the row follows the finger this much (a rubber band), so it can't fly off.
  static const _resistance = 0.8;
  // Stiffer than the Calls header morph's spring, with a hint of bounce: the row snaps home quickly.
  static final _spring = SpringDescription.withDampingRatio(mass: 1, stiffness: 420, ratio: .82);

  // Unbounded: the controller's value is the row's offset in pixels.
  late final _dx = AnimationController.unbounded(vsync: this);
  // The glass pill's swell when it arms, and its held flash when the swipe acts.
  late final _pop = AnimationController(vsync: this, duration: const Duration(milliseconds: 160));
  late final _anim = Listenable.merge([_dx, _pop]);
  double _width = 1, _raw = 0;
  bool _armed = false, _confirmed = false;

  double get _limit => _width * _threshold;

  double _band(double raw) => raw.abs() <= _limit ? raw : raw.sign * (_limit + (raw.abs() - _limit) * _resistance);

  double _unband(double dx) => dx.abs() <= _limit ? dx : dx.sign * (_limit + (dx.abs() - _limit) / _resistance);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    precacheImage(const AssetImage('assets/icons/handset.png'), context);
    precacheImage(const AssetImage('assets/icons/message.png'), context);
  }

  @override
  void dispose() {
    _dx.dispose();
    _pop.dispose();
    super.dispose();
  }

  void _start(DragStartDetails _) {
    // Caught mid spring-back or mid flash: carry on from where the row is.
    _pop.stop();
    _confirmed = false;
    _raw = _unband(_dx.value);
  }

  late final _prefsListen = Listenable.merge([
    DialerPrefs.instance.swipeStyle,
    DialerPrefs.instance.swipeRightAction,
    DialerPrefs.instance.swipeLeftAction,
  ]);

  VoidCallback? _callbackFor(bool right) {
    final kind = right ? DialerPrefs.instance.swipeRightAction.value : DialerPrefs.instance.swipeLeftAction.value;
    return switch (kind) {
      'message' => widget.onMessage,
      'whatsappCall' => widget.onWhatsAppCall ?? widget.onCall,
      'whatsappMessage' => widget.onWhatsAppMessage ?? widget.onMessage,
      _ => widget.onCall,
    };
  }

  void _update(DragUpdateDetails d) {
    var raw = _raw + d.delta.dx;
    if (_callbackFor(true) == null) raw = math.min(raw, 0);
    if (_callbackFor(false) == null) raw = math.max(raw, 0);
    _raw = raw;
    final dx = _band(raw);
    final armed = dx.abs() >= _limit;
    if (armed && !_armed) {
      Haptics.tap();
      if (!MediaQuery.disableAnimationsOf(context)) _pop.forward(from: 0);
    } else if (!armed && _armed) {
      HapticFeedback.selectionClick(); // lighter: letting go now does nothing
    }
    _armed = armed;
    _dx.value = dx; // stops a running spring-back
  }

  void _end(DragEndDetails d) {
    // The drag is cancelled while the row unmounts (list rebuilt mid-swipe): nothing left to act on or animate.
    if (!mounted) return;
    final acted = _armed;
    if (acted) _callbackFor(_dx.value > 0)?.call();
    _armed = false;
    if (MediaQuery.disableAnimationsOf(context)) {
      _dx.value = 0;
      return;
    }
    void springBack() {
      _dx
          .animateWith(SpringSimulation(_spring, _dx.value, 0, acted ? 0 : d.primaryVelocity ?? 0))
          .whenCompleteOrCancel(() {
            if (mounted && !_confirmed && _dx.value.abs() < 2.0) _dx.value = 0;
          });
    }
    if (!acted) return springBack();
    // Acted: the button holds lit and swells once, then everything springs back.
    _confirmed = true;
    _pop.forward(from: 0).then((_) {
      if (!mounted || !_confirmed) return;
      _confirmed = false;
      springBack();
    });
  }

  @override
  Widget build(BuildContext context) {
    final rowChild = RepaintBoundary(key: const ValueKey('kq4v9sarz7od2'), child: widget.child);
    return ListenableBuilder(
      listenable: _prefsListen,
      builder: (context, _) => LayoutBuilder(
        builder: (context, constraints) {
          final style = DialerPrefs.instance.swipeStyle.value;
          _width = constraints.maxWidth;
          final flat = style == 'flat';
          final liquid = OneUIEffectsController.instance.isLiquidSurface;
          final surface =
              widget.rowColor ??
              (liquid
                  ? (context.palette.isLight ? const Color(0xFFFDFBF7) : const Color(0xFF1C1C22))
                  : context.palette.page);
          final well = liquid
              ? (context.palette.isLight ? const Color(0xFFEFEAE0) : const Color(0xFF141418))
              : context.palette.page;
          final animStack = AnimatedBuilder(
            animation: _anim,
            child: rowChild,
            builder: (context, child) {
              final rawDx = _dx.value;
              // Deadzone snaps sub-2 px touch jitter/spring tails to exact 0 so no edge sliver peeks out.
              final dx = rawDx.abs() < 2.0 ? 0.0 : rawDx;
              final p = (dx.abs() / (_width * _threshold)).clamp(0.0, 1.0);
              final innerCorner = dx == 0 ? 0.0 : (flat ? OneUITheme.radiusCard * p : (liquid ? 16.0 * p : 0.0));
              final Widget row = DecoratedBox(
                decoration: BoxDecoration(
                  color: dx == 0 && !flat ? Colors.transparent : surface,
                  borderRadius: innerCorner == 0 ? null : BorderRadius.circular(innerCorner),
                ),
                child: child,
              );
              final Widget stack = Stack(
                clipBehavior: Clip.hardEdge,
                children: [
                  if (dx != 0) Positioned.fill(child: _background(context, style, dx, p, well)),
                  Transform.translate(key: const ValueKey('row'), offset: Offset(dx, 0), child: row),
                ],
              );
              if (widget.clipRadius == null || widget.clipRadius == BorderRadius.zero || dx == 0) {
                return stack;
              }
              return ClipRRect(borderRadius: widget.clipRadius!, child: stack);
            },
          );
          return GestureDetector(
            // Wait for horizontal touch-slop so vertical scrolls & taps never nudge a row sideways.
            dragStartBehavior: DragStartBehavior.start,
            onHorizontalDragStart: _start,
            onHorizontalDragUpdate: _update,
            onHorizontalDragEnd: _end,
            // Lost to a scroll: never acts, snaps small nudges cleanly back to rest.
            onHorizontalDragCancel: () {
              _armed = false;
              if (_dx.value.abs() < 14) {
                _dx.value = 0;
                return;
              }
              _end(DragEndDetails());
            },
            child: animStack,
          );
        },
      ),
    );
  }

  /// What the row uncovers. Samsung: a full-width coloured banner with the glyph and label
  /// anchored near the outer edge. Glass button: the Calls header's round glass button, centred in
  /// the gap, turning into the keypad's lit Call button (Samsung blue for Message) once letting go
  /// would act. Flat: the row's whole space in that colour, the glyph beside the row's edge. All
  /// use the contact page's glyphs ([CallGlyph]) and pop when they arm.
  Widget _background(BuildContext context, String style, double dx, double p, Color page) {
    final right = dx > 0;
    final lit = _armed || _confirmed;
    final kind = right ? DialerPrefs.instance.swipeRightAction.value : DialerPrefs.instance.swipeLeftAction.value;
    final l10n = context.l10n;
    final (color, icon, label) = switch (kind) {
      'message' => (_messageBlue, Icons.chat_rounded, l10n.message),
      'whatsappCall' => (_whatsappCallGreen, Icons.phone_in_talk_rounded, l10n.whatsappCall),
      'whatsappMessage' => (_whatsappMsgTeal, Icons.chat_rounded, l10n.whatsappMessage),
      _ => (context.palette.green, Icons.call_rounded, l10n.call),
    };
    final gap = dx.abs();
    final swell = 1 + 0.08 * math.sin(math.pi * _pop.value);

    // [child] in the gap: clipped to [gap] so tiny drags never spill a half-chopped icon outside.
    Widget place(
      Widget child, {
      required double scale,
      AlignmentGeometry align = Alignment.center,
      EdgeInsetsGeometry padding = EdgeInsets.zero,
    }) {
      return Align(
        alignment: right ? Alignment.centerLeft : Alignment.centerRight,
        child: ClipRect(
          child: SizedBox(
            width: gap,
            child: OverflowBox(
              minWidth: 0,
              maxWidth: double.infinity,
              alignment: align,
              child: Padding(
                padding: padding,
                child: Transform.scale(
                  scale: scale * swell,
                  alignment: align,
                  child: RepaintBoundary(child: child),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final reveal = (gap / 14).clamp(0.0, 1.0);
    if (style == 'samsung') {
      const labelStyle = TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600, letterSpacing: -0.1);
      final glyph = CallGlyph(icon, color: Colors.white, size: 22);
      final text = Text(label, style: labelStyle);
      return ColoredBox(
        color: Color.alphaBlend(color.withValues(alpha: (lit ? 1 : 0.78 + 0.22 * p) * reveal), page),
        child: place(
          Semantics(
            container: true,
            label: label,
            excludeSemantics: true,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: right
                  ? [glyph, const SizedBox(width: 10), text]
                  : [text, const SizedBox(width: 10), glyph],
            ),
          ),
          scale: lit ? 1.06 : 0.9 + 0.1 * p,
          align: right ? Alignment.centerLeft : Alignment.centerRight,
          padding: EdgeInsets.only(left: right ? 24 : 0, right: right ? 0 : 24),
        ),
      );
    }
    if (style == 'flat') {
      return ColoredBox(
        color: Color.alphaBlend(color.withValues(alpha: (lit ? 1 : 0.7) * reveal), page),
        child: place(
          Semantics(
            label: label,
            child: CallGlyph(icon, color: Colors.white, size: 26),
          ),
          scale: lit ? 1.1 : 0.8 + 0.2 * p,
          align: right ? Alignment.centerRight : Alignment.centerLeft,
          padding: EdgeInsets.only(left: right ? 0 : 24, right: right ? 24 : 0),
        ),
      );
    }
    const size = 48.0; // the header buttons'
    Widget glyph(Color fg) => SizedBox.square(
      dimension: size,
      child: Center(
        child: Semantics(
          label: label,
          child: CallGlyph(icon, color: fg, size: 24),
        ),
      ),
    );
    final pillScale = ((gap - 8) / 38).clamp(0.0, 1.0);
    if (pillScale <= 0) return ColoredBox(color: page);
    final button = lit
        ? LitButton(key: const ValueKey('lit'), color: color, shape: const CircleBorder(), child: glyph(Colors.white))
        : CallGlass(
            key: const ValueKey('glass'),
            blur: false, // on the plain page, where a blur shows nothing
            child: glyph(context.palette.textPrimary),
          );
    return ColoredBox(
      color: page,
      child: place(button, scale: 0.45 + 0.55 * pillScale),
    );
  }
}
