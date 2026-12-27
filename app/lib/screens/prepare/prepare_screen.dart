import 'package:flood_core/flood_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/result_dialog.dart';
import '../centres/centres_screen.dart' show centreDistance;
import '../../widgets/sos_button.dart';
import '../centres/route_screen.dart';
import 'checklist_steps_screen.dart';
import 'household_screen.dart';
import 'household_setup_screen.dart';

class PrepareScreen extends StatefulWidget {
  const PrepareScreen({super.key});

  @override
  State<PrepareScreen> createState() => _PrepareScreenState();
}

class _PrepareScreenState extends State<PrepareScreen> {
  RiskLevel? _picked; // null follows the area's level

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final now = app.checklistLevel;
    final level = _picked ?? now;
    final items = app.checklist(level);
    final doneCount = items.where((i) => app.done.contains(i.id)).length;
    final area = app.currentArea;
    final areaName = area == null ? '' : (area.station.name.contains(' di ') ? area.station.name.split(' di ').last : area.station.name);
    final danger = level == RiskLevel.danger;
    final urgent = [if (danger) const Padding(padding: EdgeInsets.fromLTRB(kMargin, 16, kMargin, 0), child: DangerActions())];
    void openSteps([int? at]) => Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => at == null ? ChecklistStepsScreen(level: level) : ChecklistStepsScreen(level: level, startAt: at)));
    final startLabel = Text(context.tr('Go step by step', 'Ikut langkah demi langkah'));

    return ListView(
      primary: false,
      padding: EdgeInsets.only(bottom: 24 + MediaQuery.paddingOf(context).bottom),
      children: [
        ScreenTitle(
            context.tr('Prepare', 'Bersedia'),
            subtitle: area == null
                ? context.tr('Save an area to match your checklist to it', 'Simpan kawasan untuk padankan senarai semak')
                : context.tr('$areaName is at ${context.levelName(now)} now', '$areaName kini di tahap ${context.levelName(now)}',
                    '$areaName目前为${context.levelName(now)}'),
        ),
        // At Danger these come first. When only looking at the Danger list they sit below, so the level buttons never jump.
        if (now == RiskLevel.danger) ...urgent,
        Padding(
          padding: const EdgeInsets.fromLTRB(kMargin, kGroupGap, kMargin, 0),
          child: PillSegments<RiskLevel>(
            semanticsLabel: context.tr('Risk level', 'Tahap risiko'),
            values: RiskLevel.values,
            selected: level,
            label: (l) => context.levelName(l),
            colorFor: (l) => RiskStyle.of(l).color,
            onChanged: (l) => setState(() => _picked = l),
          ),
        ),
        if (now != RiskLevel.danger) ...urgent,
        Padding(
          padding: const EdgeInsets.fromLTRB(kMargin, 16, kMargin, 0),
          child: AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  Semantics(header: true, child: Text(context.tr('Your checklist', 'Senarai semak anda', '您的清单'), style: context.text.titleLarge)),
                  Text(context.tr('$doneCount of ${items.length} done', '$doneCount daripada ${items.length} selesai', '已完成 $doneCount / ${items.length}'),
                      style: context.text.bodyLarge!.copyWith(color: context.colors.textMuted, fontFeatures: AppText.tabular)),
                ],
              ),
              const SizedBox(height: 12),
              ProgressSegments(done: doneCount, total: items.length),
              const SizedBox(height: 4),
              for (var i = 0; i < items.length; i++)
                ChecklistRow(
                  item: items[i],
                  done: app.done.contains(items[i].id),
                  showReason: app.householdVisible,
                  last: i == items.length - 1,
                  onToggle: (v) => app.setDone(items[i].id, v),
                  onOpen: () => openSteps(i),
                ),
              const SizedBox(height: 8),
              // SOS is the main button at Danger
              if (danger)
                OutlinedButton(key: const ValueKey('start-steps'), onPressed: openSteps, child: startLabel)
              else
                FilledButton(key: const ValueKey('start-steps'), onPressed: openSteps, child: startLabel),
              if (doneCount > 0) ...[
                const SizedBox(height: 4),
                TextButton(
                  key: const ValueKey('reset-level'),
                  onPressed: () => _reset(context, level),
                  child: Text(context.tr('Clear ticks', 'Kosongkan tanda', '清除勾选')),
                ),
              ],
            ]),
          ),
        ),
        const WayOutCard(),
        const HouseholdSummaryCard(),
        NoteText(context.tr('This checklist does not replace official warnings from JPS and NADMA.',
            'Senarai semak ini tidak menggantikan amaran rasmi JPS dan NADMA.', '此清单不能代替JPS和NADMA的官方警报。')),
      ],
    );
  }

  /// The pop-up has Undo, so it does not ask first
  Future<void> _reset(BuildContext context, RiskLevel level) async {
    final app = AppScope.read(context);
    final before = {...app.done};
    await saveAndShow(context,
        action: () => app.resetLevel(level),
        done: context.tr('All ticks cleared.', 'Semua tanda dikosongkan.', '已清除所有勾选。'),
        detail: context.tr('The ${context.levelName(level)} list starts fresh.', 'Senarai ${context.levelName(level)} bermula semula.', '${context.levelName(level)}清单已重新开始。'),
        undo: () => app.restoreDone(before));
  }
}

class ChecklistRow extends StatelessWidget {
  const ChecklistRow({super.key, required this.item, required this.done, required this.showReason, required this.last, required this.onToggle, required this.onOpen});
  final PrepItem item;
  final bool done;
  final bool showReason;
  final bool last;
  final ValueChanged<bool> onToggle;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: c.divider))),
      child: Row(children: [
        Semantics(
          checked: done,
          label: item.title,
          excludeSemantics: true,
          child: InkWell(
            key: ValueKey('tick-${item.id}'),
            onTap: () => onToggle(!done),
            child: SizedBox(
              width: 48,
              height: 64,
              child: Center(
                child: Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: done ? c.primary : Colors.white,
                    borderRadius: BorderRadius.circular(8),
                    border: done ? null : Border.all(color: const Color(0xFF8A94A0), width: 2),
                  ),
                  child: done ? const Icon(Icons.check, color: Colors.white, size: 20) : null,
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: Semantics(
            button: true,
            hint: context.tr('Open step', 'Buka langkah'),
            child: InkWell(
              onTap: onOpen,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(item.title,
                          style: context.text.bodyLarge!.copyWith(
                            color: done ? c.textMuted : c.text,
                            decoration: done ? TextDecoration.lineThrough : null,
                          )),
                      if (showReason && item.reason != null)
                        Text(item.reason!, style: context.text.bodyMedium!.copyWith(color: c.primary)),
                    ]),
                  ),
                  const Chevron(),
                ]),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

/// SOS first, then the way out, then the one caution that saves lives
class DangerActions extends StatelessWidget {
  const DangerActions({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final near = app.nearestAvailable;
    final s = RiskStyle.of(RiskLevel.danger);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SosButton(),
      if (near != null) ...[
        const SizedBox(height: kGap),
        OutlinedButton.icon(
          key: const ValueKey('danger-route'),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RouteScreen(centre: near.point))),
          icon: const Icon(Icons.directions),
          label: Text(context.tr('Show route to ${near.point.name}', 'Tunjuk laluan ke ${near.point.name}', '显示前往${near.point.name}的路线'),
              maxLines: 2, overflow: TextOverflow.ellipsis),
        ),
      ],
      if (app.dangerRain != null) ...[const SizedBox(height: kGap), DangerRainCard(app.dangerRain!)],
      const SizedBox(height: kGap),
      Container(
        key: const ValueKey('advice-danger.call'),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: s.tint, borderRadius: BorderRadius.circular(kCardRadius)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ExcludeSemantics(child: Icon(Icons.warning, color: s.onTint, size: 28)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(context.tr('Do not walk or drive through flood water', 'Jangan berjalan atau memandu meredah air banjir', '切勿涉水步行或驾车'),
                  style: context.text.titleMedium!.copyWith(color: s.onTint)),
              const SizedBox(height: 4),
              Text(
                  context.tr('If you cannot leave, call 999. Go to the highest floor with your phone and wait. Do not go into a closed attic.',
                      'Jika tidak dapat keluar, hubungi 999. Naik ke tingkat paling atas dengan telefon dan tunggu. Jangan masuk ke loteng tertutup.',
                      '如果无法离开，请拨打999。带上手机前往最高楼层等待。不要进入封闭的阁楼。'),
                  style: context.text.bodyMedium!.copyWith(color: s.onTint)),
            ]),
          ),
        ]),
      ),
    ]);
  }
}

class BringList extends StatelessWidget {
  const BringList({super.key, required this.item});
  final PrepItem item;

  @override
  Widget build(BuildContext context) => Column(key: ValueKey('bring-${item.id}'), crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(context.tr('What to bring', 'Apa yang perlu dibawa', '需要携带的物品'), style: context.text.titleMedium!.copyWith(color: context.colors.primary)),
        const SizedBox(height: 4),
        for (final b in item.bring)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ExcludeSemantics(child: Text('•  ', style: context.text.bodyLarge)),
              Expanded(child: Text(b, style: context.text.bodyLarge)),
            ]),
          ),
      ]);
}

class HouseholdSummaryCard extends StatelessWidget {
  const HouseholdSummaryCard({super.key});

  String _transport(BuildContext context, Transport t) => switch (t) {
        Transport.ownCar => context.tr('own car', 'kereta sendiri', '自己的汽车'),
        Transport.motorcycle => context.tr('motorcycle', 'motosikal', '摩托车'),
        Transport.lift => context.tr('lift from family or neighbour', 'tumpang keluarga atau jiran', '搭家人或邻居的车'),
        Transport.none => context.tr('no transport', 'tiada kenderaan', '没有交通工具'),
      };

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.profile;
    final shown = app.householdVisible;
    final details = p == null
        ? const <String>[]
        : [
            if (p.elderly > 0) context.tr('${p.elderly} aged 60+', '${p.elderly} berumur 60+', '${p.elderly} 名60岁以上'),
            if (p.babies > 0) context.tr('${p.babies} baby or toddler', '${p.babies} bayi', '${p.babies} 名婴幼儿'),
            if (p.children > 0) context.tr('${p.children} ${p.children == 1 ? 'child' : 'children'}', '${p.children} kanak-kanak', '${p.children} 名儿童'),
            if (p.mobility > 0)
              context.tr('${p.mobility} with wheelchair or walking aid', '${p.mobility} dengan kerusi roda atau alat bantu jalan', '${p.mobility} 人使用轮椅或助行器'),
            if (p.pets > 0) context.tr('${p.pets} ${p.pets == 1 ? 'pet' : 'pets'}', '${p.pets} haiwan peliharaan', '${p.pets} 只宠物'),
            _transport(context, p.transport),
          ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionHeader(context.tr('Your household', 'Isi rumah anda')),
      GroupCard(children: [
        if (p == null)
          LinkRow(
            key: const ValueKey('setup-household'),
            icon: Icons.family_restroom,
            label: context.tr('Set up household', 'Isi maklumat isi rumah'),
            subtitle: context.tr('Get a checklist made for you', 'Dapatkan senarai semak khas untuk anda', '获取为您定制的清单'),
            last: true,
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const HouseholdSetupScreen())),
          )
        else
          LinkRow(
            key: ValueKey(shown ? 'edit-household' : 'show-household'),
            icon: shown ? Icons.family_restroom : Icons.lock_outline,
            label: context.tr('${p.people} ${p.people == 1 ? 'person' : 'people'}', '${p.people} orang', '${p.people} 人'),
            subtitle: shown ? details.join(', ') : context.tr('Details hidden for privacy', 'Butiran disembunyikan untuk privasi'),
            last: true,
            onTap: () async {
              await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const HouseholdScreen()));
              await app.refreshHouseholdVisibility();
            },
          ),
      ]),
    ]);
  }
}

class WayOutCard extends StatelessWidget {
  const WayOutCard({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final near = app.nearestAvailable;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionHeader(context.tr('Your way out', 'Jalan keluar anda')),
      GroupCard(children: [
        if (near == null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(context.tr('No relief centre with space found nearby.', 'Tiada pusat pemindahan dengan ruang berdekatan.'), style: context.text.bodyLarge),
          )
        else
          LinkRow(
            key: const ValueKey('wayout-directions'),
            icon: Icons.directions,
            label: near.point.name,
            subtitle: centreDistance(context, app, near),
            last: true,
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RouteScreen(centre: near.point))),
          ),
      ]),
      // Only for people without their own transport, who need to ask early
      if (app.profile?.needsHelpToLeave ?? false)
        NoteText(context.tr('Ask your driver early. If no one can take you, call 999.', 'Minta pemandu anda awal. Jika tiada sesiapa, hubungi 999.',
            '请尽早联系司机。如果没人能接您，请拨打999。')),
    ]);
  }
}
