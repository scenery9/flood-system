import 'package:flood_core/flood_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/skeleton.dart';
import '../../widgets/result_dialog.dart';
import 'news_reports_section.dart';
import 'station_detail_screen.dart';

enum _Show { ongoing, settled }

typedef _Floods = ({List<FloodEvent> events, DateTime? checked});

/// The list is read twice a day, so a day without a read means checks were missed
const _outOfDateAfter = Duration(hours: 24);

Future<_Floods>? _read(FloodEventSource? s) => s == null
    ? null
    : (s.events(), s.lastChecked()).wait.then((r) => (events: r.$1, checked: r.$2));

class FloodEventsScreen extends StatefulWidget {
  const FloodEventsScreen({super.key});

  @override
  State<FloodEventsScreen> createState() => _FloodEventsScreenState();
}

class _FloodEventsScreenState extends State<FloodEventsScreen> {
  Future<_Floods>? _load;
  Future<NewsList>? _news;
  _Show _show = _Show.ongoing;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final deps = AppScope.of(context).deps;
    _load ??= _read(deps.floodEvents);
    _news ??= deps.newsReports?.latest();
  }

  Future<void> _reload() async {
    final deps = AppScope.of(context).deps;
    final f = _read(deps.floodEvents), n = deps.newsReports?.latest();
    setState(() { _load = f; _news = n; });
    try {
      await f;
    } catch (_) {} // shown by the FutureBuilder
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Ongoing floods', 'Banjir semasa', '正在发生的水灾'))),
      body: SafeArea(
        top: false,
        child: RefreshIndicator(
          onRefresh: _reload,
          child: FutureBuilder<_Floods>(
            future: _load,
            builder: (context, snap) {
              final loading = snap.connectionState == ConnectionState.waiting && snap.data == null;
              final all = snap.data?.events ?? const <FloodEvent>[];
              final checked = snap.data?.checked;
              final outOfDate =
                  snap.data != null && (checked == null || DateTime.now().difference(checked) > _outOfDateAfter);
              final ongoing = [for (final e in all) if (e.ongoing) e];
              final settled = [for (final e in all) if (!e.ongoing) e]
                ..sort((a, b) => b.settledAt!.compareTo(a.settledAt!));
              final list = _show == _Show.ongoing ? ongoing : settled;
              return ListView(
                padding: const EdgeInsets.only(bottom: 32),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(kMargin, 12, kMargin, 0),
                    child: PillSegments<_Show>(
                      key: const ValueKey('floods-show'),
                      values: _Show.values,
                      selected: _show,
                      // No number until the list has loaded or when it is out of date, so it never says 0 wrongly
                      label: (v) {
                        final n = snap.data == null || (v == _Show.ongoing && outOfDate) ? '' : ' (${(v == _Show.ongoing ? ongoing : settled).length})';
                        return v == _Show.ongoing ? context.tr('Ongoing$n', 'Semasa$n', '进行中$n') : context.tr('Settled$n', 'Selesai$n', '已结束$n');
                      },
                      onChanged: (v) => setState(() => _show = v),
                    ),
                  ),
                  if (app.deps.floodEvents == null)
                    NoteText(context.tr('Flood reports are not set up in this version of the app.',
                        'Laporan banjir belum disediakan dalam versi aplikasi ini.', '此版本的应用尚未设置水灾报告。'))
                  else
                    LoadingFade(
                      loading: loading,
                      child: loading
                          ? const Padding(padding: EdgeInsets.only(top: 16), child: SkeletonList(rows: 4, dot: true))
                          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                              if (snap.hasError)
                                NoteText(context.tr('Could not load flood reports. Pull down to try again.',
                                    'Laporan banjir tidak dapat dimuatkan. Tarik ke bawah untuk cuba lagi.', '无法载入水灾报告。下拉重试。'))
                              else ...[
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(kMargin, 12, kMargin, 12),
                                  child: _LastChecked(checked, outOfDate: outOfDate),
                                ),
                                if (list.isEmpty && _show == _Show.ongoing && outOfDate)
                                  const SizedBox.shrink()
                                else if (list.isEmpty)
                                  GroupCard(children: [
                                    Padding(
                                      padding: const EdgeInsets.symmetric(vertical: 16),
                                      child: Text(
                                          _show == _Show.ongoing
                                              ? context.tr('No floods reported by JKR right now.', 'Tiada banjir dilaporkan oleh JKR sekarang.', '目前 JKR 没有报告水灾。')
                                              : context.tr('No settled floods yet.', 'Belum ada banjir yang selesai.', '暂无已结束的水灾。'),
                                          style: context.text.bodyLarge),
                                    ),
                                  ])
                                else
                                  GroupCard(children: [
                                    for (var i = 0; i < list.length; i++) _EventRow(event: list[i], last: i == list.length - 1),
                                  ]),
                              ],
                            ]),
                    ),
                  if (_news case final news? when _show == _Show.ongoing) NewsReportsSection(news: news),
                  MoreInfo(context.tr(
                      'From JKR\'s road disaster reports (bencana.jkr.gov.my), checked about twice a day. A flood counts as settled when JKR marks it completed or takes the notice down, or 8 days after the rivers nearby fall back to Alert or lower. News reports are found by a script about every 3 hours. It looks for floods within 5 km of a river station in Selangor and Melaka, so it can miss a flood or show an older one.',
                      'Daripada laporan bencana jalan JKR (bencana.jkr.gov.my), disemak kira-kira dua kali sehari. Banjir dikira selesai apabila JKR menandakannya selesai atau menurunkan notis, atau 8 hari selepas sungai berdekatan turun ke Waspada atau lebih rendah. Laporan berita dicari oleh skrip kira-kira setiap 3 jam. Skrip mencari banjir dalam 5 km dari stesen sungai di Selangor dan Melaka, jadi ia mungkin terlepas banjir atau memaparkan banjir lama.',
                      '来自 JKR 道路灾害报告（bencana.jkr.gov.my），大约每天检查两次。当 JKR 标记完成或撤下通告，或附近河流回落到警戒或以下 8 天后，水灾视为已结束。新闻报道由程序约每 3 小时查找一次，范围是雪兰莪和马六甲河流站 5 公里内的水灾，因此可能遗漏水灾或显示较早的水灾。')),
                  if (!app.deps.liveData && app.deps.floodEvents != null)
                    NoteText(context.tr('Practice examples: this version is not connected to live data.',
                        'Contoh latihan: versi ini tidak disambungkan ke data langsung.', '练习示例：此版本未连接实时数据。')),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _LastChecked extends StatelessWidget {
  const _LastChecked(this.time, {required this.outOfDate});
  final DateTime? time;
  final bool outOfDate;

  @override
  Widget build(BuildContext context) {
    final t = time;
    if (t == null) {
      return AmberBanner(context.tr('Flood reports have not been checked yet. There may be floods not shown here.',
          'Laporan banjir belum disemak. Mungkin ada banjir yang tidak dipaparkan di sini.', '尚未检查水灾报告。可能有水灾未在此显示。'));
    }
    final when = dayClock(context, t);
    if (outOfDate) {
      return AmberBanner(context.tr(
          'Flood reports may be out of date. Last checked $when. There may be new floods not shown here.',
          'Laporan banjir mungkin sudah lama. Kali terakhir disemak $when. Mungkin ada banjir baharu yang tidak dipaparkan di sini.',
          '水灾报告可能已过时。上次检查：$when。可能有新的水灾未在此显示。'));
    }
    return Text(context.tr('Last checked $when', 'Kali terakhir disemak $when', '上次检查：$when'),
        key: const ValueKey('floods-checked'),
        style: context.text.bodyMedium!.copyWith(color: context.colors.textMuted, fontFeatures: AppText.tabular));
  }
}

String _place(FloodEvent e) => [e.road, e.district].whereType<String>().where((s) => s.trim().isNotEmpty).join(', ');

String _date(BuildContext context, DateTime t) => MaterialLocalizations.of(context).formatShortMonthDay(t.toLocal());

String _situation(BuildContext context, String s) => switch (s) {
      'Water Rising' => context.tr('Water rising', 'Air naik', '水位上涨'),
      'Water Receding' => context.tr('Water going down', 'Air surut', '水位下降'),
      _ => s,
    };

String _settledWhy(BuildContext context, FloodEvent e) => switch (e.settledReason) {
      SettledReason.jkrCompleted => context.tr('JKR marked it completed', 'JKR menandakannya selesai', 'JKR 已标记完成'),
      SettledReason.jkrRemoved => context.tr('JKR took the notice down', 'JKR menurunkan notis', 'JKR 已撤下通告'),
      SettledReason.riversNormal => context.tr('Rivers nearby stayed at Alert or lower for 8 days',
          'Sungai berdekatan kekal pada Waspada atau lebih rendah selama 8 hari', '附近河流保持在警戒或以下达 8 天'),
      null => context.tr('Settled', 'Selesai', '已结束'),
    };

class _EventRow extends StatelessWidget {
  const _EventRow({required this.event, required this.last});
  final FloodEvent event;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final e = event, c = context.colors;
    final peak = e.peakLevel;
    final age = DateTime.now().difference(e.occurredAt);
    return Semantics(
      button: true,
      child: InkWell(
        key: ValueKey('flood-${e.id}'),
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => FloodEventScreen(event: e))),
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: c.divider))),
          child: Row(children: [
            if (peak != null)
              KeyedSubtree(
                key: const ValueKey('flood-peak'),
                child: RiskDot(peak,
                    label: context.tr('River peak: ${context.levelName(peak)}', 'Puncak sungai: ${context.levelName(peak)}', '河流最高：${context.levelName(peak)}')),
              )
            else
              // No river reading nearby, so no level colour
              CircleAvatar(radius: 20, backgroundColor: c.primaryTint, child: Icon(Icons.flood_outlined, size: 22, color: c.primary)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_place(e).isEmpty ? context.tr('Flood', 'Banjir', '水灾') : _place(e), style: context.text.titleMedium),
                const SizedBox(height: 2),
                Text(
                    [
                      e.ongoing
                          ? context.tr('Reported ${formatAge(context, age)}', 'Dilaporkan ${formatAge(context, age)}', '报告于 ${formatAge(context, age)}')
                          : context.tr('Settled ${_date(context, e.settledAt!)}', 'Selesai ${_date(context, e.settledAt!)}', '结束于 ${_date(context, e.settledAt!)}'),
                      if (peak != null)
                        context.tr('river reached ${context.levelName(peak)}', 'sungai mencapai ${context.levelName(peak)}', '河流曾达${context.levelName(peak)}'),
                      if (e.depthM != null && e.depthM! > 0) context.tr('${metres(e.depthM!)} deep', 'dalam ${metres(e.depthM!)}', '水深 ${metres(e.depthM!)}'),
                      if (e.ongoing && e.situation != null) _situation(context, e.situation!).toLowerCase(),
                    ].join(', '),
                    style: context.text.bodyMedium!.copyWith(fontFeatures: AppText.tabular)),
              ]),
            ),
            const Chevron(),
          ]),
        ),
      ),
    );
  }
}


class FloodEventScreen extends StatelessWidget {
  const FloodEventScreen({super.key, required this.event});
  final FloodEvent event;

  @override
  Widget build(BuildContext context) {
    final e = event;
    final by = e.settlesBy;
    return SubPage(
      title: context.tr('Flood', 'Banjir', '水灾'),
      children: [
        SectionHeader(_place(e).isEmpty ? context.tr('Place', 'Tempat', '地点') : _place(e)),
        GroupCard(children: [
          _Line(context.tr('Status', 'Status', '状态'),
              e.ongoing ? context.tr('Ongoing', 'Sedang berlaku', '进行中') : '${context.tr('Settled', 'Selesai', '已结束')} · ${_settledWhy(context, e)}',
              key: const ValueKey('flood-status')),
          _Line(context.tr('Reported', 'Dilaporkan', '报告时间'), readingTime(context, e.occurredAt)),
          if (e.settledAt != null) _Line(context.tr('Settled', 'Selesai', '结束时间'), readingTime(context, e.settledAt!)),
          if (e.ongoing && by != null)
            _Line(context.tr('Settles by', 'Selesai menjelang', '预计结束'), _date(context, by),
                note: context.tr('If the rivers nearby stay at Alert or lower', 'Jika sungai berdekatan kekal pada Waspada atau lebih rendah',
                    '若附近河流保持在警戒或以下')),
          if (e.situation != null) _Line(context.tr('Water', 'Air', '水位'), _situation(context, e.situation!)),
          if (e.depthM != null && e.depthM! > 0) _Line(context.tr('Deepest reported', 'Paling dalam dilaporkan', '最深报告'), metres(e.depthM!)),
          if (e.roadStatus != null) _Line(context.tr('Road', 'Jalan', '道路'), e.roadStatus!),
          if (e.state != null) _Line(context.tr('State', 'Negeri', '州'), e.state!),
          if (e.reports > 1) _Line(context.tr('Reports', 'Laporan', '报告数'), '${e.reports}', last: true),
        ]),
        SectionHeader(context.tr('Rivers nearby (within 15 km)', 'Sungai berdekatan (dalam 15 km)', '附近河流（15 公里内）')),
        if (e.rivers.isEmpty)
          NoteText(context.tr('No JPS river station within 15 km, so the 8 days count from the report.',
              'Tiada stesen sungai JPS dalam 15 km, jadi 8 hari dikira dari laporan.', '15 公里内没有 JPS 河流站，因此 8 天从报告时起算。'))
        else
          GroupCard(children: [
            for (var i = 0; i < e.rivers.length; i++) _RiverRow(river: e.rivers[i], last: i == e.rivers.length - 1),
          ]),
        MoreInfo(context.tr(
            'Settled 8 days after the rivers nearby fall back to Alert or lower: floods last about 8 days at the middle of the range, longer in the tropics (Campo et al. 2026, doi:10.1029/2025RG000885), and water can stay on the land after the river drops (Tull & Passalacqua 2025, doi:10.1029/2024WR038582).',
            'Selesai 8 hari selepas sungai berdekatan turun ke Waspada atau lebih rendah: banjir biasanya berlangsung kira-kira 8 hari, lebih lama di kawasan tropika (Campo et al. 2026, doi:10.1029/2025RG000885), dan air boleh kekal di darat selepas paras sungai turun (Tull & Passalacqua 2025, doi:10.1029/2024WR038582).',
            '附近河流回落到警戒或以下 8 天后视为结束：水灾一般持续约 8 天，热带地区更久（Campo 等 2026，doi:10.1029/2025RG000885），河水回落后地面仍可能积水（Tull & Passalacqua 2025，doi:10.1029/2024WR038582）。')),
      ],
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.value, {super.key, this.note, this.last = false});
  final String label;
  final String value;
  final String? note;
  final bool last;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: context.colors.divider))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 2, child: Text(label, style: context.text.bodyMedium)),
          const SizedBox(width: 12),
          Expanded(
            flex: 3,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(value, style: context.text.bodyLarge),
              if (note != null) Text(note!, style: context.text.bodyMedium),
            ]),
          ),
        ]),
      );
}

class _RiverRow extends StatelessWidget {
  const _RiverRow({required this.river, required this.last});
  final FloodEventRiver river;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final r = river;
    final km = r.distanceKm;
    final c = context.colors;
    final known = AppScope.of(context).statusOf(r.code) != null;
    final body = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('${r.name ?? r.code}${km == null ? '' : ' · ${km.toStringAsFixed(1)} km'}',
          style: context.text.bodyLarge!.copyWith(fontWeight: FontWeight.w600)),
      const SizedBox(height: 6),
      if (r.latestM != null)
        Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text(context.tr('Now ${metres(r.latestM!)}', 'Kini ${metres(r.latestM!)}', '现在 ${metres(r.latestM!)}'),
              style: context.text.bodyLarge!.copyWith(fontFeatures: AppText.tabular)),
          if (r.latestLevel != null) StatusPill.risk(context, r.latestLevel),
        ]),
      if (r.peakM != null)
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(
              context.tr('Highest ${metres(r.peakM!)}', 'Tertinggi ${metres(r.peakM!)}', '最高 ${metres(r.peakM!)}'),
              style: context.text.bodySmall!.copyWith(color: c.textMuted, fontFeatures: AppText.tabular)),
        ),
      if (r.peakM == null && r.latestM == null)
        Text(context.tr('No readings kept for this flood', 'Tiada bacaan disimpan untuk banjir ini', '此次水灾没有保存读数'), style: context.text.bodyMedium),
    ]);
    return Semantics(
      button: known,
      child: InkWell(
        key: ValueKey('flood-river-${r.code}'),
        onTap: known
            ? () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => StationDetailScreen(stationId: r.code)))
            : null,
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: c.divider))),
          child: Row(children: [Expanded(child: body), if (known) const Chevron()]),
        ),
      ),
    );
  }
}
