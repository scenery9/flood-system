import 'package:flood_core/flood_core.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../app/route_text.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_map.dart';
import '../../widgets/common.dart';
import 'centre_changed_notice.dart';
import 'centres_screen.dart' show distanceWithoutRoute;
import '../../widgets/read_aloud_button.dart';
import 'headcount_screen.dart';
import '../../widgets/result_dialog.dart';

/// Kept on the phone for offline use. Google Maps stays as a backup.
class RouteScreen extends StatefulWidget {
  const RouteScreen({super.key, required this.centre});
  final EvacuationPoint centre;

  @override
  State<RouteScreen> createState() => _RouteScreenState();
}

class _RouteScreenState extends State<RouteScreen> {
  RouteOutcome? _result;

  StepFocus? _focus;
  RoutePlan? _focusPlan;
  final _map = MapController();

  bool _updating = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Also finds the route again when staff move or check the map pin
    final c = AppScope.of(context).centreNow(widget.centre);
    final to = (c.location.lat, c.location.lon, c.locationChecked);
    if (to == _to) return;
    _to = to;
    _load();
  }

  (double, double, bool)? _to;

  Future<void> _load({bool fresh = false}) async {
    final app = AppScope.read(context);
    if (fresh) setState(() => _updating = true);
    if (fresh) await app.refresh();
    if (!mounted) return;
    final to = _to;
    final r = await app.routeTo(app.centreNow(widget.centre), fresh: fresh);
    if (mounted && to == _to) {
      setState(() {
        _result = r;
        _updating = false;
        if (fresh) _focus = null; // follow the phone again
      });
    }
  }

  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  void _move(RoutePlan plan, bool Function() change) {
    if (!change()) return;
    setState(() {});
    final line = stepPath(plan, _focus!.index);
    if (line != null) {
      try {
        _map.fitCamera(CameraFit.coordinates(
            coordinates: [for (final p in line) LatLng(p.lat, p.lon)],
            padding: const EdgeInsets.fromLTRB(40, 48, 40, 40),
            maxZoom: 17));
      } catch (_) {
        // The map is not on screen yet
      }
    }
    _announce(plan);
  }

  void _announce(RoutePlan plan) {
    if (!mounted) return;
    final app = AppScope.read(context);
    final f = _focus;
    if (!app.readAloud || f == null || f.index >= plan.steps.length) return;
    final text = stepText(context, plan.steps[f.index]);
    final id = 'step-${widget.centre.id}';
    // speak() would stop the same id instead of repeating it
    if (app.speakingId == id) {
      app.stopSpeaking().then((_) => app.speak(id, text));
    } else {
      app.speak(id, text);
    }
  }

  static const farKm = 10.0;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final r = _result;
    final plan = r?.plan;
    final c = app.centreNow(widget.centre);
    final straightKm = distanceKm(app.userLocation, c.location);
    final hazards = plan == null ? const <RouteHazard>[] : routeHazards(plan, app.statuses);
    final old = r?.savedAt != null && DateTime.now().difference(r!.savedAt!) > SavedRoute.oldAfter;
    final gpsStep = plan == null || !app.usingGps ? 0 : currentStepIndex(plan, app.userLocation);
    if (plan != null && (_focus == null || !identical(_focusPlan, plan))) {
      _focus = StepFocus(plan.steps.length, start: gpsStep);
      _focusPlan = plan;
    } else if (plan != null && _focus!.follow(gpsStep)) {
      // The phone moved to another step, so announce it
      WidgetsBinding.instance.addPostFrameCallback((_) => _announce(plan));
    }
    final step = _focus?.index ?? 0;
    final stepLine = plan == null ? null : stepPath(plan, step);
    final canTranslate = plan == null || plan.steps.every((s) => StepKind.fromOrs(s.type) != null);

    Future<void> openGoogle() async {
      final host = dialogHost(context);
      final msg = context.tr('Could not open maps.', 'Peta tidak dapat dibuka.', '无法打开地图。');
      if (!await app.deps.opener.open(app.directionsTo(c)) && host.mounted) await showProblem(host, msg);
    }

    final googleLabel = context.tr('Open in Google Maps', 'Buka dalam Google Maps', '在Google地图中打开');
    void openHeadcount() => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => HeadcountScreen(centre: c)));

    String savedLine() {
      final ago = savedAgo(context, r!.savedAt!);
      if (r.fromSaved) {
        return context.tr('No internet: showing the route saved $ago.', 'Tiada internet: menunjukkan laluan yang disimpan $ago.',
            '没有网络：显示 $ago 保存的路线。');
      }
      return context.tr('Route saved $ago. It works without internet.', 'Laluan disimpan $ago. Boleh digunakan tanpa internet.',
          '路线已于 $ago 保存，没有网络也能使用。');
    }

    final canRetry =
        r != null && r.error != RouteError.notSetUp && r.error != RouteError.unchecked && r.error != RouteError.tooFar;
    const spinner = SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5));

    return SubPage(
      title: context.tr('Route to centre', 'Laluan ke pusat', '前往疏散中心的路线'),
      actions: [
        if (plan != null)
          IconButton(
            key: const ValueKey('route-update'),
            tooltip: _updating
                ? context.tr('Updating route…', 'Mengemas kini laluan…', '正在更新路线……')
                : context.tr('Update route from where I am', 'Kemas kini laluan dari lokasi saya', '从我的位置更新路线'),
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            color: context.colors.primary,
            onPressed: _updating ? null : () => _load(fresh: true),
            icon: _updating ? spinner : const Icon(Icons.refresh),
          ),
      ],
      children: [
        CentreChangedNotice(c),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: kMargin),
          child: AppMap(
            you: app.userLocation,
            youLabel: app.usingChosenPlace ? context.tr('Your chosen place', 'Tempat pilihan anda', '您选的地点') : context.tr('You are here', 'Anda di sini'),
            pins: [
              if (c.locationChecked)
                MapPin(
                  id: c.id,
                  at: c.location,
                  color: const Color(0xFF176B3A),
                  icon: Icons.local_hospital,
                  selected: true,
                  semantics: c.name,
                ),
              for (final h in hazards)
                MapPin(
                  id: h.status.station.id,
                  at: h.status.station.location!,
                  color: RiskStyle.of(h.status.level).color,
                  icon: RiskStyle.of(h.status.level).icon,
                  semantics: '${h.status.station.name}, ${context.levelName(h.status.level)}',
                ),
            ],
            // Too far for a route, so only the centre pin
            route: plan != null ? plan.path : (c.locationChecked && straightKm <= maxRouteKm ? [app.userLocation, c.location] : null),
            straightLine: plan == null,
            highlight: stepLine,
            controller: _map,
            height: 220,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(kMargin, 16, kMargin, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(c.name, style: context.text.titleLarge),
            const SizedBox(height: 4),
            if (r == null)
              Row(children: [
                spinner,
                const SizedBox(width: 12),
                Expanded(child: Text(context.tr('Finding the road route…', 'Mencari laluan jalan…', '正在寻找道路路线……'), style: context.text.bodyLarge)),
              ])
            else if (plan != null) ...[
              Text(
                context.tr('${plan.distanceKm.toStringAsFixed(1)} km · about ${plan.durationMin} min by car',
                    '${plan.distanceKm.toStringAsFixed(1)} km · kira-kira ${plan.durationMin} min dengan kereta',
                    '${plan.distanceKm.toStringAsFixed(1)} 公里 · 开车约 ${plan.durationMin} 分钟'),
                style: context.text.bodyLarge!.copyWith(color: context.colors.textMuted, fontFeatures: AppText.tabular),
              ),
              if (r.savedAt != null) ...[
                const SizedBox(height: 4),
                Text(savedLine(), key: const ValueKey('route-saved'), style: context.text.bodyMedium),
              ],
            ] else ...[
              Text(
                switch (r.error) {
                  RouteError.notSetUp => context.tr('Road route inside the app is not set up yet.',
                      'Laluan jalan dalam aplikasi belum disediakan.', '应用内道路路线尚未设置。'),
                  RouteError.unchecked => context.tr(
                      "This centre's location has not been checked yet, so the app gives no route. Google Maps searches for it by name.",
                      'Lokasi pusat ini belum disemak, jadi aplikasi tidak memberi laluan. Google Maps mencarinya mengikut nama.',
                      '此中心的位置尚未核实，因此应用不提供路线。Google地图会按名称搜索。'),
                  RouteError.tooFar => context.tr(
                      'This centre is too far for a route in the app (over ${maxRouteKm.toStringAsFixed(0)} km). Use Google Maps for directions.',
                      'Pusat ini terlalu jauh untuk laluan dalam aplikasi (lebih ${maxRouteKm.toStringAsFixed(0)} km). Guna Google Maps untuk arah.',
                      '此中心太远，应用无法提供路线（超过 ${maxRouteKm.toStringAsFixed(0)} 公里）。请使用Google地图导航。'),
                  _ => context.tr('Could not get the road route. Check your internet.',
                      'Tidak dapat mendapatkan laluan jalan. Semak internet anda.', '无法取得道路路线，请检查网络。'),
                },
                style: context.text.bodyLarge,
              ),
              if (r.error != RouteError.unchecked) ...[
                const SizedBox(height: 4),
                Text(distanceWithoutRoute(context, straightKm, long: true),
                    style: context.text.bodyMedium!.copyWith(fontFeatures: AppText.tabular)),
              ],
              const SizedBox(height: 16),
              if (canRetry)
                FilledButton.icon(
                  key: const ValueKey('route-retry'),
                  onPressed: _updating ? null : () => _load(fresh: true),
                  icon: _updating ? spinner : const Icon(Icons.refresh),
                  label: Text(_updating
                      ? context.tr('Updating route…', 'Mengemas kini laluan…', '正在更新路线……')
                      : context.tr('Try again', 'Cuba lagi', '重试')),
                )
              else
                FilledButton.icon(
                  key: const ValueKey('route-google'), onPressed: openGoogle, icon: const Icon(Icons.open_in_new), label: Text(googleLabel)),
            ],
            if (old) ...[
              const SizedBox(height: 12),
              Container(
                key: const ValueKey('route-old'),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: RiskStyle.of(RiskLevel.warning).tint, borderRadius: BorderRadius.circular(kCardRadius)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(
                      context.tr('This route is old. Update it before you travel.', 'Laluan ini sudah lama. Kemas kini sebelum bertolak.',
                          '此路线已过时，出发前请更新。'),
                      style: context.text.bodyLarge!.copyWith(color: RiskStyle.of(RiskLevel.warning).onTint)),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: _updating ? null : () => _load(fresh: true),
                    child: Text(_updating
                        ? context.tr('Updating route…', 'Mengemas kini laluan…', '正在更新路线……')
                        : context.tr('Update route', 'Kemas kini laluan', '更新路线')),
                  ),
                ]),
              ),
            ],
          ]),
        ),
        if (hazards.isNotEmpty) ...[
          const SizedBox(height: kGap),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: kMargin),
            child: Container(
              key: const ValueKey('route-hazards'),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                  color: RiskStyle.of(hazards.first.status.level).tint, borderRadius: BorderRadius.circular(kCardRadius)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(context.tr('This route passes near high water', 'Laluan ini melalui kawasan air tinggi', '此路线经过高水位地区'),
                    style: context.text.titleMedium!.copyWith(color: RiskStyle.of(hazards.first.status.level).onTint)),
                const SizedBox(height: 4),
                for (final h in hazards.take(3))
                  Text(
                      '${h.status.station.name}: ${context.levelName(h.status.level)} · ${h.distanceKm < 0.1 ? context.tr('on the route', 'di laluan', '在路线上') : context.tr('${(h.distanceKm * 1000).round()} m from the route', '${(h.distanceKm * 1000).round()} m dari laluan', '距路线 ${(h.distanceKm * 1000).round()} 米')}',
                      style: context.text.bodyLarge!.copyWith(color: RiskStyle.of(h.status.level).onTint, fontFeatures: AppText.tabular)),
                const SizedBox(height: 4),
                Text(
                    context.tr('Roads there may be flooded. Choose another centre or ask the police or APM for a safe way.',
                        'Jalan di sana mungkin banjir. Pilih pusat lain atau minta laluan selamat daripada polis atau APM.',
                        '那里的道路可能已被淹。请选择其他中心，或向警方或民防部队询问安全路线。'),
                    style: context.text.bodyMedium!.copyWith(color: RiskStyle.of(hazards.first.status.level).onTint)),
              ]),
            ),
          ),
        ],
        if (straightKm > farKm)
          NoteText(context.tr(
              'This centre is ${straightKm.toStringAsFixed(1)} km away. Closer centres may open during a flood; follow official announcements.',
              'Pusat ini ${straightKm.toStringAsFixed(1)} km jauhnya. Pusat yang lebih dekat mungkin dibuka semasa banjir; ikut pengumuman rasmi.',
              '此中心距离 ${straightKm.toStringAsFixed(1)} 公里。水灾期间可能会开放更近的中心，请留意官方公告。')),
        if (plan != null && plan.steps.isNotEmpty) ...[
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: kMargin),
            child: AppCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(stepIcon(plan.steps[step]), size: 48, color: context.colors.primary),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(context.tr('Step ${step + 1} of ${plan.steps.length}', 'Langkah ${step + 1} daripada ${plan.steps.length}',
                          '第 ${step + 1} 步，共 ${plan.steps.length} 步'), style: context.text.bodyMedium),
                      const SizedBox(height: 4),
                      Text(stepText(context, plan.steps[step]), key: const ValueKey('next-step'), style: context.text.headlineSmall),
                      if (plan.steps[step].distanceM >= 1)
                        Text(
                            context.tr('then ${distanceText(plan.steps[step].distanceM)}', 'kemudian ${distanceText(plan.steps[step].distanceM)}',
                                '然后 ${distanceText(plan.steps[step].distanceM)}'),
                            style: context.text.bodyLarge!.copyWith(fontFeatures: AppText.tabular)),
                    ]),
                  ),
                  ReadAloudButton(
                      id: 'route-${c.id}',
                      iconOnly: true,
                      text: () => [for (final s in plan.steps.skip(step)) stepText(context, s)].join('. ')),
                ]),
                const SizedBox(height: 16),
                FilledButton(
                  key: const ValueKey('step-next'),
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 60)),
                  onPressed: _focus!.atLast ? null : () => _move(plan, _focus!.next),
                  child: Text(context.tr('Next step', 'Langkah seterusnya', '下一步')),
                ),
                const SizedBox(height: 8),
                TextButton(
                  key: const ValueKey('step-back'),
                  onPressed: _focus!.atFirst ? null : () => _move(plan, _focus!.back),
                  child: Text(context.tr('Back one step', 'Kembali satu langkah', '返回上一步')),
                ),
              ]),
            ),
          ),
          SectionHeader(context.tr('All steps', 'Semua langkah', '所有步骤')),
          GroupCard(children: [
            for (var i = 0; i < plan.steps.length; i++)
              _StepRow(
                step: plan.steps[i],
                index: i,
                focused: i == step,
                last: i == plan.steps.length - 1,
                onTap: () => _move(plan, () => _focus!.select(i)),
              ),
          ]),
          if (!canTranslate)
            NoteText(context.tr('Update the route to see the steps in your language.', 'Kemas kini laluan untuk melihat langkah dalam bahasa anda.',
                '更新路线即可以您的语言显示步骤。')),
        ],
        const SizedBox(height: kGroupGap),
        GroupCard(children: [
          LinkRow(
            key: const ValueKey('route-headcount'),
            icon: Icons.groups_outlined,
            label: context.tr("Tell this centre we're coming", 'Beritahu pusat ini kami akan datang', '告知此中心我们正前往'),
            last: plan == null && !canRetry,
            onTap: openHeadcount,
          ),
          if (plan != null || canRetry)
            LinkRow(key: const ValueKey('route-google'), icon: Icons.open_in_new, label: googleLabel, last: true, onTap: openGoogle),
        ]),
        NoteText(context.tr('Routes do not show flooded roads. Never drive or walk through flood water. Follow police and APM.',
            'Laluan tidak menunjukkan jalan yang banjir. Jangan memandu atau berjalan meredah air banjir. Ikut arahan polis dan APM.',
            '路线不会显示被淹的道路。切勿驾车或步行涉水。请听从警方和民防部队的指示。')),
      ],
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({required this.step, required this.index, required this.focused, required this.last, required this.onTap});
  final RouteStep step;
  final int index;
  final bool focused;
  final bool last;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final muted = context.colors.textMuted;
    final line = muted.withValues(alpha: 0.4);
    final text = stepText(context, step);
    return Semantics(
      button: true,
      selected: focused,
      label: context.tr('Step ${index + 1}: $text', 'Langkah ${index + 1}: $text', '第 ${index + 1} 步：$text'),
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Stack(key: ValueKey('step-$index'), children: [
          // Thin line joining this step to its neighbours
          if (index > 0) Positioned(left: 11, top: 0, height: 8, child: ColoredBox(color: line, child: const SizedBox(width: 2))),
          if (!last) ...[
            Positioned(left: 11, top: 36, bottom: 0, child: ColoredBox(color: line, child: const SizedBox(width: 2))),
            Positioned(left: 36, right: 0, bottom: 0, child: Container(height: 1, color: context.colors.divider)),
          ],
          Container(
            constraints: const BoxConstraints(minHeight: 56),
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(stepIcon(step), size: 24, color: focused ? context.colors.primary : muted),
              const SizedBox(width: 12),
              Expanded(child: Text(text, style: context.text.bodyLarge!.copyWith(fontWeight: focused ? FontWeight.w700 : null))),
              if (step.distanceM >= 1) ...[
                const SizedBox(width: 12),
                Text(distanceText(step.distanceM), style: context.text.bodyLarge!.copyWith(color: muted, fontFeatures: AppText.tabular)),
              ],
            ]),
          ),
        ]),
      ),
    );
  }
}
