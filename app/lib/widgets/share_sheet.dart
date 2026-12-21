import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';

import '../app/app_controller.dart';
import '../app/platform.dart';
import '../theme/app_theme.dart';
import 'result_dialog.dart';

/// [header] goes above the buttons, e.g. the invite QR code.
Future<void> showShareSheet(BuildContext context, String text, {String? title, Widget? header}) async {
  final app = AppScope.read(context);
  final host = dialogHost(context);
  final noApp = context.tr('Could not open that app. The text is copied instead; paste it.',
      'Aplikasi itu tidak dapat dibuka. Teks telah disalin; tampal sahaja.', '无法打开该应用。文字已复制，请粘贴。');
  final copied = context.tr('Copied. Now paste it.', 'Disalin. Tampal sekarang.', '已复制，请粘贴。');

  Future<void> open(Uri uri) async {
    if (!await app.deps.opener.open(uri)) {
      await Clipboard.setData(ClipboardData(text: text));
      if (host.mounted) await showProblem(host, noApp);
    }
  }

  var done = false;
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: header != null,
    builder: (sheet) => StatefulBuilder(builder: (sheet, redraw) {
      Widget button(String key, IconData icon, String label, Future<void> Function() onTap, {bool main = false}) => Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: SizedBox(
              height: 56,
              child: main
                  ? FilledButton.icon(
                      key: ValueKey(key),
                      onPressed: () async {
                        Navigator.of(sheet).pop();
                        await onTap();
                      },
                      icon: Icon(icon),
                      label: Text(label))
                  : OutlinedButton.icon(
                      key: ValueKey(key),
                      onPressed: () async {
                        Navigator.of(sheet).pop();
                        await onTap();
                      },
                      icon: Icon(icon),
                      label: Text(label)),
            ),
          );
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title ?? context.tr('Share with family', 'Kongsi dengan keluarga', '分享给家人'), style: sheet.text.titleLarge),
            const SizedBox(height: 16),
            ?header,
            button('share-whatsapp', Icons.chat, 'WhatsApp', () => open(whatsAppUri(text)), main: true),
            button('share-sms', Icons.sms_outlined, context.tr('Text message', 'Mesej teks', '短信'), () => open(smsShareUri(text))),
            // The button itself says it worked, then the sheet closes
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: SizedBox(
                height: 56,
                child: OutlinedButton.icon(
                  key: const ValueKey('share-copy'),
                  onPressed: done
                      ? null
                      : () async {
                          await Clipboard.setData(ClipboardData(text: text));
                          redraw(() => done = true);
                          await Future<void>.delayed(const Duration(milliseconds: 1200));
                          if (sheet.mounted) Navigator.of(sheet).pop();
                        },
                  icon: Icon(done ? Icons.check_circle : Icons.copy),
                  label: Text(done ? copied : context.tr('Copy', 'Salin', '复制')),
                ),
              ),
            ),
          ]),
        ),
      );
    }),
  );
}
