import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../core/prefs/dialer_prefs.dart';
import '../theme/one_ui_theme.dart';

const _darkLiquidSettings = LiquidGlassSettings(
  glassColor: Color(0x1CFFFFFF),
  thickness: 28,
  blur: 0,
  blurWeight: 0,
  frost: 0,
  frostWeight: 0,
  refractiveIndex: 1.28,
  lensModel: GlassLensModel.spherical,
  chromaticAberration: 0.45,
  lightAngle: 0.75 * math.pi,
  lightIntensity: 1.35,
  ambientStrength: 0.08,
  fresnelStrength: 0.85,
  saturation: 1.35,
  rimLight: 1.05,
  rimShade: 0.35,
  edgeAbsorption: 0.02,
  shadowElevation: 0,
  bodyMode: GlassBodyMode.clear,
);

const _lightLiquidSettings = LiquidGlassSettings(
  glassColor: Color(0x48FFFFFF),
  thickness: 30,
  blur: 0,
  blurWeight: 0,
  frost: 0,
  frostWeight: 0,
  refractiveIndex: 1.28,
  lensModel: GlassLensModel.spherical,
  chromaticAberration: 0.45,
  lightAngle: 0.75 * math.pi,
  lightIntensity: 1.15,
  ambientStrength: 0.05,
  fresnelStrength: 0.8,
  saturation: 1.45,
  rimLight: 0.9,
  rimShade: 0.25,
  edgeAbsorption: 0.015,
  bodyMode: GlassBodyMode.clear,
  shadow: [BoxShadow(color: Color(0x14000000), blurRadius: 12, offset: Offset(0, 5))],
);

final _darkLiquidIndicatorSettings = _darkLiquidSettings.copyWith(
  thickness: 32,
  refractiveIndex: 1.32,
  chromaticAberration: 0.55,
  lightIntensity: 1.55,
);

final _lightLiquidIndicatorSettings = _lightLiquidSettings.copyWith(
  thickness: 32,
  refractiveIndex: 1.32,
  chromaticAberration: 0.55,
  lightIntensity: 1.3,
);

/// Optical Liquid Glass preset matching the Personal Design System showcase:
/// sharp clear centre (`blur: 0`, `frost: 0`, avoiding extra GPU frost/blur
/// backdrop passes), strong bezel refraction (`GlassLensModel.spherical`),
/// thin chromatic rim dispersion, and top-left rim highlights.
LiquidGlassSettings liquidSettings({required bool dark}) => dark ? _darkLiquidSettings : _lightLiquidSettings;

/// Slightly stronger optical lens preset for the active draggable tab pill in
/// [GlassTabBar.bottom], with crisp rim dispersion and convex center zoom.
LiquidGlassSettings liquidIndicatorSettings({required bool dark}) =>
    dark ? _darkLiquidIndicatorSettings : _lightLiquidIndicatorSettings;

/// Matches a [LiquidGlassSettings] object as a partial [GlassThemeSettings]
/// so widgets reading ambient [GlassTheme] inherit the same optical profile.
GlassThemeSettings _themeSettings(LiquidGlassSettings s) => GlassThemeSettings(
      glassColor: s.glassColor,
      thickness: s.thickness,
      blur: s.blur,
      blurWeight: s.blurWeight,
      frost: s.frost,
      frostWeight: s.frostWeight,
      refractiveIndex: s.refractiveIndex,
      lensModel: s.lensModel,
      chromaticAberration: s.chromaticAberration,
      lightAngle: s.lightAngle,
      lightIntensity: s.lightIntensity,
      ambientStrength: s.ambientStrength,
      fresnelStrength: s.fresnelStrength,
      saturation: s.saturation,
      rimLight: s.rimLight,
      rimShade: s.rimShade,
      edgeAbsorption: s.edgeAbsorption,
      shadowElevation: s.shadowElevation,
      shadow: s.shadow,
    );

/// App-wide [GlassThemeData] using the Personal Design System optical profile
/// and zero offscreen glow blur to keep frame raster times fast.
GlassThemeData liquidThemeData() {
  final glow = GlassGlowColors.fallback.copyWith(glowBlurRadius: 0);
  return GlassThemeData(
    light: GlassThemeVariant(settings: _themeSettings(liquidSettings(dark: false)), glowColors: glow),
    dark: GlassThemeVariant(settings: _themeSettings(liquidSettings(dark: true)), glowColors: glow),
  );
}

/// Floating chrome's body at Settings › "Glass style" › Liquid glass
/// (`OneUIEffectsController.isLiquid`): the glass package's container in the
/// Glass effect quality picked in Settings, squircle-ended with [radius].
Widget liquidBody(
  BuildContext context, {
  required double radius,
  double? width,
  double? height,
  EdgeInsetsGeometry? padding,
  AlignmentGeometry? alignment,
  bool useOwnLayer = true,
  Widget child = const SizedBox.expand(),
}) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return glassPixelRatio(
    context,
    GlassContainer(
      width: width,
      height: height,
      padding: padding,
      alignment: alignment,
      shape: LiquidRoundedSuperellipse(borderRadius: radius),
      settings: liquidSettings(dark: dark),
      quality: liquidQuality(),
      useOwnLayer: useOwnLayer,
      // The content keeps DesignWidth's ratio, which images rasterize at.
      child: MediaQuery(data: MediaQuery.of(context), child: child),
    ),
  );
}

/// The screen's real pixel ratio for the glass package under `DesignWidth`: the package places its
/// shader with the full transform to the screen (which already holds DesignWidth's scale) times the
/// MediaQuery ratio, so DesignWidth's scaled ratio applied the scale twice and pulled every glass
/// shape toward the top-left on phones not 420 dp wide (the Galaxy S25).
Widget glassPixelRatio(BuildContext context, Widget child) => MediaQuery(
  data: MediaQuery.of(context).copyWith(devicePixelRatio: View.of(context).devicePixelRatio),
  child: child,
);

/// Settings › "Glass effect": `premium`, `standard`, or `auto`, which asks for premium and lets
/// [LiquidQualityScope] cap it to what the phone keeps up with.
GlassQuality liquidQuality() => switch (DialerPrefs.instance.navGlass.value) {
  'standard' => GlassQuality.standard,
  _ => GlassQuality.premium,
};

/// Glass effect › Automatic: the glass package times the first frames and keeps watching (heat
/// throttling), capping every liquid surface between full refraction and Light. It first drops only
/// the iOS 27 frost (`frostStep`), and never below Light: minimal glass is a plain frosted tint,
/// which Glass style › Frosted already is. Present only while it's picked; the [GlobalKey] keeps the
/// app's state when it comes and goes.
class LiquidQualityScope extends StatefulWidget {
  const LiquidQualityScope({super.key, required this.child});

  final Widget child;

  @override
  State<LiquidQualityScope> createState() => _LiquidQualityScopeState();
}

class _LiquidQualityScopeState extends State<LiquidQualityScope> {
  final _app = GlobalKey();

  /// The shortest frame budget seen: adaptive-refresh phones drop to 60 Hz when idle, and a new
  /// budget would restart the scope's warm-up (and could flip its quality) on every switch.
  int _frameMs = 16;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: OneUIEffectsController.instance,
    builder: (context, _) {
      final app = KeyedSubtree(key: _app, child: widget.child);
      if (!OneUIEffectsController.instance.isLiquid || DialerPrefs.instance.navGlass.value != 'auto') return app;
      // The package targets 60 Hz (16 ms); at 120 Hz that kept premium on a Snapdragon 7+ Gen 3
      // rastering 27 ms frames (p95), so the budget and the warm-up thresholds follow the display.
      final hz = View.of(context).display.refreshRate;
      final frameMs = _frameMs = math.min(_frameMs, (1000 / (hz > 0 ? hz : 60)).floor().clamp(8, 16));
      final scale = frameMs / 16;
      return GlassAdaptiveScope(
        minQuality: GlassQuality.standard,
        frostStep: true,
        targetFrameMs: frameMs,
        warmupPremiumThresholdMs: 20 * scale,
        warmupStandardThresholdMs: 28 * scale,
        child: app,
      );
    },
  );
}
