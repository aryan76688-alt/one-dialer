import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_info.dart';
import '../../core/diagnostics/lag_diagnostics.dart';
import '../../widgets/cos_dialog.dart';
import '../../core/config/app_version.dart';
import '../../core/telecom/telecom_bridge.dart';
import '../../widgets/one_ui_group_card.dart';
import '../../widgets/one_ui_subpage.dart';
import '../../widgets/one_ui_toast.dart';
import '../../l10n/l10n.dart';

/// Settings › Help & feedback: send feedback by email (with the app and phone details filled in),
/// and who made the app.
class HelpFeedbackScreen extends StatelessWidget {
  const HelpFeedbackScreen({super.key});

  static Future<void> _reportLag(BuildContext context) async {
    final send = await showCosConfirm(
      context,
      title: context.l10n.reportLag,
      message: context.l10n.reportLagMessage,
      confirmLabel: context.l10n.sendReport,
    );
    if (!send || !context.mounted) return;
    final id = await LagDiagnostics.instance.reportLag();
    if (!context.mounted) return;
    if (id == null) {
      OneUIToast.show(context, context.l10n.reportUnavailable);
      return;
    }
    final copy = await showCosActions<bool>(
      context,
      title: context.l10n.reportQueued,
      message: context.l10n.reportQueuedMessage(id),
      actions: [
        (label: context.l10n.done, value: false, destructive: false),
        (label: context.l10n.copyId, value: true, destructive: false),
      ],
    );
    if (copy == true) {
      await Clipboard.setData(ClipboardData(text: id));
      if (context.mounted) OneUIToast.show(context, context.l10n.reportIdCopied);
    }
  }

  /// The subject line, e.g. `[Bug] One Dialer 1.4.0 · vivo V2309 · Android 15`.
  @visibleForTesting
  static String feedbackSubject(String tag, {String? version, String? device, String? android}) => [
    '[$tag] ${AppInfo.name}${version == null ? '' : ' $version'}',
    ?device,
    if (android != null) 'Android $android',
  ].join(' · ');

  static Future<void> _openWhatsAppMessage(BuildContext context, String message) async {
    try {
      final opened = await TelecomBridge.instance.openWhatsApp(
        '+${AppInfo.feedbackWhatsApp}',
        isCall: false,
        text: message,
      );
      if (opened) return;
      final url = 'https://wa.me/${AppInfo.feedbackWhatsApp}?text=${Uri.encodeComponent(message)}';
      await TelecomBridge.instance.openSystemSettings('url:$url');
    } on PlatformException {
      if (context.mounted) OneUIToast.show(context, context.l10n.couldNotOpenApp);
    }
  }

  static Future<void> _sendFeedback(BuildContext context) async {
    final tag = await showCosActions<String>(
      context,
      title: context.l10n.feedbackTypeTitle,
      actions: [
        (label: context.l10n.feedbackBug, value: 'Bug', destructive: false),
        (label: context.l10n.feedbackIdea, value: 'Idea', destructive: false),
        (label: context.l10n.feedbackQuestion, value: 'Question', destructive: false),
      ],
    );
    if (tag == null || !context.mounted) return;
    // Questions above the details, so a problem report says what went wrong.
    final questions = tag == 'Bug' ? context.l10n.feedbackBugBody : '';
    final version = await AppVersion.current();
    String? device, android;
    try {
      final info = await DeviceInfoPlugin().androidInfo;
      device = '${info.manufacturer} ${info.model}';
      android = info.version.release;
    } catch (_) {
      // Not on Android (tests): no phone details.
    }
    final code = version?.code;
    final phone = device == null ? '' : '\nDevice: $device\nAndroid: $android';
    final details = 'Version: ${version?.label ?? 'unknown'}${code == null ? '' : ' ($code)'}$phone';
    final subject = feedbackSubject(tag, version: version?.label, device: device, android: android);
    final text = questions.isEmpty ? '$subject\n\n---\n$details' : '$subject\n\n$questions\n\n---\n$details';
    if (context.mounted) await _openWhatsAppMessage(context, text);
  }

  static Future<void> _sendReview(BuildContext context) async {
    final version = await AppVersion.current();
    String? device, android;
    try {
      final info = await DeviceInfoPlugin().androidInfo;
      device = '${info.manufacturer} ${info.model}';
      android = info.version.release;
    } catch (_) {}
    final subject = feedbackSubject('Review', version: version?.label, device: device, android: android);
    if (context.mounted) await _openWhatsAppMessage(context, '$subject\n\n');
  }

  @override
  Widget build(BuildContext context) {
    return OneUISubpage(
      title: context.l10n.helpFeedback,
      builder: (context) => [
        OneUIGroupCard(
          items: [
            OneUIGroupItem(title: context.l10n.sendFeedback, onTap: () => _sendFeedback(context)),
            OneUIGroupItem(title: context.l10n.sendReview, onTap: () => _sendReview(context)),
            OneUIGroupItem(title: context.l10n.reportLag, onTap: () => _reportLag(context)),
          ],
        ),
        OneUIGroupCard(
          items: [
            OneUIGroupItem(
              title: context.l10n.developer,
              value: AppInfo.developerName,
              trailing: const SizedBox.shrink(),
            ),
          ],
        ),
      ],
    );
  }
}
