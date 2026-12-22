import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../core/prefs/dialer_prefs.dart';
import '../theme/one_ui_theme.dart';

/// Tactile dot-grid + subtle paper-grain backdrop from the Liquid Glass
/// showcase (`#131316` dark / `#F4EFE6` warm paper light). Painted from a tiny
/// cached `ImageShader` tile so optical glass lenses (`blur: 0`, `frost: 0`)
/// always sit over crisp dots and surface texture at 120 fps.
class LiquidBackdrop extends StatelessWidget {
  const LiquidBackdrop({super.key, required this.child});

  final Widget child;

  static const double _tileSize = 52; // 2 x 26px dot grid cells
  static const double _spacing = 26;

  static final Map<bool, Future<ui.Image>> _tileCache = {};
  static final Map<bool, ui.Image> _resolvedTiles = {};

  static Future<void> warmUp({required bool light}) => _tileFor(light: light);

  static Future<ui.Image> _tileFor({required bool light}) =>
      _tileCache[light] ??= _buildTile(light: light).then((img) => _resolvedTiles[light] = img);

  static Future<ui.Image> _buildTile({required bool light}) async {
    const size = _tileSize;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, size, size));

    final bg = light ? const Color(0xFFF4EFE6) : const Color(0xFF131316);
    canvas.drawRect(const Rect.fromLTWH(0, 0, size, size), Paint()..color = bg);

    // Subtle tactile paper/print grain matching the ~2.5-3% showcase shader grain, batched into
    // two drawPoints calls so tile construction takes <1 ms on startup.
    final lightPts = <Offset>[];
    final darkPts = <Offset>[];
    for (var y = 0; y < size.toInt(); y += 2) {
      for (var x = 0; x < size.toInt(); x += 2) {
        final h = math.sin(x * 12.9898 + y * 78.233) * 43758.5453;
        final frac = h - h.floorToDouble();
        if (frac > 0.72) {
          lightPts.add(Offset(x + 0.5, y + 0.5));
        } else if (frac < 0.24) {
          darkPts.add(Offset(x + 0.5, y + 0.5));
        }
      }
    }
    if (lightPts.isNotEmpty) {
      canvas.drawPoints(
        ui.PointMode.points,
        lightPts,
        Paint()
          ..strokeWidth = 1.5
          ..color = light ? const Color(0x09FFFFFF) : const Color(0x08FFFFFF),
      );
    }
    if (darkPts.isNotEmpty) {
      canvas.drawPoints(
        ui.PointMode.points,
        darkPts,
        Paint()
          ..strokeWidth = 1.5
          ..color = light ? const Color(0x09000000) : const Color(0x0C000000),
      );
    }

    // Crisp 26px showcase dot grid (`mod(..., 26.0)`).
    final dotPaint = Paint()
      ..color = light ? const Color(0x261A1917) : const Color(0x22FFFFFF);
    for (var y = _spacing / 2; y < size; y += _spacing) {
      for (var x = _spacing / 2; x < size; x += _spacing) {
        canvas.drawCircle(Offset(x, y), 1.15, dotPaint);
      }
    }

    final picture = recorder.endRecording();
    return picture.toImage(size.toInt(), size.toInt());
  }

  @override
  Widget build(BuildContext context) {
    final prefs = DialerPrefs.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([
        OneUIEffectsController.instance,
        prefs.dynamicAccent,
        prefs.wallpaperSeedColor,
      ]),
      builder: (context, content) {
        if (!OneUIEffectsController.instance.isLiquidSurface) return content!;
        final light = context.palette.isLight;
        final seed = prefs.dynamicAccent.value ? prefs.wallpaperSeedColor.value : null;
        return Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: RepaintBoundary(
                child: _resolvedTiles[light] != null
                    ? CustomPaint(
                        painter: _BackdropPainter(tile: _resolvedTiles[light], light: light, seedColor: seed),
                        isComplex: false,
                        willChange: false,
                      )
                    : FutureBuilder<ui.Image>(
                        future: _tileFor(light: light),
                        builder: (context, snap) => CustomPaint(
                          painter: _BackdropPainter(tile: snap.data, light: light, seedColor: seed),
                          isComplex: false,
                          willChange: false,
                        ),
                      ),
              ),
            ),
            content!,
          ],
        );
      },
      child: child,
    );
  }
}

class _BackdropPainter extends CustomPainter {
  const _BackdropPainter({required this.tile, required this.light, this.seedColor});

  final ui.Image? tile;
  final bool light;
  final Color? seedColor;

  static final Map<ui.Image, Paint> _tilePaints = {};
  static final Map<(Size, bool, Color?), (Paint, Paint)> _glowPaints = {};

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final img = tile;
    if (img == null) {
      canvas.drawRect(rect, Paint()..color = light ? const Color(0xFFF4EFE6) : const Color(0xFF131316));
      return;
    }
    final tilePaint = _tilePaints[img] ??= Paint()
      ..shader = ui.ImageShader(
        img,
        TileMode.repeated,
        TileMode.repeated,
        Matrix4.identity().storage,
      );
    canvas.drawRect(rect, tilePaint);
    final glowKey = (size, light, seedColor);
    final glows = _glowPaints[glowKey] ??= () {
      if (_glowPaints.length >= 16) _glowPaints.clear();
      final primaryGlow = seedColor != null
          ? Color.lerp(const Color(0xFF24B232), seedColor, 0.55)!
          : const Color(0xFF24B232);
      final secondaryGlow = seedColor != null
          ? Color.lerp(const Color(0xFF3D8BFF), seedColor, 0.40)!
          : const Color(0xFF3D8BFF);
      // Dual emerald green (or dynamic wallpaper accent) & sapphire blue ambient glows matching
      // one-dialer-ui.html so refractive optical glass bends color gradients cleanly.
      return (
        Paint()
          ..shader = ui.Gradient.radial(
            Offset(size.width * 0.30, size.height * 0.22),
            size.longestSide * 0.52,
            [primaryGlow.withValues(alpha: light ? 0.20 : 0.14), Colors.transparent],
          ),
        Paint()
          ..shader = ui.Gradient.radial(
            Offset(size.width * 0.74, size.height * 0.78),
            size.longestSide * 0.56,
            [secondaryGlow.withValues(alpha: light ? 0.17 : 0.13), Colors.transparent],
          ),
      );
    }();
    canvas.drawRect(rect, glows.$1);
    canvas.drawRect(rect, glows.$2);
  }

  @override
  bool shouldRepaint(_BackdropPainter old) =>
      old.tile != tile || old.light != light || old.seedColor != seedColor;
}
