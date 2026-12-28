import 'package:flood_core/flood_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/share_sheet.dart';
import '../../widgets/skeleton.dart';

/// A warning passed on by a QR code or link. The phone checks the signature itself, so it works without internet.
class WarningCardScreen extends StatefulWidget {
  const WarningCardScreen({super.key, required this.card});

  /// The signed text from the link
  final String card;

  @override
  State<WarningCardScreen> createState() => _WarningCardScreenState();
}

class _WarningCardScreenState extends State<WarningCardScreen> {
  WarningCard? _card;
  WarningCardException? _refused;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    try {
      final c = await AppScope.read(context).openCard(widget.card);
      if (mounted) setState(() => _card = c);
    } on WarningCardException catch (e) {
      if (mounted) setState(() => _refused = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _card, no = _refused;
    return SubPage(
      title: context.tr('Shared warning', 'Amaran dikongsi', '分享的警报'),
      help: context.tr(
          'FloodReady signs every warning. Your phone checks that signature by itself, even without internet, so a fake or changed warning is refused. A warning stops working 3 hours after the river was measured.',
          'FloodReady menandatangani setiap amaran. Telefon anda menyemak tandatangan itu sendiri, walaupun tanpa internet, jadi amaran palsu atau yang diubah ditolak. Amaran tamat 3 jam selepas sungai diukur.',
          'FloodReady 会为每条警报签名。您的手机可自行检查签名，无需网络，因此伪造或被改动的警报会被拒绝。警报在河水测量 3 小时后失效。'),
      children: [
        const SizedBox(height: 8),
        if (c != null) ..._real(context, c) else if (no != null) _no(context, no) else const SkeletonList(rows: 4),
      ],
    );
  }

  List<Widget> _real(BuildContext context, WarningCard c) {
    Widget row(String label, double level, RiskLevel risk) => Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: context.text.bodyMedium),
                Text('${level.toStringAsFixed(2)} m', style: context.text.headlineSmall!.copyWith(fontFeatures: AppText.tabular)),
              ]),
            ),
            RiskBadge(risk),
          ]),
        );
    final good = RiskStyle.of(RiskLevel.normal);
    return [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: kMargin),
        child: AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(Icons.verified_outlined, size: 22, color: good.onTint),
              const SizedBox(width: 8),
              Expanded(
                child: Text(context.tr('Real warning from FloodReady', 'Amaran sebenar daripada FloodReady', 'FloodReady 发出的真实警报'),
                    key: const ValueKey('warning-real'), style: context.text.bodyLarge!.copyWith(color: good.onTint, fontWeight: FontWeight.w600)),
              ),
            ]),
            const SizedBox(height: 16),
            Text(c.stationName, style: context.text.titleLarge),
            row(context.tr('River at ${clock24(c.measuredAt)}', 'Sungai pada ${clock24(c.measuredAt)}', '${clock24(c.measuredAt)} 的河水'), c.levelM, c.level),
            row(
                context.tr('AI forecast for ${clock24(c.measuredAt.add(WarningCard.maxAge))}', 'Ramalan AI untuk ${clock24(c.measuredAt.add(WarningCard.maxAge))}',
                    'AI预测 ${clock24(c.measuredAt.add(WarningCard.maxAge))}'),
                c.nextLevelM,
                c.next),
          ]),
        ),
      ),
      const SizedBox(height: 16),
      // The QR code needs the website to be online
      if (AppScope.of(context).deps.inviteTapToJoin)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: kMargin),
          child: FilledButton.icon(
            key: const ValueKey('warning-pass-on'),
            onPressed: () => showWarningShare(context, c),
            icon: const Icon(Icons.qr_code),
            label: Text(context.tr('Pass it on', 'Sampaikan kepada orang lain', '转告他人')),
          ),
        ),
      NoteText(context.tr('AI forecasts are not official warnings. Follow JPS and NADMA.', 'Ramalan AI bukan amaran rasmi. Ikut JPS dan NADMA.',
          'AI预测不是官方警报。请听从JPS和NADMA。')),
    ];
  }

  Widget _no(BuildContext context, WarningCardException e) {
    final fake = e.problem == WarningCardProblem.notReal;
    final s = RiskStyle.of(fake ? RiskLevel.danger : null);
    final (title, body) = switch (e.problem) {
      WarningCardProblem.notReal => (
          context.tr('Not a real FloodReady warning', 'Bukan amaran FloodReady yang sebenar', '不是真实的 FloodReady 警报'),
          context.tr('It was changed, or FloodReady did not make it. Do not pass it on. Check the river in the app or call 999 in danger.',
              'Ia telah diubah, atau bukan dibuat oleh FloodReady. Jangan sebarkan. Semak sungai dalam aplikasi atau hubungi 999 jika dalam bahaya.',
              '内容被改动过，或并非 FloodReady 发出。请勿转发。请在应用中查看河流，遇险请拨打 999。')
        ),
      WarningCardProblem.tooOld => (
          context.tr('This warning is out of date', 'Amaran ini sudah lama', '此警报已过期'),
          context.tr(
              'The river was measured on ${dayClock(context, e.measuredAt!)}. This does not mean the river is safe now. Check the newest reading in the app.',
              'Sungai diukur pada ${dayClock(context, e.measuredAt!)}. Ini tidak bermaksud sungai selamat sekarang. Semak bacaan terbaharu dalam aplikasi.',
              '河水测量于 ${dayClock(context, e.measuredAt!)}。这不代表河流现在安全。请在应用中查看最新读数。')
        ),
      WarningCardProblem.wrongTime => (
          context.tr("Check your phone's date and time", 'Semak tarikh dan masa telefon anda', '请检查手机的日期和时间'),
          context.tr('They look wrong, so the age of this warning cannot be checked.', 'Ia kelihatan salah, jadi umur amaran ini tidak dapat disemak.',
              '时间似乎有误，因此无法检查此警报是否过期。')
        ),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: kMargin),
      child: AppCard(
        child: Semantics(
          liveRegion: true,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(fake ? Icons.gpp_bad_outlined : Icons.schedule, size: 28, color: s.onTint),
              const SizedBox(width: 12),
              Expanded(child: Text(title, key: const ValueKey('warning-refused'), style: context.text.titleLarge!.copyWith(color: s.onTint))),
            ]),
            const SizedBox(height: 12),
            Text(body, style: context.text.bodyLarge),
          ]),
        ),
      ),
    );
  }
}
