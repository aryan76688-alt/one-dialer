import 'package:flutter/material.dart';

import '../theme/one_ui_theme.dart';

class OneUIGroupItem {
  final Widget? leading;
  final String title;
  final String? subtitle;
  final Widget? customSubtitle;
  final Color? subtitleColor;
  final Widget? trailing;

  /// Grey text before the chevron, e.g. "On" or "Ask every time" (ColorOS settings rows).
  final String? value;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// False greys the row out (ColorOS's unavailable rows): it keeps its chevron, ignores taps.
  final bool enabled;

  const OneUIGroupItem({
    this.leading,
    required this.title,
    this.subtitle,
    this.customSubtitle,
    this.subtitleColor,
    this.trailing,
    this.value,
    this.onTap,
    this.onLongPress,
    this.enabled = true,
  });
}

ShapeDecoration liquidCardDecoration(BuildContext context, {bool shadow = true}) {
  if (!OneUIEffectsController.instance.isLiquidSurface) {
    // ColorOS 17: a flat grey card, no border or shadow (as `DetailsCard`).
    return ShapeDecoration(color: context.palette.card, shape: OneUITheme.cardShape);
  }
  final light = context.palette.isLight;
  return ShapeDecoration(
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: light
          ? const [Color(0xEAFFFFFF), Color(0xC2F9F6EE)]
          : const [Color(0xB822222A), Color(0x9816161C)],
    ),
    shape: SquircleBorder(
      borderRadius: OneUITheme.cardBorderRadius,
      side: BorderSide(color: light ? const Color(0xFFFFFFFF) : const Color(0x3DFFFFFF), width: 1.0),
    ),
    shadows: !shadow
        ? null
        : light
        ? OneUIPalette.lightGlassShadow
        : const [BoxShadow(color: Color(0x38000000), blurRadius: 16, offset: Offset(0, 4))],
  );
}

/// Shadow-free optical card decoration for tall scrolling `DecoratedSliver` lists so scrolling
/// stays 60-120fps without re-blurring a 10,000 px drop shadow every frame.
ShapeDecoration liquidListCardDecoration(BuildContext context) => liquidCardDecoration(context, shadow: false);

class OneUIGroupCard extends StatelessWidget {
  final List<OneUIGroupItem> items;
  final String? headerTitle;
  final EdgeInsetsGeometry? margin;

  const OneUIGroupCard({super.key, required this.items, this.headerTitle, this.margin});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: OneUIEffectsController.instance,
      builder: (context, _) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (headerTitle != null)
              Padding(
                padding: const EdgeInsets.only(left: 18, bottom: 8, top: 4),
                child: Text(headerTitle!, style: TextStyle(fontSize: 15, color: context.palette.textSecondary)),
              ),
            Padding(
              padding: margin ?? const EdgeInsets.only(bottom: 20),
              child: DecoratedBox(
                decoration: liquidCardDecoration(context),
                child: ClipPath(
                  clipper: ShapeBorderClipper(
                    shape: OneUITheme.cardShape,
                    textDirection: Directionality.maybeOf(context),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      for (int index = 0; index < items.length; index++)
                        OneUIGroupItemTile(item: items[index], isFirst: index == 0, isLast: index == items.length - 1),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Individual item tile within a OneUIGroupCard.
/// Extracted to a standalone widget to enable fine-grained element reuse and O(1) layout caching.
class OneUIGroupItemTile extends StatelessWidget {
  final OneUIGroupItem item;
  final bool isFirst;
  final bool isLast;

  const OneUIGroupItemTile({super.key, required this.item, required this.isFirst, required this.isLast});

  Widget _dimmed(Widget row) => item.enabled ? row : Opacity(opacity: .4, child: row);

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: Colors.transparent,
          child: InkWell(
            // Flutter's own long-press buzz would play on top of the row's Haptics.longPress,
            // so it's off; the tap click sound is played by hand instead.
            enableFeedback: item.onLongPress == null,
            onTap: !item.enabled
                ? null
                : item.onTap == null || item.onLongPress == null
                ? item.onTap
                : () {
                    Feedback.forTap(context);
                    item.onTap!();
                  },
            onLongPress: item.enabled ? item.onLongPress : null,
            // Black on light cards, white on dark ones.
            splashColor: context.palette.textPrimary.withValues(alpha: 0.06),
            highlightColor: context.palette.textPrimary.withValues(alpha: 0.03),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 17),
              child: _dimmed(
                Row(
                  children: [
                    if (item.leading != null) ...[item.leading!, const SizedBox(width: 16)],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            item.title,
                            style: TextStyle(
                              fontSize: 17.0,
                              fontWeight: FontWeight.w400,
                              height: 1.25,
                              letterSpacing: -0.2,
                              color: context.palette.textPrimary,
                            ),
                          ),
                          if (item.customSubtitle != null) ...[
                            const SizedBox(height: 1),
                            item.customSubtitle!,
                          ] else if (item.subtitle != null) ...[
                            const SizedBox(height: 1),
                            Text(
                              item.subtitle!,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.normal,
                                height: 1.25,
                                color: item.subtitleColor ?? context.palette.textSecondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 14),
                    if (item.value case final value?) ...[
                      Text(value, style: TextStyle(fontSize: 15, color: context.palette.textSecondary)),
                      const SizedBox(width: 4),
                    ],
                    if (item.trailing != null)
                      item.trailing!
                    else if (item.onTap != null || !item.enabled)
                      Icon(Icons.chevron_right_rounded, size: 22, color: context.palette.textSecondary),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (!isLast)
          Divider(
            height: 1,
            thickness: 0.8,
            // Under the text, as ColorOS insets them.
            indent: item.leading != null ? 70 : 18,
            endIndent: 18,
            color: context.palette.divider,
          ),
      ],
    );
  }
}

/// [OneUIGroupCard] as a sliver for long lists: rows build as they scroll in.
class OneUIGroupCardSliver extends StatelessWidget {
  const OneUIGroupCardSliver({super.key, required this.itemCount, required this.itemBuilder, this.headerTitle});

  final int itemCount;
  final OneUIGroupItem Function(BuildContext context, int index) itemBuilder;
  final String? headerTitle;

  @override
  Widget build(BuildContext context) {
    return SliverMainAxisGroup(
      slivers: [
        if (headerTitle != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(left: 18, bottom: 8, top: 4),
              child: Text(headerTitle!, style: TextStyle(fontSize: 15, color: context.palette.textSecondary)),
            ),
          ),
        SliverPadding(
          padding: const EdgeInsets.only(bottom: 20),
          sliver: AnimatedBuilder(
            animation: OneUIEffectsController.instance,
            builder: (context, child) => DecoratedSliver(decoration: liquidCardDecoration(context), sliver: child!),
            child: SliverList.builder(
              itemCount: itemCount,
              itemBuilder: (context, i) =>
                  OneUIGroupItemTile(item: itemBuilder(context, i), isFirst: i == 0, isLast: i == itemCount - 1),
            ),
          ),
        ),
      ],
    );
  }
}
