import 'dart:ui';

import 'package:flutter/material.dart';

import '../theme/one_ui_theme.dart';

/// Samsung One UI Status Bar Scrim (Edge-to-Edge Progressive Blur & Gradient Scrim).
///
/// Prevents scrolling cards and text from clashing with the white system status bar
/// icons (clock, battery, Wi-Fi).
/// Extends gracefully past the status bar (topPadding + 20px) with a multi-stop OLED
/// gradient and progressive backdrop blur to ensure fluid, seamless dissolution.
class OneUIStatusBarScrim extends StatefulWidget {
  final double? height;
  final bool isVisible;

  const OneUIStatusBarScrim({super.key, this.height, this.isVisible = true});

  /// ColorOS 17's header tint: strong enough under the status bar & header controls, gone by the bottom.
  static const LinearGradient topGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xEE000000), Color(0xCC000000), Color(0x72000000), Colors.transparent],
    stops: [0.0, 0.45, 0.80, 1.0],
  );

  /// Shared compiled program; each scrim creates its own [FragmentShader] so tabs
  /// and pushed routes never overwrite each other's uniforms mid-frame.
  static final Future<FragmentProgram?> _program = ImageFilter.isShaderFilterSupported
      ? FragmentProgram.fromAsset('shaders/progressive_blur.frag').then<FragmentProgram?>((p) => p, onError: (_) => null)
      : Future.value(null);

  static FragmentProgram? _resolvedProgram;

  @override
  State<OneUIStatusBarScrim> createState() => _OneUIStatusBarScrimState();
}

class _OneUIStatusBarScrimState extends State<OneUIStatusBarScrim> {
  FragmentShader? _shader;
  ImageFilter? _cachedFilter;
  double? _cachedSigma;
  double? _cachedHeightPx;
  double? _cachedExtraPx;

  @override
  void initState() {
    super.initState();
    final program = OneUIStatusBarScrim._resolvedProgram;
    if (program != null) {
      _shader = program.fragmentShader();
    } else if (ImageFilter.isShaderFilterSupported) {
      OneUIStatusBarScrim._program.then((p) {
        if (p == null) return;
        OneUIStatusBarScrim._resolvedProgram = p;
        if (mounted) setState(() => _shader = p.fragmentShader());
      });
    }
  }

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  ImageFilter _filterFor(FragmentShader shader, double sigma, double heightPx, double extraPx) {
    final cached = _cachedFilter;
    if (cached != null && _cachedSigma == sigma && _cachedHeightPx == heightPx && _cachedExtraPx == extraPx) {
      return cached;
    }
    shader
      ..setFloat(2, heightPx)
      ..setFloat(3, extraPx);
    _cachedSigma = sigma;
    _cachedHeightPx = heightPx;
    _cachedExtraPx = extraPx;
    final blur = OneUIEffectsController.cachedBlur(sigma, tileMode: TileMode.mirror);
    return _cachedFilter = ImageFilter.compose(outer: ImageFilter.shader(shader), inner: blur);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isVisible) return const SizedBox.shrink();
    return AnimatedBuilder(
      animation: OneUIEffectsController.instance,
      builder: (context, tint) {
        final topPadding = MediaQuery.paddingOf(context).top;
        // Covers the round Back button row (8 + 48) and fades out 24 below it.
        final scrimHeight = widget.height ?? topPadding + 80.0;
        // Full effects: a light blur everywhere; the shader adds up to sigma 12 more toward
        // the top. Reduced: one even (and cheaper) blur that the shader only fades out.
        final fx = OneUIEffectsController.instance;
        final full = fx.isFull;
        final sigma = fx.isLiquidSurface
            ? (fx.blurBackgroundEnabled ? (full ? 10.0 : 14.0) : 0.0)
            : (full ? 7.0 : 16.0);
        final shader = _shader;
        ImageFilter? filter;
        if (shader != null && !fx.isOff && sigma > 0) {
          // Physical pixels per layout unit (the app is laid out at DesignWidth and scaled).
          final pixels = View.of(context).physicalSize.width / MediaQuery.sizeOf(context).width;
          filter = _filterFor(shader, sigma, scrimHeight * pixels, full ? 12 * pixels : 0);
        }

        return IgnorePointer(
          child: SizedBox(
            height: scrimHeight,
            width: double.infinity,
            child: Stack(
              children: [
                // Until the shader loads (or without Impeller, or with effects/blur off) only the tint shows.
                if (filter != null)
                  Positioned.fill(
                    child: ClipRect(
                      child: BackdropFilter.grouped(filter: filter, child: const SizedBox.expand()),
                    ),
                  ),
                tint!,
              ],
            ),
          ),
        );
      },
      child: Positioned.fill(
        child: DecoratedBox(decoration: BoxDecoration(gradient: context.palette.tint(OneUIStatusBarScrim.topGradient))),
      ),
    );
  }
}
