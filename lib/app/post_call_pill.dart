import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/telecom/telecom_bridge.dart';
import '../features/blocking/blocking_repository.dart';
import '../features/contacts/editor/contact_editor_screen.dart';
import '../features/in_call/call_controls.dart' show editCallNote;
import '../l10n/l10n.dart';
import '../theme/one_ui_theme.dart';
import '../widgets/cos_dialog.dart';
import '../widgets/one_ui_floating_menu.dart';
import '../widgets/one_ui_toast.dart';

/// Compact 6-second dismissible Liquid Glass bar shown on Calls after hanging up a call
/// (especially unsaved numbers) with Save Contact, Block, Add Call Note, and Callback Reminder.
class PostCallActionPill extends StatefulWidget {
  const PostCallActionPill({
    super.key,
    required this.number,
    required this.displayName,
    required this.isSavedContact,
    required this.endedAt,
    required this.onDismiss,
  });

  final String number;
  final String displayName;
  final bool isSavedContact;
  final DateTime endedAt;
  final VoidCallback onDismiss;

  @override
  State<PostCallActionPill> createState() => _PostCallActionPillState();
}

class _PostCallActionPillState extends State<PostCallActionPill> {
  final _remindKey = GlobalKey();
  Timer? _dismissTimer;

  @override
  void initState() {
    super.initState();
    _armTimer();
  }

  @override
  void didUpdateWidget(PostCallActionPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.number != widget.number || oldWidget.endedAt != widget.endedAt) {
      _armTimer();
    }
  }

  void _armTimer() {
    _dismissTimer?.cancel();
    _dismissTimer = Timer(const Duration(seconds: 6), () {
      if (mounted) widget.onDismiss();
    });
  }

  @override
  void dispose() {
    _dismissTimer?.cancel();
    super.dispose();
  }

  Future<void> _saveContact() async {
    _dismissTimer?.cancel();
    widget.onDismiss();
    await openContactEditor(context, number: widget.number, rise: true);
  }

  Future<void> _blockCaller() async {
    _dismissTimer?.cancel();
    final l10n = context.l10n;
    final ok = await showCosConfirm(
      context,
      title: l10n.blockNumberTitle(widget.displayName),
      message: l10n.blockNumbersMessage,
      confirmLabel: l10n.block,
      destructive: true,
    );
    if (!ok) {
      _armTimer();
      return;
    }
    await BlockingRepository.instance.blockAll([widget.number]);
    widget.onDismiss();
  }

  Future<void> _addNote() async {
    _dismissTimer?.cancel();
    await editCallNote(context, widget.number, widget.endedAt, light: !context.palette.isLight);
    if (mounted) widget.onDismiss();
  }

  void _remindMe() {
    _dismissTimer?.cancel();
    final l10n = context.l10n;
    OneUIFloatingMenu.show(
      context: context,
      anchorKey: _remindKey,
      items: [
        OneUIFloatingMenuItem(
          label: l10n.remindIn15m,
          icon: Icons.schedule_rounded,
          onTap: () => _schedule(15),
        ),
        OneUIFloatingMenuItem(
          label: l10n.remindIn1h,
          icon: Icons.alarm_rounded,
          onTap: () => _schedule(60),
        ),
      ],
    ).then((_) {
      if (mounted) _armTimer();
    });
  }

  Future<void> _schedule(int minutes) async {
    HapticFeedback.selectionClick();
    final ok = await TelecomBridge.instance.scheduleCallbackReminder(
      number: widget.number,
      name: widget.displayName,
      delayMinutes: minutes,
    );
    if (!mounted) return;
    if (ok) OneUIToast.show(context, context.l10n.callbackScheduled);
    widget.onDismiss();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final palette = context.palette;
    final fx = OneUIEffectsController.instance;
    final surface = DecoratedBox(
      decoration: ShapeDecoration(
        color: fx.isOff || !fx.blurBackgroundEnabled
            ? (palette.isLight ? const Color(0xFFF6F3EB) : const Color(0xFF1D1D24))
            : (palette.isLight ? const Color(0xDDFBF9F3) : const Color(0xDC1B1B22)),
        shape: SquircleBorder(
          borderRadius: BorderRadius.circular(26),
          side: BorderSide(
            color: palette.isLight ? const Color(0xFFFFFFFF) : const Color(0x3DFFFFFF),
            width: 1,
          ),
        ),
        shadows: palette.isLight
            ? OneUIPalette.lightMenuShadow
            : [BoxShadow(color: Colors.black.withValues(alpha: 0.42), blurRadius: 20, offset: const Offset(0, 6))],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: palette.textPrimary),
                  ),
                ),
                IconButton(
                  iconSize: 18,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(width: 28, height: 28),
                  onPressed: widget.onDismiss,
                  icon: Icon(Icons.close_rounded, color: palette.textSecondary),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (!widget.isSavedContact)
                  _ActionChip(
                    icon: Icons.person_add_alt_1_rounded,
                    label: l10n.postCallSave,
                    accent: OneUITheme.accentGreen,
                    onTap: _saveContact,
                  ),
                _ActionChip(
                  icon: Icons.edit_note_rounded,
                  label: l10n.postCallNote,
                  accent: const Color(0xFF3D8BFF),
                  onTap: _addNote,
                ),
                KeyedSubtree(
                  key: _remindKey,
                  child: _ActionChip(
                    icon: Icons.notifications_active_rounded,
                    label: l10n.postCallRemind,
                    accent: OneUITheme.accentAmber,
                    onTap: _remindMe,
                  ),
                ),
                _ActionChip(
                  icon: Icons.block_rounded,
                  label: l10n.postCallBlock,
                  accent: OneUITheme.accentRed,
                  onTap: _blockCaller,
                ),
              ],
            ),
          ],
        ),
      ),
    );
    return Dismissible(
      key: ValueKey('post-call-${widget.number}-${widget.endedAt.millisecondsSinceEpoch}'),
      onDismissed: (_) => widget.onDismiss(),
      child: ClipRSuperellipse(
        borderRadius: BorderRadius.circular(26),
        child: fx.blurBackgroundEnabled
            ? BackdropFilter(
                filter: ImageFilter.blur(sigmaX: fx.overlayBlurSigma, sigmaY: fx.overlayBlurSigma),
                child: surface,
              )
            : surface,
      ),
    );
  }
}

class _ActionChip extends StatelessWidget {
  const _ActionChip({required this.icon, required this.label, required this.accent, required this.onTap});

  final IconData icon;
  final String label;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Material(
      color: accent.withValues(alpha: palette.isLight ? 0.14 : 0.18),
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: accent),
              const SizedBox(width: 5),
              Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: palette.textPrimary)),
            ],
          ),
        ),
      ),
    );
  }
}
