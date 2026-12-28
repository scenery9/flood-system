import 'package:flood_core/flood_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../security/household_lock_gate.dart';
import '../../theme/app_theme.dart';
import '../../widgets/choices.dart';
import '../../widgets/common.dart';
import '../../widgets/result_dialog.dart';
import '../prepare/household_setup_screen.dart' show HouseholdGroups;
import 'centre_changed_notice.dart';
import 'route_screen.dart';

/// Buttons only, except an optional "Other" note.
class HeadcountScreen extends StatelessWidget {
  const HeadcountScreen({super.key, required this.centre});
  final EvacuationPoint centre;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(context.tr("We're coming", 'Kami akan datang', '我们正前往'))),
      body: SafeArea(
        top: false,
        child: HouseholdLockGate(lock: app.deps.lock, phone: app.deps.phone, child: _HeadcountBody(centre: centre)),
      ),
    );
  }
}

class _HeadcountBody extends StatefulWidget {
  const _HeadcountBody({required this.centre});
  final EvacuationPoint centre;

  @override
  State<_HeadcountBody> createState() => _HeadcountBodyState();
}

class _HeadcountBodyState extends State<_HeadcountBody> {
  HouseholdProfile _p = const HouseholdProfile(people: 1);

  /// Wheelchair and pets have their own rows
  static const _chipNeeds = [SpecialNeed.babyFormula, SpecialNeed.diapers, SpecialNeed.paracetamol, SpecialNeed.other];
  Set<SpecialNeed> _needs = {};
  final _other = TextEditingController();
  bool _ready = false;
  bool _sending = false;

  bool _editing = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ready) return;
    _ready = true;
    final app = AppScope.read(context);
    final h = app.headcount;
    if (h != null) {
      _p = HouseholdProfile(
          people: h.total,
          babies: h.babies,
          children: h.children,
          adults: h.adults,
          elderly: h.elderly,
          mobility: h.reducedMobility,
          pets: h.pets > 0 ? h.pets : (h.needs.contains(SpecialNeed.pet) ? 1 : 0),
          padUsers: h.padUsers);
      _needs = {...h.needs}..retainAll(_chipNeeds);
      _other.text = h.otherNeed;
    } else if (app.profile != null) {
      // Starts from household details, so both show the same numbers
      final p = app.profile!;
      _p = HouseholdProfile(
          people: p.people.clamp(1, PublicReportsService.maxPeople),
          babies: p.babies,
          children: p.children,
          adults: p.adults,
          elderly: p.elderly,
          mobility: p.mobility,
          pets: p.pets,
          padUsers: p.padUsers);
      _needs = {};
    }
    _fit();
  }

  @override
  void dispose() {
    _other.dispose();
    super.dispose();
  }

  void _fit() {
    _p = _p.copyWith(people: _p.people.clamp(1, PublicReportsService.maxPeople)).fitted();
  }

  /// Rebuilds what was sent before, so Undo can send it again
  HeadcountDraft _again(AppController app, MyHeadcount h) => HeadcountDraft(
      total: h.total,
      babies: h.babies,
      children: h.children,
      adults: h.adults,
      elderly: h.elderly,
      reducedMobility: h.reducedMobility,
      pets: h.pets,
      padUsers: h.padUsers,
      dailyMedicine: h.dailyMedicine,
      powerMachine: h.powerMachine,
      needs: h.needs,
      otherNeed: h.otherNeed,
      centreId: h.centreId ?? widget.centre.id,
      location: app.usingGps ? app.userLocation : widget.centre.location,
      status: h.status == HeadcountStatus.arrived ? HeadcountStatus.arrived : HeadcountStatus.onTheWay);

  Future<void> _send() async {
    final app = AppScope.read(context);
    final before = app.headcount?.isCurrent(DateTime.now()) == true ? app.headcount : null;
    setState(() => _sending = true);
    final kept = await saveAndShow(context,
        done: context.tr('Sent to ${widget.centre.name}.', 'Dihantar ke ${widget.centre.name}.', '已发送到${widget.centre.name}。'),
        detail: context.tr('They know ${_p.people} of you are coming.', 'Mereka tahu ${_p.people} orang akan datang.', '他们知道你们 ${_p.people} 人正前往。'),
        undo: () => before == null ? app.removeHeadcount() : app.sendHeadcount(_again(app, before)).then((_) {}),
        action: () => app.sendHeadcount(HeadcountDraft(
          total: _p.people,
          babies: _p.babies,
          children: _p.children,
          adults: _p.adults,
          elderly: _p.elderly,
          reducedMobility: _p.mobility,
          pets: _p.pets,
          padUsers: _p.padUsers,
          needs: {..._needs, if (_p.mobility > 0) SpecialNeed.wheelchair, if (_p.pets > 0) SpecialNeed.pet},
          otherNeed: _other.text,
          centreId: widget.centre.id,
          location: app.usingGps ? app.userLocation : widget.centre.location,
          status: app.headcount?.status == HeadcountStatus.arrived ? HeadcountStatus.arrived : HeadcountStatus.onTheWay)));
    if (!mounted) return;
    setState(() {
      _sending = false;
      if (kept) _editing = false;
    });
  }

  /// The pop-up has Undo, so it does not ask first
  Future<void> _remove() async {
    final app = AppScope.read(context);
    final before = app.headcount;
    await saveAndShow(context,
        action: app.removeHeadcount,
        done: context.tr('Headcount removed.', 'Kiraan dibuang.', '已移除人数登记。'),
        detail: context.tr('${widget.centre.name} will not count you now.', '${widget.centre.name} tidak lagi mengira anda.', '${widget.centre.name}不再计算您。'),
        undo: before == null ? null : () => app.sendHeadcount(_again(app, before)).then((_) {}));
  }

  String _needName(SpecialNeed n) => switch (n) {
        SpecialNeed.wheelchair => context.tr('Wheelchair access', 'Akses kerusi roda', '轮椅通道'),
        SpecialNeed.power => context.tr('Power for oxygen or a machine', 'Elektrik untuk oksigen atau mesin', '氧气机或医疗设备用电'),
        SpecialNeed.babyFormula => context.tr('Baby formula', 'Susu formula bayi', '婴儿奶粉'),
        SpecialNeed.diapers => context.tr('Diapers', 'Lampin', '尿布'),
        SpecialNeed.coldMedicine => context.tr('Medicine that needs a fridge', 'Ubat yang perlu disejukkan', '需冷藏的药物'),
        SpecialNeed.paracetamol => context.tr('Paracetamol (fever medicine)', 'Parasetamol (ubat demam)', '扑热息痛（退烧药）'),
        SpecialNeed.pet => context.tr('Pet', 'Haiwan peliharaan', '宠物'),
        SpecialNeed.other => context.tr('Other', 'Lain-lain', '其他'),
      };

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final h = app.headcount;
    final sent = h != null && !_editing;
    final here = h?.centreId == null || h?.centreId == widget.centre.id;
    final sentTo = sent && !here ? app.centres.where((x) => x.point.id == h.centreId).firstOrNull?.point : null;
    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        CentreChangedNotice(app.centreNow(sentTo ?? widget.centre)),
        // Once sent, the card below names the centre
        if (!sent)
          Padding(
          padding: const EdgeInsets.fromLTRB(kMargin + 16, 16, kMargin + 16, 0),
          child: Text(widget.centre.name, style: context.text.headlineSmall),
        ),
        if (!app.reports.reachesStaff)
          NoteText(context.tr('Test version: this is kept on your phone only. Relief staff will not see it.',
              'Versi ujian: ini disimpan dalam telefon anda sahaja. Kakitangan bantuan tidak akan melihatnya.',
              '测试版本：仅保存在您的手机上，救援人员看不到。')),
        if (sent) ..._sentView(context, h, here) else ..._form(context, h != null),
      ],
    );
  }

  List<Widget> _sentView(BuildContext context, MyHeadcount h, bool here) {
    final app = AppScope.of(context);
    final now = DateTime.now();
    final held = now.isBefore(h.expiresAt);
    final waiting = h.status == HeadcountStatus.onTheWay && held;
    final name = h.centreName ?? widget.centre.name;
    // Rounded up, so "1 more hour" shows until the hold ends
    final hoursLeft = (h.expiresAt.difference(now).inMinutes / 60).ceil().clamp(0, holdPlacesFor.inHours);
    final centre = here ? widget.centre : app.centres.where((x) => x.point.id == h.centreId).firstOrNull?.point;
    final good = waiting || h.status == HeadcountStatus.arrived;
    final s = RiskStyle.of(good ? RiskLevel.normal : null);
    final needs = [for (final n in _chipNeeds) if (h.needs.contains(n)) n == SpecialNeed.other && h.otherNeed.isNotEmpty ? h.otherNeed : _needName(n)];
    final facts = [
      (context.tr('People', 'Orang', '人数'), '${h.total}'),
      if (h.elderly > 0) (context.tr('Aged 60+', 'Berumur 60+', '60岁以上'), '${h.elderly}'),
      if (h.babies > 0) (context.tr('Babies or toddlers', 'Bayi', '婴幼儿'), '${h.babies}'),
      if (h.children > 0) (context.tr('Children', 'Kanak-kanak', '儿童'), '${h.children}'),
      if (h.reducedMobility > 0) (context.tr('Wheelchair or walking aid', 'Kerusi roda atau alat bantu jalan', '轮椅或助行器'), '${h.reducedMobility}'),
      if (h.padUsers > 0) (context.tr('Need sanitary pads', 'Perlu tuala wanita', '需要卫生巾'), '${h.padUsers}'),
      if (h.pets > 0) (context.tr('Pets', 'Haiwan peliharaan', '宠物'), '${h.pets}'),
      if (needs.isNotEmpty) (context.tr('Needs', 'Keperluan', '需要'), needs.join(', ')),
    ];
    return [
      const SizedBox(height: kGap),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: kMargin),
        child: AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              ExcludeSemantics(
                child: CircleAvatar(
                    radius: 20, backgroundColor: s.tint, child: Icon(good ? Icons.check_circle : Icons.info_outline, size: 22, color: s.onTint)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                    key: const ValueKey('headcount-status'),
                    switch (h.status) {
                      HeadcountStatus.onTheWay when !held => context.tr('Not checked in at $name', 'Belum didaftar masuk di $name', '未在$name登记入住'),
                      HeadcountStatus.onTheWay => context.tr('$name expects you', '$name menunggu anda', '$name正等候您'),
                      HeadcountStatus.arrived => context.tr('Checked in at $name', 'Sudah didaftar masuk di $name', '已在$name登记入住'),
                      HeadcountStatus.left => context.tr('$name is not expecting you', '$name tidak menunggu anda', '$name没有在等候您'),
                    },
                    style: context.text.titleLarge),
              ),
            ]),
            if (!here) ...[
              const SizedBox(height: 8),
              Text(context.tr('This is a different centre from the one you opened.', 'Ini pusat yang berlainan daripada yang anda buka.', '这与您打开的中心不同。'),
                  style: context.text.bodyMedium),
            ],
            if (waiting) ...[
              const SizedBox(height: 16),
              ExcludeSemantics(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                      value: hoursLeft / holdPlacesFor.inHours, minHeight: 8, color: s.color, backgroundColor: const Color(0xFFD5DAE0)),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Text(
                switch (h.status) {
                  HeadcountStatus.onTheWay when !held => context.tr(
                      'Your places were held for 6 hours and have been given back. Send again if you are still coming.',
                      'Tempat anda telah ditahan selama 6 jam dan kini dilepaskan. Hantar semula jika anda masih akan datang.',
                      '您的位置已保留 6 小时，现已释放。如仍要前往，请重新发送。'),
                  HeadcountStatus.onTheWay when h.crowded => crowdedText(context),
                  HeadcountStatus.onTheWay => context.tr(
                      'Your places are held for $hoursLeft more ${hoursLeft == 1 ? 'hour' : 'hours'}. Staff will check you in when you arrive.',
                      'Tempat anda ditahan selama $hoursLeft jam lagi. Kakitangan akan mendaftar masuk anda apabila tiba.',
                      '您的位置再保留 $hoursLeft 小时。到达后工作人员会为您登记。'),
                  HeadcountStatus.arrived => context.tr('Please tell the centre staff when you leave.',
                      'Sila maklumkan kakitangan pusat apabila anda keluar.', '离开时请告知中心工作人员。'),
                  HeadcountStatus.left => context.tr('Your places are given back.', 'Tempat anda telah dilepaskan.', '您的位置已释放。'),
                },
                style: context.text.bodyLarge!.copyWith(fontFeatures: AppText.tabular)),
            const SizedBox(height: 8),
            for (final (label, value) in facts)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: Text(label, style: context.text.bodyLarge!.copyWith(color: context.colors.textMuted))),
                  const SizedBox(width: 16),
                  Expanded(
                      child: Text(value,
                          textAlign: TextAlign.end,
                          style: context.text.bodyLarge!.copyWith(fontWeight: FontWeight.w600, fontFeatures: AppText.tabular))),
                ]),
              ),
            if (waiting && centre != null) ...[
              const SizedBox(height: 8),
              FilledButton.icon(
                key: const ValueKey('headcount-route'),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RouteScreen(centre: centre))),
                icon: const Icon(Icons.directions),
                label: Text(context.tr('Show route', 'Tunjuk laluan', '显示路线')),
              ),
            ],
          ]),
        ),
      ),
      const SizedBox(height: kGap),
      GroupCard(children: [
        LinkRow(
          key: const ValueKey('headcount-edit'),
          label: good
              ? context.tr('Change who is coming', 'Tukar siapa yang datang', '更改前往的人')
              : context.tr('Send again', 'Hantar semula', '重新发送'),
          onTap: () => setState(() => _editing = true),
        ),
        // One row for stopping: give the places back while they are held, else clear the old headcount
        if (waiting)
          LinkRow(
            key: const ValueKey('headcount-not-coming'),
            label: context.tr("We're not coming", 'Kami tidak jadi datang', '我们不来了'),
            subtitle: context.tr('Gives your places back', 'Tempat anda dilepaskan', '释放您的位置'),
            last: true,
            onTap: () => saveAndShow(context,
                action: () => app.setHeadcountStatus(HeadcountStatus.left),
                done: context.tr('Your places are given back.', 'Tempat anda telah dilepaskan.', '您的位置已释放。'),
                detail: context.tr('The centre knows you are not coming.', 'Pusat tahu anda tidak datang.', '中心知道您不来了。'),
                undo: () => app.setHeadcountStatus(HeadcountStatus.onTheWay)),
          )
        else
          LinkRow(
            key: const ValueKey('headcount-remove'),
            label: context.tr('Remove my headcount', 'Buang kiraan saya', '移除我的人数登记'),
            last: true,
            onTap: _remove,
          ),
      ]),
    ];
  }

  List<Widget> _form(BuildContext context, bool again) {
    final less = context.tr('Fewer', 'Kurang', '减少');
    final more = context.tr('More', 'Lebih', '增加');
    return [
      NoteText(context.tr('Relief staff use this to prepare beds, food, sanitary pads, diapers and paracetamol.',
          'Kakitangan bantuan menggunakan ini untuk menyediakan katil, makanan, tuala wanita, lampin dan ubat demam.',
          '救援人员会据此准备床位、食物、卫生巾、尿布和退烧药。')),
      const SizedBox(height: kGap),
      GroupCard(children: [
        CountStepper(
          keyPrefix: 'hc-total',
          label: context.tr('People coming', 'Bilangan orang', '前往人数'),
          value: _p.people,
          min: 1,
          max: PublicReportsService.maxPeople,
          lessLabel: less,
          moreLabel: more,
          onChanged: (v) => setState(() {
            _p = _p.copyWith(people: v);
            _fit();
          }),
        ),
      ]),
      SectionHeader(context.tr('Who is coming? (${_p.grouped} of ${_p.people} counted)', 'Siapa yang datang? (${_p.grouped} daripada ${_p.people} dikira)',
          '谁会前往？（已计 ${_p.grouped} / ${_p.people} 人）')),
      GroupCard(children: [
        const SizedBox(height: 8),
        HouseholdGroups.counted(context, _p, key: const ValueKey('hc-counted')),
        ...HouseholdGroups.steppers(context, _p, (next) => setState(() => _p = next.fitted()), keyPrefix: 'hc'),
        Divider(height: 1, color: context.colors.divider),
        HouseholdGroups.padStepper(context, _p, (next) => setState(() => _p = next), keyPrefix: 'hc'),
        Divider(height: 1, color: context.colors.divider),
        CountStepper(
          keyPrefix: 'hc-mobility',
          label: context.tr('Use a wheelchair or walking aid', 'Menggunakan kerusi roda atau alat bantu jalan', '使用轮椅或助行器'),
          value: _p.mobility,
          min: 0,
          max: _p.people,
          lessLabel: less,
          moreLabel: more,
          onChanged: (v) => setState(() => _p = _p.copyWith(mobility: v)),
        ),
      ]),
      SectionHeader(context.tr('Pets and health', 'Haiwan peliharaan dan kesihatan', '宠物和健康')),
      GroupCard(children: [
        CountStepper(
          keyPrefix: 'hc-pets',
          label: context.tr('Pets', 'Haiwan peliharaan', '宠物'),
          value: _p.pets,
          min: 0,
          max: PublicReportsService.maxPets,
          lessLabel: less,
          moreLabel: more,
          onChanged: (v) => setState(() => _p = _p.copyWith(pets: v)),
        ),
      ]),
      SectionHeader(context.tr('What will you need? (choose any)', 'Apa yang anda perlukan? (pilih mana-mana)', '您需要什么？（可多选）')),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: kMargin),
        child: ChoiceBoxes<SpecialNeed>(
          keyPrefix: 'need',
          multiple: true,
          values: _chipNeeds,
          selected: _needs,
          label: _needName,
          onTap: (n) => setState(() => _needs.contains(n) ? _needs.remove(n) : _needs.add(n)),
        ),
      ),
      if (_needs.contains(SpecialNeed.other))
        Padding(
          padding: const EdgeInsets.fromLTRB(kMargin, kGap, kMargin, 0),
          child: TextField(
            key: const ValueKey('need-other-text'),
            controller: _other,
            maxLength: PublicReportsService.maxOtherNeed,
            inputFormatters: safeText(PublicReportsService.maxOtherNeed),
            style: context.text.bodyLarge,
            decoration: InputDecoration(
              labelText: context.tr('Other need (optional)', 'Keperluan lain (pilihan)', '其他需要（可选）'),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(kCardRadius)),
            ),
          ),
        ),
      const SizedBox(height: 16),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: kMargin),
        child: FilledButton(
          key: const ValueKey('headcount-send'),
          onPressed: _sending || !_p.groupsMatch ? null : _send,
          child: Text(_sending
              ? context.tr('Sending…', 'Menghantar…', '正在发送……')
              : again
                  ? context.tr('Send again', 'Hantar semula', '重新发送')
                  : context.tr('Send to this centre', 'Hantar ke pusat ini', '发送给此中心')),
        ),
      ),
      if (again)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: kMargin),
          child: TextButton(onPressed: () => setState(() => _editing = false), child: Text(context.tr('Cancel', 'Batal', '取消'))),
        ),
      MoreInfo(context.tr('Only relief staff for this centre see it. Your location is used to choose a centre if needed, and is not stored. One headcount per phone; sending again replaces it.',
          'Hanya kakitangan bantuan pusat ini yang melihatnya. Lokasi anda digunakan untuk memilih pusat jika perlu dan tidak disimpan. Satu kiraan bagi setiap telefon; menghantar semula menggantikannya.',
          '只有此中心的救援人员能看到。必要时会用您的位置选择中心，但不会保存。每部手机只有一份登记，重新发送会替换旧的。')),
    ];
  }
}
