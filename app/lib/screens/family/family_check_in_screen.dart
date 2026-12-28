import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/result_dialog.dart';
import 'family_screen.dart';

/// The server assigns one centre with room for everyone, and keeps the family's pick only if it is under 90% full.
class FamilyCheckInScreen extends StatefulWidget {
  const FamilyCheckInScreen({super.key});

  @override
  State<FamilyCheckInScreen> createState() => _FamilyCheckInScreenState();
}

class _FamilyCheckInScreenState extends State<FamilyCheckInScreen> {
  Set<String>? _who;
  int _extra = 0;
  int _pets = 0;
  String? _centre; // null lets the app choose
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_who != null) return;
    final f = AppScope.read(context).family!;
    final ci = f.checkIn;
    _who = ci == null ? {for (final m in f.atHome) m.id} : {...ci.memberIds};
    _extra = ci?.extraPeople ?? 0;
    _pets = ci?.pets ?? 0;
  }

  Future<void> _send({bool replaceOther = false}) async {
    final app = AppScope.read(context);
    final nav = Navigator.of(context);
    final host = dialogHost(context);
    final before = app.family?.checkIn;
    setState(() => _busy = true);
    try {
      final r = await app.registerFamily(
          memberIds: _who!.toList(), extraPeople: _extra, pets: _pets, centreId: _centre, replaceOther: replaceOther);
      if (!mounted) return;
      if (!r.registered) {
        final ci = r.checkIn;
        final again = await askFirst(
            context,
            context.tr('Already registered', 'Sudah didaftar', '已登记'),
            context.tr(
                '${ci?.registeredBy ?? 'Someone'} already registered ${ci?.total ?? ''} people at ${ci?.centreName ?? 'a centre'}. Replace it with yours?',
                '${ci?.registeredBy ?? 'Seseorang'} sudah mendaftar ${ci?.total ?? ''} orang di ${ci?.centreName ?? 'sebuah pusat'}. Ganti dengan pendaftaran anda?',
                '${ci?.registeredBy ?? '有人'}已在${ci?.centreName ?? '某中心'}登记了 ${ci?.total ?? ''} 人。要用您的登记取代吗？'),
            context.tr('Replace', 'Ganti', '取代'));
        if (again && mounted) await _send(replaceOther: true);
        return;
      }
      final ci = r.checkIn;
      if (ci?.centreId == null) {
        await showProblem(context, ci?.note ?? context.tr('No centre has room for everyone yet.', 'Belum ada pusat yang muat semua.', '暂无中心能容纳全部人。'));
        return;
      }
      // Undo puts back the old registration, or cancels a new one
      final kept = await saveAndShow(context,
          action: () async {},
          done: context.tr('Your family is registered.', 'Keluarga anda sudah didaftar.', '您的家庭已登记。'),
          detail: [
            context.tr('All ${ci!.total} of you can go to ${ci.centreName}.', 'Kesemua ${ci.total} orang boleh pergi ke ${ci.centreName}.',
                '全部 ${ci.total} 人可前往${ci.centreName}。'),
            if (ci.crowded) crowdedText(context),
          ].join(' '),
          undo: () async {
            if (before == null) return app.cancelFamilyCheckIn();
            await app.registerFamily(
                memberIds: before.memberIds.toList(), extraPeople: before.extraPeople, pets: before.pets, centreId: before.centreId, replaceOther: true);
          });
      if (kept && nav.mounted) nav.pop();
    } catch (_) {
      if (host.mounted) await showProblem(host, app.familyError ?? 'Something went wrong. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _stepper(String key, String label, int value, int max, ValueChanged<int> set) => Row(children: [
        Expanded(child: Text(label, style: context.text.bodyLarge)),
        IconButton(
          key: ValueKey('$key-minus'),
          tooltip: context.tr('Less', 'Kurang', '减少'),
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          onPressed: value <= 0 ? null : () => set(value - 1),
          icon: const Icon(Icons.remove_circle_outline),
        ),
        SizedBox(
            width: 32,
            child: Text('$value',
                key: ValueKey('$key-value'),
                textAlign: TextAlign.center,
                style: context.text.titleMedium!.copyWith(fontFeatures: AppText.tabular))),
        IconButton(
          key: ValueKey('$key-plus'),
          tooltip: context.tr('More', 'Lebih', '增加'),
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          onPressed: value >= max ? null : () => set(value + 1),
          icon: const Icon(Icons.add_circle_outline),
        ),
      ]);

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final f = app.family;
    if (f == null) return SubPage(title: context.tr('Family', 'Keluarga', '家人'), children: const []);
    final total = _who!.length + _extra;
    final rec = app.recommendFor(total < 1 ? 1 : total);
    final choices = [?rec.best, ...rec.others];
    final safer = rec.safer ?? rec.best;
    if (_centre != null && !choices.any((c) => c.point.id == _centre)) _centre = null;

    Widget centreOption(String? id, String title, String? sub) => RadioListTile<String?>(
          key: ValueKey('pick-${id ?? 'auto'}'),
          contentPadding: EdgeInsets.zero,
          value: id,
          // ignore: deprecated_member_use
          groupValue: _centre,
          // ignore: deprecated_member_use
          onChanged: (v) => setState(() => _centre = v),
          title: Text(title),
          subtitle: sub == null ? null : Text(sub),
        );

    return SubPage(title: context.tr('Find a centre for our family', 'Cari pusat untuk keluarga', '为全家找中心'), children: [
      SectionHeader(context.tr('Who is coming?', 'Siapa yang datang?', '谁会前往？')),
      GroupCard(children: [
        for (final m in f.members)
          CheckboxListTile(
            key: ValueKey('coming-${m.id}'),
            contentPadding: EdgeInsets.zero,
            value: _who!.contains(m.id),
            onChanged: m.outstation ? null : (v) => setState(() => v == true ? _who!.add(m.id) : _who!.remove(m.id)),
            title: Text(m.name),
            subtitle: Text([
              ageName(context, m.age),
              if (m.mobilityAid) context.tr('Wheelchair', 'Kerusi roda', '轮椅'),
              if (m.outstation) context.tr('Away from home', 'Tiada di rumah', '不在家'),
            ].join(', ')),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: _stepper('extra', context.tr('Others not on the list', 'Lain-lain tiada dalam senarai', '名单外的人'), _extra, 20,
              (v) => setState(() => _extra = v)),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: _stepper('pets', context.tr('Pets', 'Haiwan peliharaan', '宠物'), _pets, 20, (v) => setState(() => _pets = v)),
        ),
      ]),
      SectionHeader(context.tr('Centre for all $total of you', 'Pusat untuk kesemua $total orang', '全部 $total 人的中心')),
      GroupCard(children: [
        centreOption(
            null,
            context.tr('Less crowded, safer', 'Kurang sesak, lebih selamat', '较不拥挤，更安全'),
            [
              if (safer != null) context.tr('Likely ${safer.point.name}', 'Mungkin ${safer.point.name}', '可能是 ${safer.point.name}'),
              context.tr('Chosen by distance, free places and rivers nearby',
                  'Dipilih mengikut jarak, tempat kosong dan sungai berhampiran',
                  '按距离、空位和附近河流选择'),
            ].join('. ')),
        for (final c in choices)
          centreOption(
              c.point.id,
              identical(c, rec.best) ? context.tr('Nearest: ${c.point.name}', 'Terdekat: ${c.point.name}', '最近：${c.point.name}') : c.point.name,
              context.tr('${c.distanceKm.toStringAsFixed(1)} km, room for ${c.point.spacesLeft} people',
                  '${c.distanceKm.toStringAsFixed(1)} km, muat ${c.point.spacesLeft} orang lagi',
                  '${c.distanceKm.toStringAsFixed(1)} 公里，剩 ${c.point.spacesLeft} 个位置')),
      ]),
      MoreInfo(context.tr(
          'Everyone ticked goes to the same centre. A centre is only used if it has room for all of you; places are held for 6 hours, until staff check you in. If someone uses a wheelchair, the safer choice also needs a ramp.',
          'Semua yang ditanda ke pusat yang sama. Pusat hanya digunakan jika muat kesemua anda; tempat ditahan selama 6 jam sehingga petugas mendaftar masuk anda. Jika ada pengguna kerusi roda, pilihan lebih selamat juga perlu tanjakan.',
          '所有勾选的人去同一个中心。只有能容纳全部人的中心才会被选；位置保留6小时，直到工作人员为您登记入住。如有人用轮椅，更安全的选择也需要坡道。')),
      Padding(
        padding: const EdgeInsets.fromLTRB(kMargin, 16, kMargin, 0),
        child: FilledButton(
          key: const ValueKey('family-register'),
          onPressed: _busy || total < 1 ? null : _send,
          child: Text(_busy
              ? context.tr('Sending…', 'Menghantar…', '正在发送……')
              : f.checkIn == null
              ? context.tr("Tell the centre we're coming", 'Beritahu pusat kami akan datang', '告知中心我们正前往')
              : context.tr('Update', 'Kemas kini', '更新')),
        ),
      ),
    ]);
  }
}
