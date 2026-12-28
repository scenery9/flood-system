import 'dart:async';

import 'package:flood_core/flood_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../app/forecast_text.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/no_forecast_note.dart';
import '../../widgets/level_bar.dart';
import '../../widgets/result_dialog.dart';
import '../../widgets/share_sheet.dart';
import 'area_chance.dart';
import 'forecast_why_screen.dart';

class StationDetailScreen extends StatefulWidget {
  const StationDetailScreen({super.key, required this.stationId});
  final String stationId;

  @override
  State<StationDetailScreen> createState() => _StationDetailScreenState();
}

class _StationDetailScreenState extends State<StationDetailScreen> {
  bool? _followed;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _followed ??= AppScope.read(context).isSaved(widget.stationId);
  }

  /// Short "Saved" or "Removed" on the button itself, then its normal label
  String? _flash;
  Timer? _flashTimer;

  void _show(String text) {
    _flashTimer?.cancel();
    setState(() => _flash = text);
    _flashTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _flash = null);
    });
  }

  @override
  void dispose() {
    _flashTimer?.cancel();
    super.dispose();
  }

  Future<void> _toggle() async {
    final app = AppScope.read(context);
    final host = dialogHost(context);
    final saved = context.tr('Saved ✓', 'Disimpan ✓', '已保存 ✓');
    final removed = context.tr('Removed ✓', 'Dibuang ✓', '已移除 ✓');
    if (_followed == true) {
      await app.unfollow(widget.stationId);
      if (!mounted) return;
      setState(() => _followed = false);
      _show(removed);
    } else {
      final limit = context.tr('You can save up to ${FollowedAreasService.maxAreas} areas. Remove one first.',
          'Anda boleh simpan sehingga ${FollowedAreasService.maxAreas} kawasan. Buang satu dahulu.',
          '最多只能保存 ${FollowedAreasService.maxAreas} 个地区，请先移除一个。');
      final gone = context.tr('This station no longer exists.', 'Stesen ini tiada lagi.', '此测站已不存在。');
      final error = await app.follow(widget.stationId);
      if (!mounted) return;
      setState(() => _followed = error == null);
      if (error == null) {
        _show(saved);
      } else if (host.mounted) {
        await showProblem(host, error == FollowError.limit ? limit : gone);
      }
    }
  }

  /// The station's own heights as buttons, nothing to type
  Future<void> _chooseLevel(StationStatus s) async {
    final app = AppScope.read(context);
    final current = app.heights[s.station.id];
    final choice = await showModalBottomSheet<_LevelPick>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _LevelSheet(status: s, currentM: current),
    );
    if (choice == null || !mounted) return;
    final id = s.station.id;
    Future<void> putBack() async => current == null ? app.removeHeightAlert(id) : app.setHeightAlert(id, current);
    if (choice.remove) {
      await saveAndShow(context,
          action: () => app.removeHeightAlert(id),
          done: context.tr('River alert removed.', 'Amaran sungai dibuang.', '已移除河流警报。'),
          detail: s.station.name,
          undo: putBack);
      return;
    }
    final error = await app.setLevelAlert(id, choice.level!);
    if (!mounted) return;
    final m = app.heights[id] ?? 0;
    if (error == null) {
      await saveAndShow(context,
          action: () async {},
          done: context.tr('River alert saved.', 'Amaran sungai disimpan.', '已保存河流警报。'),
          detail: context.tr('We will tell you when ${s.station.name} reaches ${context.levelName(choice.level)} (${metres(m)}).',
              'Kami akan beritahu apabila ${s.station.name} sampai ${context.levelName(choice.level)} (${metres(m)}).',
              '${s.station.name}达到${context.levelName(choice.level)}（${metres(m)}）时会通知您。'),
          undo: putBack);
      return;
    }
    await showProblem(context, switch (error) {
      HeightError.invalid => context.tr('This station has no river levels to choose from.', 'Stesen ini tiada paras sungai untuk dipilih.',
          '此测站没有可选的河流水位。'),
      HeightError.limit => context.tr('You can set up to ${HeightAlertStore.maxHeights} river-level alerts. Remove one first.',
          'Anda boleh tetapkan sehingga ${HeightAlertStore.maxHeights} amaran paras sungai. Buang satu dahulu.',
          '最多可设置 ${HeightAlertStore.maxHeights} 个河流水位警报，请先移除一个。'),
    });
  }

  String _alertValue(BuildContext context, StationStatus s, double m) {
    final level = levelAtHeight(s.station.thresholds, m);
    return level == null ? metres(m) : '${context.levelName(level)} (${metres(m)})';
  }

  /// At Alert or above the share sheet carries a signed QR code that others can check
  Future<void> _share(StationStatus s, String? card) async {
    final app = AppScope.read(context);
    final text = const ShareFormatter().statusText(s);
    WarningCard? signed;
    if (card != null && app.deps.inviteTapToJoin) {
      try {
        signed = await app.openCard(card);
      } on WarningCardException {
        // Too old to share as a warning, so only the text is shared
      }
    }
    if (!mounted) return;
    await (signed == null ? showShareSheet(context, text) : showWarningShare(context, signed, text: text));
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final s = app.statusOf(widget.stationId);
    if (s == null) {
      return SubPage(title: context.tr('Station', 'Stesen'), children: [
        NoteText(context.tr('This station is no longer in the data.', 'Stesen ini tiada lagi dalam data.')),
      ]);
    }
    final f = app.forecastFor(s.station.id);
    final chance = app.areaChanceFor(s);
    // The named nearby river stands in when this one has no forecast
    final whyId = f != null ? s.station.id : chance?.nearest.gauge.station.id;
    final hasWhy = whyId != null && app.forecastFor(whyId) != null;
    final known = s.isActionable;
    final issue = dataIssueText(context, s);
    final alertAt = app.heights[s.station.id];
    final now = DateTime.now();
    final saved = _followed == true;
    final saveIcon = Icon(saved ? Icons.star : Icons.star_border);
    final saveLabel =
        Text(_flash ?? (saved ? context.tr('Remove from my areas', 'Buang dari kawasan saya') : context.tr('Save to my areas', 'Simpan ke kawasan saya')));
    final badge = RiskBadge(known ? s.level : null,
        label: known ? null : (dataIssueLabel(context, s) ?? context.tr('No river data', 'Tiada data sungai', '没有河流数据')));
    return SubPage(
      title: context.tr('Station', 'Stesen', '测站'),
      actions: [
        IconButton(
          key: const ValueKey('share-status'),
          tooltip: context.tr('Share status', 'Kongsi status', '分享状态'),
          color: context.colors.primary,
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          onPressed: () => _share(s, f?.card),
          icon: const Icon(Icons.share),
        ),
      ],
      children: [
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: kMargin),
          child: AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Semantics(
                  header: true,
                  child: Text(s.station.name, style: context.text.titleLarge!.copyWith(fontSize: 22, fontWeight: FontWeight.w700))),
              const SizedBox(height: 4),
              Text('${s.station.district}, ${s.station.state}', style: context.text.bodyMedium),
              const SizedBox(height: 16),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 16,
                runSpacing: 8,
                children: [
                  if (s.riverLevel != null)
                    Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 10, children: [
                      Text(metres(s.riverLevel!),
                          semanticsLabel: context.tr('River level ${metres(s.riverLevel!)}', 'Paras sungai ${metres(s.riverLevel!)}', '河水位 ${metres(s.riverLevel!)}'),
                          style: context.text.headlineLarge!.copyWith(fontSize: 40, height: 1.1, fontFeatures: AppText.tabular)),
                      if (app.riverChangeFor(s) case final ch?) RiverTrend(ch, key: const ValueKey('station-trend')),
                    ]),
                  badge,
                ],
              ),
              if (known && s.level != null) ...[
                const SizedBox(height: 16),
                // The badge above already says the level
                ExcludeSemantics(child: LevelBar(s.level!, thresholds: s.station.thresholds)),
              ],
              if (issue != null) ...[
                const SizedBox(height: 12),
                Text(issue, key: const ValueKey('station-cause'), style: context.text.bodyMedium),
              ],
              const SizedBox(height: 8),
              if (s.levelSpell case final sp?)
                _Line(context.tr('At ${context.levelName(s.level)} for', 'Pada tahap ${context.levelName(s.level)} selama', '处于“${context.levelName(s.level)}”'),
                    '${spellLength(context, now.difference(sp.since), atLeast: sp.atLeast)} (${context.tr('since', 'sejak', '自')} ${dayClock(context, sp.since)})'),
              _Line(context.tr('Rain now', 'Hujan kini', '目前降雨'), s.rainfall == null ? '—' : '${s.rainfall!.toStringAsFixed(1)} mm/h'),
              if (rainSpellText(context, s, now) case final r?) _Line(context.tr('Rain so far', 'Hujan setakat ini', '降雨情况'), r),
              const SizedBox(height: 12),
              SourceLine(s),
            ]),
          ),
        ),
        if (f != null || chance != null || s.station.thresholds != null) ...[
          SectionHeader(context.tr('AI forecast', 'Ramalan AI')),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: kMargin),
            child: AppCard(
              padding: EdgeInsets.fromLTRB(16, 16, 16, hasWhy ? 4 : 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (f != null) ...[
                  Text(forecastSummary(context, f), style: context.text.titleLarge),
                  const SizedBox(height: 4),
                  Text(forecastForTime(context, f), style: context.text.bodySmall!.copyWith(color: context.colors.textMuted)),
                  if (f.nextHour case final n?) ...[
                    const SizedBox(height: 8),
                    Text(nextHourText(context, n),
                        key: const ValueKey('station-next-hour'), style: context.text.bodyLarge!.copyWith(fontFeatures: AppText.tabular)),
                  ],
                ] else
                  NoForecastNote(s.station.id, key: const ValueKey('no-forecast')),
                if (chance != null) const SizedBox(height: 16),
                if (chance != null) AreaChanceBlock(chance),
                if (hasWhy)
                  LinkRow(
                    label: context.tr('Why does the AI say this?', 'Kenapa AI kata begini?'),
                    last: true,
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ForecastWhyScreen(stationId: whyId))),
                  ),
              ]),
            ),
          ),
        ],
        const SizedBox(height: kGroupGap),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: kMargin),
          // Removing is not the main action, so it is only outlined
          child: saved
              ? OutlinedButton.icon(key: const ValueKey('follow'), onPressed: _toggle, icon: saveIcon, label: saveLabel)
              : FilledButton.icon(key: const ValueKey('follow'), onPressed: _toggle, icon: saveIcon, label: saveLabel),
        ),
        if (s.station.thresholds != null) ...[
          const SizedBox(height: kGap),
          GroupCard(children: [
            LinkRow(
              key: const ValueKey('height-alert'),
              icon: Icons.notifications_none,
              label: context.tr('Alert me at a river level', 'Beritahu saya pada paras sungai', '设定河流水位警报'),
              subtitle: alertAt == null ? null : _alertValue(context, s, alertAt),
              value: alertAt == null ? context.tr('Off', 'Mati', '关闭') : null,
              last: true,
              onTap: () => _chooseLevel(s),
            ),
          ]),
        ],
        NoteText(context.tr('Not an official warning. Follow JPS and NADMA.', 'Bukan amaran rasmi. Ikut JPS dan NADMA.', '不是官方警报。请听从JPS和NADMA。')),
      ],
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.value);
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) {
    final l = Text(label, style: context.text.bodyLarge!.copyWith(color: context.colors.textMuted));
    final v = Text(value, textAlign: largeText(context) ? null : TextAlign.end, style: context.text.bodyLarge!.copyWith(fontWeight: FontWeight.w600, fontFeatures: AppText.tabular));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      // Large text puts the label above the value
      child: largeText(context)
          ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [l, v])
          : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(flex: 2, child: l), const SizedBox(width: 16), Expanded(flex: 3, child: Align(alignment: Alignment.topRight, child: v))]),
    );
  }
}

class _LevelPick {
  const _LevelPick.level(RiskLevel this.level) : remove = false;
  const _LevelPick.remove()
      : level = null,
        remove = true;
  final RiskLevel? level;
  final bool remove;
}

class _LevelSheet extends StatelessWidget {
  const _LevelSheet({required this.status, required this.currentM});
  final StationStatus status;
  final double? currentM;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = status.station.thresholds;
    final chosen = levelAtHeight(t, currentM);
    String meaning(RiskLevel l) => switch (l) {
          RiskLevel.alert => context.tr('Earliest notice. May come often in the rainy season.',
              'Notis paling awal. Mungkin kerap pada musim hujan.', '最早提醒，雨季可能较频繁。'),
          RiskLevel.warning => context.tr('Time to get ready to leave.', 'Masa untuk bersedia keluar.', '该准备撤离了。'),
          _ => context.tr('Only when you should leave now.', 'Hanya apabila anda patut keluar sekarang.', '仅在需要立即撤离时。'),
        };
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text(context.tr('Alert me when the river here reaches…', 'Beritahu saya apabila sungai di sini mencapai…', '当此处河流达到以下水位时提醒我…'),
              style: context.text.titleLarge),
          if (status.riverLevel != null) ...[
            const SizedBox(height: 4),
            Text(context.tr('Now: ${metres(status.riverLevel!)}', 'Sekarang: ${metres(status.riverLevel!)}', '目前：${metres(status.riverLevel!)}'),
                style: context.text.bodyLarge!.copyWith(color: c.textMuted, fontFeatures: AppText.tabular)),
          ],
          if (currentM != null && chosen == null) ...[
            const SizedBox(height: 4),
            Text(context.tr('Your alert now: ${metres(currentM!)} (set earlier)', 'Amaran anda kini: ${metres(currentM!)} (ditetapkan sebelum ini)',
                '您目前的警报：${metres(currentM!)}（之前设定）'),
                style: context.text.bodyMedium),
          ],
          const SizedBox(height: 16),
          for (final ch in levelChoicesFor(t))
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Semantics(
                button: true,
                selected: chosen == ch.level,
                child: InkWell(
                  key: ValueKey('level-${ch.level.name}'),
                  borderRadius: BorderRadius.circular(kCardRadius),
                  onTap: () => Navigator.of(context).pop(_LevelPick.level(ch.level)),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 72),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: chosen == ch.level ? const Color(0xFFEAF1F8) : Colors.white,
                      borderRadius: BorderRadius.circular(kCardRadius),
                      border: Border.all(color: chosen == ch.level ? c.primary : c.divider, width: 2),
                    ),
                    // Same-width icon column, so every height lines up
                    child: Row(children: [
                      ExcludeSemantics(child: RiskDot(ch.level, label: context.levelName(ch.level))),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                            Text(context.levelName(ch.level),
                                style: context.text.titleMedium!.copyWith(color: RiskStyle.of(ch.level).onTint, fontWeight: FontWeight.w700)),
                            if (ch.recommended)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(color: c.primaryTint, borderRadius: BorderRadius.circular(kCardRadius)),
                                child: Text(context.tr('Suggested', 'Dicadangkan', '建议'),
                                    style: context.text.bodySmall!.copyWith(color: c.primary, fontWeight: FontWeight.w600)),
                              ),
                          ]),
                          Text(context.tr('From ${metres(ch.metres)}', 'Dari ${metres(ch.metres)}', '${metres(ch.metres)} 起'),
                              style: context.text.titleMedium!.copyWith(fontFeatures: AppText.tabular)),
                          const SizedBox(height: 2),
                          Text(meaning(ch.level), style: context.text.bodyMedium!.copyWith(color: c.textMuted)),
                        ]),
                      ),
                      const SizedBox(width: 8),
                      // Space kept when unticked, so the text width never jumps
                      SizedBox(width: 24, child: chosen == ch.level ? Icon(Icons.check_circle, color: c.primary) : null),
                    ]),
                  ),
                ),
              ),
            ),
          if (currentM != null)
            TextButton(
              key: const ValueKey('height-remove'),
              onPressed: () => Navigator.of(context).pop(const _LevelPick.remove()),
              child: Text(context.tr('Remove this alert', 'Buang amaran ini', '移除此警报')),
            ),
          Text(context.tr('Heights are this station\'s official JPS levels.', 'Paras ialah tahap rasmi JPS bagi stesen ini.',
              '水位为此测站的JPS官方等级。'), style: context.text.bodyMedium),
        ]),
      ),
    );
  }
}
