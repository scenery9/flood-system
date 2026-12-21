import 'package:material_ui/material_ui.dart';

import '../app/app_controller.dart';
import '../app/platform.dart';
import '../screens/more/info_screens.dart';
import '../theme/app_theme.dart';
import 'result_dialog.dart';

/// Hold 2 seconds to call 999. A tap opens a sheet for people who cannot hold.
class SosButton extends StatefulWidget {
  const SosButton({super.key, this.holdTime = const Duration(seconds: 2)});
  final Duration holdTime;

  @override
  State<SosButton> createState() => _SosButtonState();
}

class _SosButtonState extends State<SosButton> with SingleTickerProviderStateMixin {
  late final AnimationController _hold = AnimationController(vsync: this, duration: widget.holdTime)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) {
        _hold.reset();
        callEmergency(context);
      }
    });

  @override
  void dispose() {
    _hold.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final label = context.tr('SOS · Hold to call 999', 'SOS · Tekan lama untuk hubungi 999');
    return Semantics(
      button: true,
      label: context.tr('SOS, call 999. Double tap for options.', 'SOS, hubungi 999. Ketik dua kali untuk pilihan.'),
      excludeSemantics: true,
      child: GestureDetector(
        key: const ValueKey('sos'),
        onTap: () => showSosSheet(context),
        onLongPressStart: (_) => _hold.forward(from: 0),
        onLongPressEnd: (_) {
          if (_hold.status != AnimationStatus.completed) _hold.reset();
        },
        onLongPressCancel: () => _hold.reset(),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(kButtonRadius),
          child: SizedBox(
            height: 56,
            child: Stack(
              fit: StackFit.expand,
              children: [
                const ColoredBox(color: AppColors.sos),
                AnimatedBuilder(
                  animation: _hold,
                  builder: (context, _) => FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: _hold.value,
                    child: const ColoredBox(color: Color(0xFF7F1A14)),
                  ),
                ),
                Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.sos, color: Colors.white),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontSize: 17, height: 1, fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> callEmergency(BuildContext context) async {
  final app = AppScope.read(context);
  final ok = await app.deps.opener.open(phoneUri('999'));
  if (!context.mounted) return;
  if (!ok) {
    await showProblem(context, context.tr('Could not open the phone app. Dial 999 yourself.',
        'Aplikasi telefon tidak dapat dibuka. Dail 999 sendiri.', '无法打开电话应用。请自己拨打999。'));
  }
  if (context.mounted) await _showAfterCall(context);
}

Future<void> showSosSheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(sheet.tr('Emergency', 'Kecemasan'), style: sheet.text.headlineSmall),
              const SizedBox(height: 8),
              Text(
                  sheet.tr('Call 999 if you are trapped, hurt or in danger.',
                      'Hubungi 999 jika anda terperangkap, cedera atau dalam bahaya.'),
                  style: sheet.text.bodyLarge),
              const SizedBox(height: 24),
              FilledButton.icon(
                key: const ValueKey('sos-call-now'),
                style: FilledButton.styleFrom(backgroundColor: AppColors.sos, foregroundColor: Colors.white),
                onPressed: () {
                  Navigator.of(sheet).pop();
                  callEmergency(context);
                },
                icon: const Icon(Icons.call),
                label: Text(sheet.tr('Call 999 now', 'Hubungi 999 sekarang')),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => Navigator.of(sheet).pop(),
                child: Text(sheet.tr('Cancel', 'Batal')),
              ),
            ],
          ),
        ),
      ),
    );

Future<void> _showAfterCall(BuildContext context) {
  final app = AppScope.read(context);
  final contact = app.emergencyContact;
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(sheet.tr('Tell your family', 'Beritahu keluarga'), style: sheet.text.headlineSmall),
            const SizedBox(height: 8),
            Text(
              contact == null
                  ? sheet.tr('Add an emergency contact so you can text them your location in one tap.',
                      'Tambah kenalan kecemasan supaya anda boleh hantar lokasi dengan satu ketikan.')
                  : sheet.tr('Send your location to $contact.', 'Hantar lokasi anda kepada $contact.', '将您的位置发送给 $contact。'),
              style: sheet.text.bodyLarge,
            ),
            const SizedBox(height: 24),
            if (contact != null)
              FilledButton.icon(
                key: const ValueKey('sos-sms'),
                onPressed: () async {
                  // Only the real phone position goes to a rescuer, never a chosen place
                  final p = await app.gpsPoint();
                  if (!sheet.mounted) return;
                  final text = p == null
                      ? sheet.tr('I need help. My phone could not find my location.', 'Saya perlukan bantuan. Telefon saya tidak dapat mengesan lokasi saya.',
                          '我需要帮助。我的手机无法取得我的位置。')
                      : sheet.tr('I need help. My location: https://maps.google.com/?q=${p.lat},${p.lon}',
                          'Saya perlukan bantuan. Lokasi saya: https://maps.google.com/?q=${p.lat},${p.lon}', '我需要帮助。我的位置：https://maps.google.com/?q=${p.lat},${p.lon}');
                  final host = dialogHost(sheet);
                  final fail = sheet.tr('Could not open messages. Call 999 instead.', 'Mesej tidak dapat dibuka. Hubungi 999.', '无法打开短信。请拨打999。');
                  Navigator.of(sheet).pop();
                  if (!await app.deps.opener.open(smsUri(contact, text)) && host.mounted) await showProblem(host, fail);
                },
                icon: const Icon(Icons.sms),
                label: Text(sheet.tr('Text my location', 'Hantar lokasi saya')),
              )
            else
              FilledButton.tonal(
                onPressed: () {
                  Navigator.of(sheet).pop();
                  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const EmergencyNumbersScreen()));
                },
                child: Text(sheet.tr('Add emergency contact', 'Tambah kenalan kecemasan')),
              ),
            const SizedBox(height: 8),
            TextButton(onPressed: () => Navigator.of(sheet).pop(), child: Text(sheet.tr('Close', 'Tutup'))),
          ],
        ),
      ),
    ),
  );
}
