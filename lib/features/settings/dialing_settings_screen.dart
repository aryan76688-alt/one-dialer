import 'package:flutter/material.dart';

import '../../core/calling/dialing_rules.dart';
import '../../core/prefs/dialer_prefs.dart';
import '../../core/telecom/call_info.dart';
import '../../core/telecom/telecom_bridge.dart';
import '../../l10n/l10n.dart';
import '../../theme/one_ui_theme.dart';
import '../../widgets/choice_row.dart';
import '../../widgets/cos_dialog.dart';
import '../../widgets/cos_subpage.dart';
import '../../widgets/one_ui_group_card.dart';
import '../../widgets/one_ui_switch.dart';
import '../../widgets/showcase_picker.dart';
import '../keypad/keypad_screen.dart' show keypadTwoCallButtons;
import '../keypad/speed_dial_screen.dart';
import 'settings_screen.dart' show openSystemSetting;

/// Settings › Making calls › Quick calling: what a tap on a row in Calls or Contacts does, and the
/// quick-call options (call button, swipe).
class DialingSettingsScreen extends StatefulWidget {
  const DialingSettingsScreen({super.key});

  @override
  State<DialingSettingsScreen> createState() => _DialingSettingsScreenState();
}

class _DialingSettingsScreenState extends State<DialingSettingsScreen> {
  final _tapKey = GlobalKey();
  final _swipeKey = GlobalKey();
  final _swipeRightKey = GlobalKey();
  final _swipeLeftKey = GlobalKey();
  final _buttonKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final prefs = DialerPrefs.instance;
    final l10n = context.l10n;
    return CosSubpage(
      title: l10n.quickCalling,
      children: [
        // What a row in Calls or Contacts does; the call options are off by default. An option a
        // tap that calls would only repeat is greyed, saying why ([DialerPrefs.tapCalls]).
        // Beta: each style picker shows while its option is on (docs/beta-only.md).
        ListenableBuilder(
          listenable: Listenable.merge([
            prefs.recentTap,
            prefs.rowCallButton,
            prefs.swipeToCall,
            prefs.swipeRightAction,
            prefs.swipeLeftAction,
          ]),
          builder: (context, _) {
            final swipeActions = {
              'call': l10n.call,
              'message': l10n.message,
              'whatsappCall': l10n.whatsappCall,
              'whatsappMessage': l10n.whatsappMessage,
            };
            return Column(
              children: [
                OneUIGroupCard(
                  items: [
                    choiceRow(
                      context,
                      title: l10n.tapRecentCall,
                      subtitle: l10n.tapRecentCallSubtitle,
                      anchor: _tapKey,
                      value: prefs.recentTap,
                      labels: {'details': l10n.openDetails, 'dial': l10n.writeInKeypad, 'call': l10n.call},
                      onPick: prefs.setRecentTap,
                    ),
                    switchRow(
                      l10n.rowCallButton,
                      prefs.rowCallButton,
                      prefs.setRowCallButton,
                      subtitle: prefs.tapCalls ? l10n.tapAlreadyCalls : l10n.rowCallButtonSubtitle,
                      enabled: !prefs.tapCalls,
                    ),
                    if (prefs.rowCallButton.value && !prefs.tapCalls)
                      choiceRow(
                        context,
                        title: l10n.callButtonStyle,
                        anchor: _buttonKey,
                        value: prefs.callButtonStyle,
                        labels: {'tint': l10n.callButtonTint, 'glyph': l10n.callButtonGlyph, 'lit': l10n.callButtonLit},
                        onPick: prefs.setCallButtonStyle,
                      ),
                  ],
                ),
                OneUIGroupCard(
                  items: [
                    switchRow(
                      l10n.swipeToCall,
                      prefs.swipeToCall,
                      prefs.setSwipeToCall,
                      subtitle: l10n.swipeToCallSubtitle,
                    ),
                    if (prefs.swipeToCall.value) ...[
                      choiceRow(
                        context,
                        title: l10n.swipeStyle,
                        anchor: _swipeKey,
                        value: prefs.swipeStyle,
                        labels: {'samsung': l10n.swipeStyleSamsung, 'pill': l10n.swipeStylePill, 'flat': l10n.swipeStyleFlat},
                        onPick: prefs.setSwipeStyle,
                      ),
                      choiceRow(
                        context,
                        title: l10n.swipeRightAction,
                        anchor: _swipeRightKey,
                        value: prefs.swipeRightAction,
                        labels: swipeActions,
                        onPick: prefs.setSwipeRightAction,
                      ),
                      choiceRow(
                        context,
                        title: l10n.swipeLeftAction,
                        anchor: _swipeLeftKey,
                        value: prefs.swipeLeftAction,
                        labels: swipeActions,
                        onPick: prefs.setSwipeLeftAction,
                      ),
                    ],
                  ],
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

/// Settings › Making calls › SIM cards: which SIM calls use on a dual SIM phone, over Android's
/// own default, and whether the keypad offers one Call button per SIM when calls ask.
class SimSettingsScreen extends StatefulWidget {
  const SimSettingsScreen({super.key});

  /// The choices for [DialerPrefs.simChoice]; Settings shows the picked one as the row's value.
  /// [perAction] adds `calls` (same as keypad and contacts) for the tap and swipe rows.
  static Map<String, String> choiceLabels(AppLocalizations l10n, List<SimCard> sims, {bool perAction = false}) => {
    if (perAction) 'calls': l10n.sameAsKeypad,
    'phone': l10n.simSameAsPhone,
    'menu': l10n.askEveryTime,
    'recent': l10n.useRecentSim,
    for (final sim in sims) 'sim:${sim.id}': l10n.alwaysSim(sim.label),
  };

  @override
  State<SimSettingsScreen> createState() => _SimSettingsScreenState();
}

class _SimSettingsScreenState extends State<SimSettingsScreen> with WidgetsBindingObserver {
  final _simKey = GlobalKey();
  final _tapSimKey = GlobalKey();
  final _swipeSimKey = GlobalKey();
  List<SimCard> _sims = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Back from Android's SIM settings: its default may have changed.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    final sims = await TelecomBridge.instance.getSims();
    if (mounted) setState(() => _sims = sims);
  }

  @override
  Widget build(BuildContext context) {
    final prefs = DialerPrefs.instance;
    final l10n = context.l10n;
    final phoneDefault = _sims.where((s) => s.isDefault).firstOrNull;
    return CosSubpage(
      title: l10n.simCards,
      children: [
        // One row per way of calling, so "Ask every time" never seems to cover a swipe it doesn't.
        // The tap and swipe rows stay, greyed with the reason, while those options don't call
        // (Settings › Quick calling).
        ListenableBuilder(
          listenable: Listenable.merge([prefs.recentTap, prefs.swipeToCall]),
          builder: (context, _) => OneUIGroupCard(
            items: [
              choiceRow(
                context,
                title: l10n.keypadAndContacts,
                anchor: _simKey,
                value: prefs.simChoice,
                labels: SimSettingsScreen.choiceLabels(l10n, _sims),
                onPick: prefs.setSimChoice,
              ),
              choiceRow(
                context,
                title: l10n.tapRecentCall,
                subtitle: prefs.tapCalls ? null : l10n.tapSimUnused,
                enabled: prefs.tapCalls,
                anchor: _tapSimKey,
                value: prefs.tapSim,
                labels: SimSettingsScreen.choiceLabels(l10n, _sims, perAction: true),
                onPick: prefs.setTapSim,
              ),
              choiceRow(
                context,
                title: l10n.swipeToCallSim,
                subtitle: prefs.swipeToCall.value ? null : l10n.swipeSimUnused,
                enabled: prefs.swipeToCall.value,
                anchor: _swipeSimKey,
                value: prefs.swipeSim,
                labels: SimSettingsScreen.choiceLabels(l10n, _sims, perAction: true),
                onPick: prefs.setSwipeSim,
              ),
            ],
          ),
        ),
        OneUIGroupCard(
          items: [
            OneUIGroupItem(
              title: l10n.phoneDefaultSim,
              value: phoneDefault?.label ?? l10n.askEveryTime,
              onTap: () => openSystemSetting(context, 'sim'),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
          child: Text(l10n.simRulesHint, style: TextStyle(fontSize: 13, color: context.palette.textSecondary)),
        ),
        ValueListenableBuilder<List<SimDialingRule>>(
          valueListenable: prefs.dialingRules,
          builder: (context, rules, _) => OneUIGroupCard(
            items: [
              OneUIGroupItem(
                title: l10n.dialingRules,
                subtitle: l10n.dialingRulesSubtitle,
                value: rules.isEmpty ? null : '${rules.length}',
                onTap: () => Navigator.of(context)
                    .push(MaterialPageRoute<void>(builder: (_) => DialingRulesScreen(sims: _sims))),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Settings › Making calls › SIM cards › Dialing rules: automatic SIM routing by prefix,
/// country code, wildcard pattern, or favourites group.
class DialingRulesScreen extends StatefulWidget {
  const DialingRulesScreen({super.key, required this.sims});

  final List<SimCard> sims;

  @override
  State<DialingRulesScreen> createState() => _DialingRulesScreenState();
}

class _DialingRulesScreenState extends State<DialingRulesScreen> {
  final _prefs = DialerPrefs.instance;

  String _simLabel(String id) {
    final i = widget.sims.indexWhere((s) => s.id == id);
    return i < 0 ? id : widget.sims[i].label;
  }

  Future<void> _addRule() async {
    final l10n = context.l10n;
    final sims = widget.sims.isNotEmpty ? widget.sims : await TelecomBridge.instance.getSims();
    if (!mounted || sims.isEmpty) return;
    final patternCtrl = TextEditingController();
    var selectedSim = sims.first.id;
    var favGroup = false;
    final created = await showCosCard<SimDialingRule>(
      context,
      (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.addDialingRule,
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: ctx.palette.textPrimary),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: Text(l10n.ruleFavoritesGroup)),
                OneUISwitch(value: favGroup, onChanged: (v) => setModalState(() => favGroup = v)),
              ],
            ),
            if (!favGroup) ...[
              const SizedBox(height: 10),
              TextField(
                controller: patternCtrl,
                decoration: InputDecoration(hintText: l10n.rulePatternHint),
              ),
            ],
            const SizedBox(height: 12),
            Text(l10n.ruleUseSim, style: TextStyle(fontSize: 13, color: ctx.palette.textSecondary)),
            const SizedBox(height: 6),
            for (final s in sims)
              RadioListTile<String>(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: s.id,
                groupValue: selectedSim,
                title: Text(s.label),
                onChanged: (v) => setModalState(() => selectedSim = v!),
              ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(onPressed: () => Navigator.of(ctx).pop(), child: Text(l10n.cancel)),
                TextButton(
                  onPressed: () {
                    final pattern = favGroup ? 'favorites' : patternCtrl.text.trim();
                    if (!favGroup && pattern.isEmpty) return;
                    Navigator.of(ctx).pop(
                      SimDialingRule(
                        id: '${DateTime.now().microsecondsSinceEpoch}',
                        pattern: pattern,
                        simId: selectedSim,
                        isFavoriteGroup: favGroup,
                      ),
                    );
                  },
                  child: Text(l10n.save),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    patternCtrl.dispose();
    if (created != null) {
      await _prefs.setDialingRules([..._prefs.dialingRules.value, created]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return CosSubpage(
      title: l10n.dialingRules,
      children: [
        ValueListenableBuilder<List<SimDialingRule>>(
          valueListenable: _prefs.dialingRules,
          builder: (context, rules, _) => Column(
            children: [
              OneUIGroupCard(
                items: [
                  OneUIGroupItem(
                    leading: Icon(Icons.add_rounded, color: context.palette.accent),
                    title: l10n.addDialingRule,
                    onTap: _addRule,
                  ),
                ],
              ),
              if (rules.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(l10n.noDialingRules, style: TextStyle(color: context.palette.textSecondary)),
                )
              else
                OneUIGroupCard(
                  items: [
                    for (final rule in rules)
                      OneUIGroupItem(
                        title: rule.isFavoriteGroup ? l10n.ruleFavoritesGroup : rule.pattern,
                        subtitle: _simLabel(rule.simId),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            OneUISwitch(
                              value: rule.enabled,
                              onChanged: (v) => _prefs.setDialingRules([
                                for (final r in rules) r.id == rule.id ? r.copyWith(enabled: v) : r,
                              ]),
                            ),
                            IconButton(
                              tooltip: l10n.delete,
                              icon: Icon(Icons.delete_outline_rounded, color: context.palette.textSecondary),
                              onPressed: () =>
                                  _prefs.setDialingRules([for (final r in rules) if (r.id != rule.id) r]),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Settings › Making calls › Keypad: the keypad's own choices, apart from SIM cards.
class KeypadSettingsScreen extends StatefulWidget {
  const KeypadSettingsScreen({super.key});

  @override
  State<KeypadSettingsScreen> createState() => _KeypadSettingsScreenState();
}

class _KeypadSettingsScreenState extends State<KeypadSettingsScreen> {
  List<SimCard> _sims = const [];
  final _spacingKey = GlobalKey();

  /// [DialerPrefs.simpleKeypad] as the picker's value; only this page changes it.
  final _style = ValueNotifier(DialerPrefs.instance.simpleKeypad.value ? 'simple' : 'buttons');

  @override
  void dispose() {
    _style.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    TelecomBridge.instance.getSims().then((s) {
      if (mounted) setState(() => _sims = s);
    });
  }

  @override
  Widget build(BuildContext context) {
    final prefs = DialerPrefs.instance;
    final l10n = context.l10n;
    final dual = _sims.length > 1;
    return CosSubpage(
      title: l10n.keypadSettings,
      children: [
        ShowcasePicker(
          value: _style,
          onPick: (v) {
            _style.value = v;
            prefs.setSimpleKeypad(v == 'simple');
          },
          options: [
            ShowcaseOption(
              value: 'buttons',
              label: l10n.keypadStyleButtons,
              preview: const _KeypadPreview(simple: false),
            ),
            ShowcaseOption(value: 'simple', label: l10n.keypadStyleSimple, preview: const _KeypadPreview(simple: true)),
          ],
        ),
        // Shows what the keypad does now, including before it's been chosen ([keypadTwoCallButtons]).
        ListenableBuilder(
          listenable: Listenable.merge([prefs.keypadSimButtons, prefs.simChoice, prefs.keypadSpacing]),
          builder: (context, _) => OneUIGroupCard(
            items: [
              switchRow(
                l10n.keypadSimButtons,
                ValueNotifier(keypadTwoCallButtons(_sims)),
                prefs.setKeypadSimButtons,
                subtitle: dual ? l10n.keypadSimButtonsSubtitle : l10n.keypadSimButtonsOneSim,
                enabled: dual,
              ),
              choiceRow(
                context,
                title: l10n.keypadSpacing,
                subtitle: l10n.keypadSpacingSubtitle,
                anchor: _spacingKey,
                value: prefs.keypadSpacing,
                labels: {
                  'compact': l10n.keypadSpacingCompact,
                  'normal': l10n.keypadSpacingNormal,
                  'spacious': l10n.keypadSpacingSpacious,
                },
                onPick: prefs.setKeypadSpacing,
              ),
              OneUIGroupItem(
                title: l10n.speedDial,
                onTap: () =>
                    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SpeedDialScreen())),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A [PhonePreview] of the keypad sheet over the Calls list: keys on their pills, or [simple] bare.
class _KeypadPreview extends StatelessWidget {
  const _KeypadPreview({required this.simple});

  final bool simple;

  static const _keys = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '*', '0', '#'];

  @override
  Widget build(BuildContext context) {
    Widget key(Widget child, {Color? color}) => Container(
      height: 17,
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: color ?? (simple ? null : Colors.white.withValues(alpha: .13)),
        shape: const StadiumBorder(),
      ),
      child: child,
    );
    Widget row(List<Widget> keys) => Row(
      children: [
        for (final (i, k) in keys.indexed) ...[if (i > 0) const SizedBox(width: 5), Expanded(child: k)],
      ],
    );
    Widget bar(double width) => Container(
      width: width,
      height: 4,
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(color: Colors.white38, borderRadius: BorderRadius.circular(2)),
    );
    const icon = Color(0xCCFFFFFF);
    return PhonePreview(
      showCaller: false,
      background: const ColoredBox(color: Colors.black),
      child: Stack(
        children: [
          // The Calls list behind the sheet.
          Positioned(
            left: 10,
            top: 18,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final w in const <double>[50, 34, 56, 30, 46, 38]) bar(w),
              ],
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.fromLTRB(7, 12, 7, 16),
              decoration: const BoxDecoration(
                color: Color(0xFF161618),
                borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
              ),
              child: Column(
                spacing: 4,
                children: [
                  for (var r = 0; r < 4; r++)
                    row([
                      for (final d in _keys.skip(r * 3).take(3))
                        key(
                          Text(
                            d,
                            textScaler: TextScaler.noScaling,
                            style: const TextStyle(fontSize: 10, height: 1, color: Colors.white),
                          ),
                        ),
                    ]),
                  row([
                    key(const Icon(Icons.dialpad_rounded, size: 10, color: icon)),
                    key(const Icon(Icons.call_rounded, size: 10, color: Colors.white), color: context.palette.green),
                    key(const Icon(Icons.backspace_outlined, size: 9, color: icon)),
                  ]),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
