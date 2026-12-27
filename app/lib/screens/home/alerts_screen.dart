import 'package:flood_core/flood_core.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/result_dialog.dart';
import '../more/info_screens.dart';
import 'station_detail_screen.dart';

String alertWhy(BuildContext context, ActiveAlert a) {
  final km = a.status.distanceKm;
  return switch (a.why) {
    AlertWhy.myLevel => context.tr('Your river level alert', 'Amaran paras sungai anda', '您设的河水位警报'),
    AlertWhy.saved => context.tr('Saved area', 'Kawasan disimpan', '已保存地区'),
    AlertWhy.nearest => context.tr('Nearest to you', 'Paling dekat dengan anda', '离您最近'),
    AlertWhy.nearby => km == null
        ? context.tr('Near you', 'Berdekatan anda', '在您附近')
        : context.tr('${km.toStringAsFixed(1)} km from you', '${km.toStringAsFixed(1)} km dari anda', '距您 ${km.toStringAsFixed(1)} 公里'),
  };
}

/// One row per station in the user's order (new ones on top), then what the AI expects.
class AlertsScreen extends StatelessWidget {
  const AlertsScreen({super.key});

  /// Rows shown before "View all"
  static const shortList = 5;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final a = app.alerts;
    final now = app.alertsNow;
    final level = app.settings.notificationThreshold;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Alerts', 'Amaran', '警报')), actions: [
        HelpButton(context.tr(
            'No setup needed. You get alerts for your saved areas, the station nearest you and stations within 10 km, from ${context.levelName(level)} level. River level alerts you set on any station show here too.',
            'Tiada tetapan diperlukan. Anda menerima amaran untuk kawasan disimpan, stesen paling dekat dan stesen dalam 10 km, mulai tahap ${context.levelName(level)}. Amaran paras sungai yang anda tetapkan pada mana-mana stesen juga dipaparkan di sini.',
            '无需设置。您会收到已保存地区、离您最近的测站及 10 公里内测站的警报（${context.levelName(level)}及以上）。您在任何测站设的河水位警报也会显示在这里。')),
        const SizedBox(width: 4),
      ]),
      body: SafeArea(
        top: false,
        child: RefreshIndicator(
          onRefresh: app.refresh,
          child: ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              if (app.locationIssue != null)
                NoteText(context.tr('Location is off, so only your saved areas are checked.',
                    'Lokasi dimatikan, jadi hanya kawasan disimpan anda disemak.', '定位已关闭，因此只检查已保存地区。')),
              SectionHeader(context.tr('Now', 'Sekarang', '目前')),
              if (now.isEmpty)
                GroupCard(children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Text(context.tr('No alerts right now.', 'Tiada amaran sekarang.', '目前没有警报。'), style: context.text.bodyLarge),
                  ),
                ])
              else ...[
                const Padding(padding: EdgeInsets.fromLTRB(kMargin, 0, kMargin, 12), child: RiskLegend()),
                AlertList(shown: now.take(AlertsScreen.shortList).toList(), all: now),
                if (now.length > AlertsScreen.shortList)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: GroupCard(children: [
                      LinkRow(
                        key: const ValueKey('alerts-view-all'),
                        label: context.tr('View all (${now.length})', 'Lihat semua (${now.length})', '查看全部（${now.length}）'),
                        last: true,
                        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AllAlertsScreen())),
                      ),
                    ]),
                  ),
                const AlertListHint(),
              ],
              const RestoreAlertsButton(),
              if (a.expected.isNotEmpty) ...[
                SectionHeader(context.tr('Expected in the next 3 hours · AI forecast', 'Dijangka dalam 3 jam · ramalan AI', '未来 3 小时预计 · AI预测')),
                GroupCard(children: [
                  for (var i = 0; i < a.expected.length; i++)
                    AlertRow(alert: a.expected[i], expected: true, last: i == a.expected.length - 1),
                ]),
                NoteText(context.tr('This is a computer prediction, not an official warning.', 'Ini ramalan komputer, bukan amaran rasmi.',
                    '这是电脑预测，不是官方警报。')),
              ],
              SectionHeader(context.tr('Settings', 'Tetapan', '设置')),
              GroupCard(children: [
                LinkRow(
                  key: const ValueKey('alerts-notify-from'),
                  label: context.tr('Notify me from', 'Beritahu saya mulai'),
                  value: context.levelName(level),
                  last: true,
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const NotifyLevelScreen())),
                ),
              ]),
              NoteText(app.deps.liveData
                  ? context.tr('JPS readings, checked every 15 minutes. Not an official warning; follow JPS and NADMA.',
                      'Bacaan JPS, disemak setiap 15 minit. Bukan amaran rasmi; ikut JPS dan NADMA.', 'JPS读数，每15分钟检查一次。不是官方警报，请听从JPS和NADMA。')
                  : context.tr('Sample data. Not an official warning.', 'Data contoh. Bukan amaran rasmi.')),
            ],
          ),
        ),
      ),
    );
  }
}

/// Every "Now" alert, with the same move and remove actions.
class AllAlertsScreen extends StatelessWidget {
  const AllAlertsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final now = AppScope.of(context).alertsNow;
    return SubPage(
      title: context.tr('All alerts', 'Semua amaran', '全部警报'),
      children: [
        const SizedBox(height: 8),
        if (now.isEmpty)
          NoteText(context.tr('No alerts right now.', 'Tiada amaran sekarang.', '目前没有警报。'))
        else ...[
          const Padding(padding: EdgeInsets.fromLTRB(kMargin, 0, kMargin, 12), child: RiskLegend()),
          AlertList(shown: now, all: now),
          const AlertListHint(),
        ],
        const RestoreAlertsButton(),
      ],
    );
  }
}

class AlertListHint extends StatelessWidget {
  const AlertListHint({super.key});

  @override
  Widget build(BuildContext context) => NoteText(context.tr(
      'Press and hold an alert to move it. Swipe it left to remove it from this list.',
      'Tekan lama amaran untuk mengalihnya. Leret ke kiri untuk membuangnya dari senarai ini.',
      '长按警报可移动。向左滑动可从此列表移除。'));
}

/// Shown only while some removed alerts are still active
class RestoreAlertsButton extends StatelessWidget {
  const RestoreAlertsButton({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final n = app.removedAlerts;
    if (n == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: kMargin),
      child: TextButton.icon(
        key: const ValueKey('alerts-restore'),
        onPressed: app.restoreAlerts,
        icon: const Icon(Icons.undo),
        label: Text(context.tr('Show removed alerts ($n)', 'Tunjuk amaran yang dibuang ($n)', '显示已移除的警报（$n）')),
      ),
    );
  }
}

/// [shown] can be the first few of [all]; a move keeps the rest after them.
class AlertList extends StatelessWidget {
  const AlertList({super.key, required this.shown, required this.all});
  final List<ActiveAlert> shown;
  final List<ActiveAlert> all;

  Future<void> _remove(BuildContext context, ActiveAlert a) async {
    final app = AppScope.read(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(d.tr('Remove this alert?', 'Buang amaran ini?', '移除此警报？')),
        content: Text(
            d.tr('${a.status.station.name} is hidden from this list until the river reaches a higher level. Notifications on your phone do not change.',
                '${a.status.station.name} disembunyikan dari senarai ini sehingga sungai mencapai tahap lebih tinggi. Pemberitahuan pada telefon anda tidak berubah.',
                '${a.status.station.name} 会从此列表隐藏，直到河水升到更高等级。手机通知不变。'),
            style: d.text.bodyLarge),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: Text(d.tr('Cancel', 'Batal', '取消'))),
          FilledButton(
            key: const ValueKey('alert-remove-confirm'),
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFA8221A)),
            onPressed: () => Navigator.of(d).pop(true),
            child: Text(d.tr('Remove', 'Buang', '移除')),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final id = a.status.station.id;
    await saveAndShow(context,
        action: () => app.removeAlert(a),
        done: context.tr('Alert removed.', 'Amaran dibuang.', '已移除警报。'),
        detail: context.tr('${a.status.station.name} is off this list until the river rises more.',
            '${a.status.station.name} tiada dalam senarai ini sehingga sungai naik lagi.', '${a.status.station.name}会暂时不在列表中，直到河水再上涨。'),
        undo: () => app.unhideAlert(id));
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: kMargin),
      child: AppCard(
        padding: EdgeInsets.zero,
        // Screen readers get move up and down actions from the list
        child: ReorderableListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          itemCount: shown.length,
          proxyDecorator: (child, _, animation) => AnimatedBuilder(
            animation: animation,
            builder: (context, child) => Material(
              elevation: 6 * animation.value,
              color: c.surface,
              borderRadius: BorderRadius.circular(16),
              child: child,
            ),
            child: child,
          ),
          onReorderItem: (from, to) {
            final ids = [for (final a in shown) a.status.station.id];
            ids.insert(to, ids.removeAt(from));
            app.reorderAlerts([...ids, for (final a in all.skip(shown.length)) a.status.station.id]);
          },
          itemBuilder: (context, i) {
            final a = shown[i];
            return ReorderableDelayedDragStartListener(
              key: ValueKey('alert-item-${a.status.station.id}'),
              index: i,
              child: Semantics(
                customSemanticsActions: {
                  CustomSemanticsAction(label: context.tr('Remove', 'Buang', '移除')): () => _remove(context, a),
                },
                child: Dismissible(
                  key: ValueKey('alert-swipe-${a.status.station.id}'),
                  direction: DismissDirection.endToStart,
                  background: Container(
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.only(right: 20),
                    color: const Color(0xFFA8221A),
                    child: const Icon(Icons.delete_outline, color: Colors.white),
                  ),
                  // The list drops the row itself once saved, so the swipe never removes it here
                  confirmDismiss: (_) async {
                    await _remove(context, a);
                    return false;
                  },
                  child: AlertRow(alert: a, last: i == shown.length - 1),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Colour icon, then name and reason, then time at the right end.
class AlertRow extends StatelessWidget {
  const AlertRow({super.key, required this.alert, required this.last, this.expected = false});
  final ActiveAlert alert;
  final bool last;
  final bool expected;

  @override
  Widget build(BuildContext context) {
    final s = alert.status;
    final f = alert.forecast;
    final c = context.colors;
    final arrow = f == null
        ? ''
        : switch (f.trend) {
            Trend.rising => context.tr(' · rising', ' · meningkat', ' · 上涨中'),
            Trend.falling => context.tr(' · falling', ' · menurun', ' · 下降中'),
            Trend.steady => context.tr(' · steady', ' · stabil', ' · 平稳'),
          };
    final line = expected
        ? '${alertWhy(context, alert)} · ${context.tr('now ${context.levelName(s.isActionable ? s.level : null)}', 'kini ${context.levelName(s.isActionable ? s.level : null)}', '目前${context.levelName(s.isActionable ? s.level : null)}')}'
        : '${alertWhy(context, alert)}$arrow';
    final levelLabel = expected
        ? context.tr('${context.levelName(alert.level)} expected', '${context.levelName(alert.level)} dijangka', '预计${context.levelName(alert.level)}')
        : context.levelName(alert.level);
    return Material(
      color: c.surface,
      child: InkWell(
        key: ValueKey('alert-${s.station.id}'),
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => StationDetailScreen(stationId: s.station.id))),
        child: Container(
          constraints: const BoxConstraints(minHeight: 72),
          padding: const EdgeInsets.fromLTRB(16, 10, 4, 10),
          decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: c.divider))),
          child: Row(children: [
            RiskDot(alert.level, label: levelLabel),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(s.station.name, style: context.text.titleMedium),
                const SizedBox(height: 2),
                Text(line, style: context.text.bodyMedium!.copyWith(color: c.textMuted)),
              ]),
            ),
            if (!expected) ...[
              const SizedBox(width: 8),
              Text(formatAge(context, s.age), style: context.text.bodySmall!.copyWith(color: c.textMuted, fontFeatures: AppText.tabular)),
            ],
            const Chevron(),
          ]),
        ),
      ),
    );
  }
}
