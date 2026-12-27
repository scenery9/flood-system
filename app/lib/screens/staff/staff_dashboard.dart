import 'dart:async';

import 'package:flood_core/flood_core.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData, FilteringTextInputFormatter, LengthLimitingTextInputFormatter;
// Table also exists in Flutter; this file uses flood_core's.
import 'package:material_ui/material_ui.dart' hide Table;

import '../../app/app_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/pill_nav.dart';
import '../../widgets/result_dialog.dart';

/// Practice workspace until staff sign-in is built. Live centres are read-only, so live mode works on a copy.
class StaffWorkspace {
  StaffWorkspace._(this.centres, {required this.shared}) {
    evacuation = EvacuationService(points: centres, newId: sequentialIds('pps-new'));
    resources = ResourceService(
        points: _points, items: MemoryTable<InventoryItem>(), catalogue: MemoryTable<CatalogueUnit>(),
        evacuationPoints: centres, newId: sequentialIds('stock'));
    headcount = HeadcountService(entries: _families, evacuationPoints: centres, newId: sequentialIds('hc'));
  }
  final Table<EvacuationPoint> centres;

  /// True in sample mode, where [centres] is the public list itself
  final bool shared;
  final _points = MemoryTable<ResourcePoint>();
  final _families = MemoryTable<HeadcountEntry>();
  late final EvacuationService evacuation;
  late final ResourceService resources;
  late final HeadcountService headcount;

  // shortcut: pretend Super Admin; replace with StaffLoginService.login once the sign-in screen exists.
  final session = StaffSession(StaffAccount(id: 'practice', fullName: 'Practice admin', username: 'admin1', role: StaffRole.superAdmin));

  static Future<StaffWorkspace> forApp(AppController app) async {
    final source = app.deps.centres;
    final shared = source is MemoryTable<EvacuationPoint>;
    final w = StaffWorkspace._(shared ? source : MemoryTable<EvacuationPoint>(), shared: shared);
    final list = await source.all();

    // One practice store per district
    final stores = <String?, ResourcePoint>{};
    for (final c in list) {
      final store = stores.putIfAbsent(c.resourcePointId ?? c.district, () {
        final name = c.district == null ? 'Practice store' : 'Stor Bantuan ${_title(c.district!)}';
        return ResourcePoint(id: 'store-${stores.length + 1}', name: name, location: c.location, district: c.district);
      });
      await w._points.put(store.id, store);
      // Held places come from the families below, not the public list
      await w.centres.put(c.id, c.resourcePointId == store.id ? c.copyWith(expected: 0) : _withStore(c, store.id));
    }

    // Practice families plus this phone's own headcount
    final now = DateTime.now();
    var n = 0;
    for (final c in list.where((c) => c.isOpen && c.occupancy >= 8)) {
      n++;
      await w._families.put('practice-$n', HeadcountEntry(
          id: 'practice-$n', householdId: 'practice-$n', evacuationPointId: c.id, total: 5, babies: 1, elderly: 1,
          reducedMobility: n.isOdd ? 1 : 0, submittedAt: now.subtract(const Duration(days: 1)), padUsers: 2,
          paracetamol: n.isEven, status: HeadcountStatus.arrived, arrivedPeople: 5, label: 'Practice family $n'));
    }
    final roomy = list.where((c) => c.isOpen && c.capacity - c.occupancy >= 10).firstOrNull;
    if (roomy != null) {
      await w._families.put('practice-coming', HeadcountEntry(
          id: 'practice-coming', householdId: 'practice-coming', evacuationPointId: roomy.id, total: 3, babies: 0,
          elderly: 1, reducedMobility: 0, submittedAt: now.subtract(const Duration(hours: 1)), label: 'Practice family (on the way)'));
      await w._families.put('practice-late', HeadcountEntry(
          id: 'practice-late', householdId: 'practice-late', evacuationPointId: roomy.id, total: 2, babies: 0,
          elderly: 0, reducedMobility: 0, submittedAt: now.subtract(const Duration(hours: 7)), label: 'Practice family (late)'));
    }
    final mine = app.headcount;
    if (mine != null && mine.isCurrent(now) && list.any((c) => c.id == mine.centreId)) {
      await w._families.put(thisPhone, HeadcountEntry(
          id: thisPhone, householdId: thisPhone, evacuationPointId: mine.centreId, total: mine.total,
          babies: mine.babies, elderly: mine.elderly, reducedMobility: mine.reducedMobility,
          submittedAt: mine.updatedAt, padUsers: mine.padUsers, paracetamol: mine.needs.contains(SpecialNeed.paracetamol),
          status: mine.status, arrivedPeople: mine.status == HeadcountStatus.arrived ? mine.total : 0, label: 'This phone'));
    }

    const share = [1.3, 0.6, 1.0, 0.4, 1.6, 0.8];
    for (final store in stores.values) {
      final lines = await w.resources.supplyCheck(w.session, store.id);
      var i = 0;
      for (final l in lines) {
        final s = l.supply;
        final qty = l.needed == null ? 20.0 : (l.needed! * share[i++ % share.length]).roundToDouble();
        if (qty <= 0) continue;
        await w.resources.addItem(w.session, resourcePointId: store.id, name: s.name, quantity: qty, supplyId: s.id,
            expiryDate: s.id == 'canned' ? DateTime.now().add(const Duration(days: 10)) : null);
      }
    }
    return w;
  }

  static const thisPhone = 'this-phone';

  static String _title(String d) => d.split(' ').map((x) => x[0] + x.substring(1).toLowerCase()).join(' ');

  static EvacuationPoint _withStore(EvacuationPoint c, String store) => EvacuationPoint(
      id: c.id, name: c.name, location: c.location, capacity: c.capacity, occupancy: c.occupancy, isOpen: c.isOpen,
      resourcePointId: store, district: c.district, phone: c.phone, locationChecked: c.locationChecked,
      capacityEstimated: c.capacityEstimated);
}

enum _CentreFilter { all, open, full, closed }

/// Opened by tapping "Relief centre staff" in More five times.
class StaffDashboard extends StatefulWidget {
  const StaffDashboard({super.key});

  @override
  State<StaffDashboard> createState() => _StaffDashboardState();
}

class _StaffDashboardState extends State<StaffDashboard> {
  StaffWorkspace? _w;
  late AppController _app;
  int _tab = 0;
  _CentreFilter _filter = _CentreFilter.all;
  String? _pointId;
  int _days = 3;
  FoodPlan _plan = FoodPlan.cook;
  bool _shortOnly = false;
  List<EvacuationPoint> _centres = [];
  List<ResourcePoint> _points = [];
  Map<String, HeadcountRow> _families = {};
  Map<String, int> _notYetIn = {};

  Map<String, List<HeadcountEntry>> _arrivals = {};
  Map<String, List<SupplyLine>> _linesByPoint = {};
  List<InventoryItem> _items = [];

  List<SupplyLine> get _lines => _linesByPoint[_pointId] ?? const [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_w != null) return;
    _app = AppScope.read(context);
    () async {
      _w = await StaffWorkspace.forApp(_app);
      await _reload();
    }();
  }

  @override
  void dispose() {
    // Sample mode shows changes on the public Centres tab
    if (_w?.shared ?? false) _app.refresh();
    super.dispose();
  }

  Future<void> _reload() async {
    final w = _w!, s = w.session;
    final held = await w.headcount.expectedByCentre();
    final centres = [
      for (final c in await w.evacuation.listForStaff(s)) c.copyWith(expected: held[c.id] ?? 0),
    ]..sort((a, b) => a.name.compareTo(b.name));
    final arrivals = {for (final c in centres) c.id: await w.headcount.forCentre(s, c.id)};
    final points = await w.resources.listPoints(s);
    final rows = (await w.headcount.summary(s)).rows;
    final byPoint = <String, List<SupplyLine>>{};
    final notYetIn = <String, int>{};
    for (final p in points) {
      final mine = {for (final c in centres) if (c.resourcePointId == p.id) c.id};
      final fam = rows.where((r) => mine.contains(r.evacuationPointId));
      int sum(int Function(HeadcountRow) f) => fam.fold(0, (a, r) => a + f(r));
      // Registered but not checked in are planned for too
      notYetIn[p.id] = sum((r) => r.total - r.checkedIn);
      byPoint[p.id] = await w.resources.supplyCheck(s, p.id,
          days: _days, plan: _plan, babies: sum((r) => r.babies), elderly: sum((r) => r.elderly),
          reducedMobility: sum((r) => r.reducedMobility), padUsers: sum((r) => r.padUsers), registered: sum((r) => r.total), notYetIn: notYetIn[p.id]!, paracetamolFamilies: sum((r) => r.paracetamol));
    }
    final items = await w.resources.listItems(s);
    if (!mounted) return;
    setState(() {
      _centres = centres;
      _points = points;
      _pointId = _pointId ?? (points.isEmpty ? null : points.first.id);
      _families = {for (final r in rows) if (r.evacuationPointId != null) r.evacuationPointId!: r};
      _linesByPoint = byPoint;
      _notYetIn = notYetIn;
      _items = items;
      _arrivals = arrivals;
    });
  }

  /// Saves, reloads and shows the centre pop-up (with Undo when given). No [done] text: the screen itself shows the change.
  Future<bool> _run(Future<void> Function() change, {String? done, String? detail, Future<void> Function()? undo}) => saveAndShow(context,
      action: () async {
        await change();
        await _reload();
      },
      done: done,
      detail: detail,
      undo: undo == null
          ? null
          : () async {
              await undo();
              await _reload();
            });

  void _go(int tab, {_CentreFilter? filter, bool shortOnly = false}) => setState(() {
        _tab = tab;
        if (filter != null) _filter = filter;
        _shortOnly = shortOnly;
      });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // Content scrolls behind the glass nav bar
      extendBody: true,
      appBar: AppBar(title: Text(context.tr('Relief centre admin', 'Admin pusat pemindahan'))),
      body: SafeArea(
        top: false,
        bottom: false,
        child: _w == null
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _reload,
                // Extra room so the last card clears the add button
                child: ListView(padding: EdgeInsets.only(bottom: 88 + MediaQuery.paddingOf(context).bottom), children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(kMargin, 4, kMargin, 0),
                    child: AmberBanner(_w!.shared
                        ? context.tr('Practice mode: same relief centres as the public Centres tab; changes to centres show there. Stores and stock are sample data. Staff sign-in comes later.',
                            'Mod latihan: pusat pemindahan sama seperti tab Pusat awam; perubahan pusat dipaparkan di sana. Stor dan stok ialah data contoh. Log masuk staf akan datang.')
                        : context.tr('Practice mode: a copy of the live relief centres the public sees; changes are not saved. Stores and stock are sample data. Staff sign-in comes later.',
                            'Mod latihan: salinan pusat pemindahan sebenar yang dilihat orang awam; perubahan tidak disimpan. Stor dan stok ialah data contoh. Log masuk staf akan datang.')),
                  ),
                  ...switch (_tab) {
                    0 => _overview(context),
                    1 => _centreList(context),
                    _ => _supplies(context),
                  },
                ]),
              ),
      ),
      floatingActionButton: _w == null || _tab == 0
          ? null
          : FloatingActionButton.extended(
              onPressed: _tab == 1 ? _addCentre : () => _addStock(null),
              icon: const Icon(Icons.add),
              label: Text(_tab == 1 ? context.tr('Add centre', 'Tambah pusat') : context.tr('Add stock', 'Tambah stok')),
            ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: PillNav(
            index: _tab,
            onTap: _go,
            glass: AppScope.of(context).settings.glassNav && !AppScope.of(context).settings.highContrast,
            items: [
              PillNavItem(context.tr('Overview', 'Ringkasan'), Icons.dashboard_outlined, Icons.dashboard),
              PillNavItem(context.tr('Centres', 'Pusat'), Icons.night_shelter_outlined, Icons.night_shelter),
              PillNavItem(context.tr('Supplies', 'Bekalan'), Icons.inventory_2_outlined, Icons.inventory_2),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _overview(BuildContext context) {
    final open = _centres.where((c) => c.isOpen).toList();
    final people = open.fold(0, (a, c) => a + c.occupancy);
    final places = open.fold(0, (a, c) => a + c.capacity);
    final full = open.where((c) => c.isFull).toList();
    final nearlyFull = open.where((c) => !c.isFull && c.taken >= 0.9 * c.capacity).toList();
    final now = DateTime.now();
    final waiting = [
      for (final c in _centres)
        if (_arrivals[c.id] case final list? when list.any((e) => e.status == HeadcountStatus.onTheWay))
          (c, list.where((e) => e.isHeld(now)).length, list.where((e) => e.isLapsed(now)).length),
    ];
    final noPin = open.where((c) => !c.locationChecked).toList();
    final short = [
      for (final p in _points)
        for (final l in _linesByPoint[p.id] ?? const <SupplyLine>[])
          if (l.short > 0) (p, l),
    ];
    final soon = DateTime.now().add(const Duration(days: 30));
    final expiring = _items.where((i) => i.quantity > 0 && i.expiryDate != null && i.expiryDate!.isBefore(soon)).toList();
    final needs = [
      for (final c in _centres)
        if (_families[c.id] case final f? when f.reducedMobility > 0 || f.babies > 0 || f.elderly > 0) (c, f),
    ];

    Widget group(String title, List<LinkRow> rows) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SectionHeader(title),
          GroupCard(children: [
            if (rows.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(context.tr('Nothing to act on.', 'Tiada tindakan diperlukan.'), style: context.text.bodyLarge),
              ),
            for (final (i, r) in rows.indexed)
              LinkRow(label: r.label, subtitle: r.subtitle, icon: r.icon, onTap: r.onTap, last: i == rows.length - 1),
          ]),
        ]);

    return [
      SectionHeader(context.tr('Today', 'Hari ini')),
      _tiles(context, [
        _Stat(context.tr('Centres open', 'Pusat dibuka'), '${open.length} / ${_centres.length}', Icons.night_shelter,
            key: const ValueKey('stat-open'), onTap: () => _go(1, filter: _CentreFilter.open)),
        _Stat(context.tr('People sheltered', 'Mangsa ditempatkan'), '$people / $places', Icons.groups,
            key: const ValueKey('stat-people'),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _PeopleScreen(dashboard: this)))),
        _Stat(context.tr('Centres full', 'Pusat penuh'), '${full.length}', Icons.block,
            key: const ValueKey('stat-full'), alert: full.isNotEmpty, onTap: () => _go(1, filter: _CentreFilter.full)),
        _Stat(context.tr('Supplies short', 'Bekalan tidak cukup'), '${short.length}', Icons.inventory_2,
            key: const ValueKey('stat-short'), alert: short.isNotEmpty, onTap: () => _go(2, shortOnly: true)),
      ]),
      group(context.tr('Hall capacity', 'Kapasiti dewan'), [
        for (final c in full)
          LinkRow(icon: Icons.block, label: context.tr('${c.name} is full', '${c.name} penuh'),
              subtitle: context.tr('Send new families to another centre', 'Hantar keluarga baharu ke pusat lain'), onTap: () => _openCentre(c)),
        for (final c in nearlyFull)
          LinkRow(icon: Icons.warning_amber, label: context.tr('${c.name} is nearly full', '${c.name} hampir penuh'),
              subtitle: context.tr('${c.spacesLeft} places left', '${c.spacesLeft} tempat lagi'), onTap: () => _openCentre(c)),
        for (final c in noPin)
          LinkRow(icon: Icons.wrong_location_outlined, label: context.tr('${c.name}: map pin not checked', '${c.name}: pin peta belum disemak'),
              subtitle: context.tr('The public sees it but gets no route', 'Orang awam melihatnya tetapi tiada laluan'), onTap: () => _openCentre(c)),
      ]),
      group(context.tr('Families to check in', 'Keluarga untuk didaftar masuk'), [
        for (final (c, coming, late) in waiting)
          LinkRow(
              icon: Icons.how_to_reg_outlined,
              label: c.name,
              subtitle: [
                if (coming > 0) context.tr('$coming on the way', '$coming dalam perjalanan'),
                if (late > 0) context.tr('$late late (places given back)', '$late lewat (tempat dilepaskan)'),
              ].join(' · '),
              onTap: () => _openCentre(c, arrivals: true)),
      ]),
      group(context.tr('Supplies short (next $_days days)', 'Bekalan tidak cukup ($_days hari)'), [
        for (final (p, l) in short)
          LinkRow(
              icon: Icons.inventory_2_outlined,
              label: context.tr('${_supplyName(l.supply)}: short ${_amount(context, l.supply, l.short)}',
                  '${_supplyName(l.supply)}: kurang ${_amount(context, l.supply, l.short)}'),
              subtitle: p.name,
              onTap: () {
                _pointId = p.id;
                _go(2, shortOnly: true);
              }),
      ]),
      group(context.tr('Stock expiring within 30 days', 'Stok luput dalam 30 hari'), [
        for (final i in expiring)
          LinkRow(
              icon: Icons.event_busy,
              label: context.tr('${i.name} expires ${_date(i.expiryDate!)}', '${i.name} luput ${_date(i.expiryDate!)}'),
              subtitle: '${_qty(i.quantity)} · ${_pointName(i.resourcePointId)}',
              onTap: () {
                _pointId = i.resourcePointId;
                _go(2);
              }),
      ]),
      group(context.tr('Families with special needs coming', 'Keluarga berkeperluan khas yang datang'), [
        for (final (c, f) in needs)
          LinkRow(
              icon: Icons.accessible,
              label: c.name,
              subtitle: [
                if (f.reducedMobility > 0) context.tr('${f.reducedMobility} wheelchair', '${f.reducedMobility} kerusi roda'),
                if (f.babies > 0) context.tr('${f.babies} babies', '${f.babies} bayi'),
                if (f.elderly > 0) context.tr('${f.elderly} elderly', '${f.elderly} warga emas'),
              ].join(' · '),
              onTap: () => _openCentre(c)),
      ]),
      SectionHeader(context.tr('About the supply list', 'Tentang senarai bekalan')),
      GroupCard(children: [
        LinkRow(
          label: context.tr('Studies behind the supply list', 'Kajian di sebalik senarai bekalan'),
          value: '${ReliefSupplies.evidence.length}',
          last: true,
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SupplySourcesScreen())),
        ),
      ]),
    ];
  }

  Widget _tiles(BuildContext context, List<Widget> t) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: kMargin),
        child: Column(children: [
          for (var i = 0; i < t.length; i += 2)
            Padding(
              padding: const EdgeInsets.only(bottom: kGap),
              // Large text gets one tile per line
              child: largeText(context)
                  ? Column(children: [t[i], const SizedBox(height: kGap), t[i + 1]])
                  : IntrinsicHeight(
                      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Expanded(child: t[i]),
                        const SizedBox(width: kGap),
                        Expanded(child: t[i + 1]),
                      ]),
                    ),
            ),
        ]),
      );

  List<Widget> _centreList(BuildContext context) {
    final shown = _centres.where((c) => switch (_filter) {
          _CentreFilter.all => true,
          _CentreFilter.open => c.isOpen,
          _CentreFilter.full => c.isOpen && c.isFull,
          _CentreFilter.closed => !c.isOpen,
        });
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(kMargin, 16, kMargin, 0),
        child: PillSegments<_CentreFilter>(
          values: _CentreFilter.values,
          selected: _filter,
          semanticsLabel: context.tr('Show centres', 'Tunjuk pusat'),
          label: (f) => switch (f) {
            _CentreFilter.all => context.tr('All', 'Semua'),
            _CentreFilter.open => context.tr('Open', 'Dibuka'),
            _CentreFilter.full => context.tr('Full', 'Penuh'),
            _CentreFilter.closed => context.tr('Closed', 'Ditutup'),
          },
          onChanged: (f) => setState(() => _filter = f),
        ),
      ),
      SectionHeader(context.tr('${shown.length} of ${_centres.length} relief centres', '${shown.length} daripada ${_centres.length} pusat pemindahan')),
      for (final c in shown)
        Padding(
          padding: const EdgeInsets.fromLTRB(kMargin, 0, kMargin, kGap),
          child: AppCard(
            onTap: () => _openCentre(c),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(c.name, style: context.text.titleLarge),
                    Text(_pointName(c.resourcePointId), style: context.text.bodyMedium),
                  ]),
                ),
                const SizedBox(width: 8),
                _centreBadge(context, c),
              ]),
              const SizedBox(height: 12),
              _Fill(c),
            ]),
          ),
        ),
    ];
  }

  void _openCentre(EvacuationPoint c, {bool arrivals = false}) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => _CentreScreen(id: c.id, dashboard: this, showArrivals: arrivals)));

  Future<void> _addCentre() async {
    final name = TextEditingController(), cap = TextEditingController();
    String? store = _pointId;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => _Sheet(
          title: context.tr('Add relief centre', 'Tambah pusat pemindahan'),
          action: context.tr('Add centre', 'Tambah pusat'),
          children: [
            TextField(controller: name, inputFormatters: safeText(80), decoration: InputDecoration(labelText: context.tr('Name', 'Nama'))),
            const SizedBox(height: 12),
            TextField(
                controller: cap,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(5)],
                decoration: InputDecoration(labelText: context.tr('Capacity (people)', 'Kapasiti (orang)'))),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: store,
              isExpanded: true,
              decoration: InputDecoration(labelText: context.tr('Supplied by store', 'Dibekalkan oleh stor')),
              items: [for (final p in _points) DropdownMenuItem(value: p.id, child: Text(p.name))],
              onChanged: (v) => set(() => store = v),
            ),
            const SizedBox(height: 8),
            Text(
                context.tr('The map pin starts at the store and is marked not checked: the public sees the centre but gets no route until it is checked.',
                    'Pin peta bermula di stor dan ditanda belum disemak: orang awam melihat pusat tetapi tiada laluan sehingga disemak.'),
                style: context.text.bodyMedium),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final p = _points.where((p) => p.id == store).firstOrNull;
    final loc = p?.location ?? GeoPoint(3.0, 101.78);
    final capacity = int.tryParse(cap.text) ?? 0;
    if (!mounted) return;
    String? added;
    await _run(() async {
      if (p?.district != null) {
        added = (await _w!.evacuation.add(_w!.session, name: name.text, capacity: capacity, resourcePointId: store, location: loc, district: p!.district)).id;
        return;
      }
      // shortcut: sample centres (Johor) have no Selangor/Melaka district, so the service's district rule is skipped here; same name and capacity checks.
      final n = name.text.trim();
      if (n.isEmpty) throw ValidationException('Please type a name.');
      if (capacity <= 0) throw ValidationException('Please type how many people fit.');
      if (_centres.any((c) => c.name.toLowerCase() == n.toLowerCase())) {
        throw ConflictException('A centre with this name is already here.');
      }
      final id = 'pps-new-${DateTime.now().microsecondsSinceEpoch}';
      await _w!.centres.put(id, EvacuationPoint(id: id, name: n, location: loc, capacity: capacity, resourcePointId: store, locationChecked: false));
      added = id;
    },
        done: context.tr('Centre added: ${name.text.trim()}', 'Pusat ditambah: ${name.text.trim()}'),
        detail: context.tr('Room for $capacity people.', 'Muat $capacity orang.'),
        undo: () => p?.district != null ? _w!.evacuation.remove(_w!.session, added!) : _w!.centres.remove(added!));
  }

  List<Widget> _supplies(BuildContext context) {
    final here = _centres.where((c) => c.isOpen && c.resourcePointId == _pointId).fold(0, (a, c) => a + c.occupancy);
    final coming = _notYetIn[_pointId] ?? 0;
    final people = here + coming;
    final lines = _lines.where((l) => !_shortOnly || l.short > 0).toList();
    return [
      if (_points.length > 1)
        Padding(
          padding: const EdgeInsets.fromLTRB(kMargin, 16, kMargin, 0),
          child: DropdownButtonFormField<String>(
            key: ValueKey('store-$_pointId'),
            initialValue: _pointId,
            isExpanded: true,
            decoration: InputDecoration(labelText: context.tr('Store', 'Stor'), filled: true, fillColor: context.colors.surface),
            items: [for (final p in _points) DropdownMenuItem(value: p.id, child: Text(p.name))],
            onChanged: (v) => setState(() => _pointId = v),
          ),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(kMargin, 16, kMargin, 0),
        child: PillSegments<int>(
          values: const [1, 3, 7],
          selected: _days,
          label: (d) => context.tr('$d ${d == 1 ? 'day' : 'days'}', '$d hari'),
          semanticsLabel: context.tr('Plan for', 'Rancang untuk'),
          onChanged: (d) {
            _days = d;
            _reload();
          },
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(kMargin, kGap, kMargin, 0),
        child: PillSegments<FoodPlan>(
          values: FoodPlan.values,
          selected: _plan,
          label: (p) => p == FoodPlan.cook ? context.tr('Cook at centre', 'Masak di pusat') : context.tr('Meal packs', 'Makanan bungkus'),
          semanticsLabel: context.tr('How food is served', 'Cara makanan disediakan'),
          onChanged: (p) {
            _plan = p;
            _reload();
          },
        ),
      ),
      NoteText(
          context.tr('Needed for $people people at the open centres this store supplies, for $_days ${_days == 1 ? 'day' : 'days'}: '
              '$here checked in now, $coming registered and not here yet.',
              'Keperluan untuk $people orang di pusat dibuka yang dibekalkan stor ini, untuk $_days hari: '
              '$here sudah daftar masuk, $coming berdaftar tetapi belum tiba.'),
          key: const ValueKey('supply-people')),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: kMargin),
        child: SwitchListTile(
          key: const ValueKey('short-only'),
          contentPadding: EdgeInsets.zero,
          title: Text(context.tr('Show only what is short', 'Tunjuk yang tidak cukup sahaja')),
          value: _shortOnly,
          onChanged: (v) => setState(() => _shortOnly = v),
        ),
      ),
      if (lines.isEmpty) NoteText(context.tr('Nothing is short.', 'Tiada yang tidak cukup.')),
      for (final g in SupplyGroup.values)
        if (lines.any((l) => l.supply.group == g)) ...[
          SectionHeader(_groupName(context, g)),
          GroupCard(children: [
            for (final (i, l) in lines.where((l) => l.supply.group == g).indexed)
              _SupplyRow(
                  line: l,
                  name: _supplyName(l.supply),
                  amount: (q) => _amount(context, l.supply, q),
                  last: i == lines.where((l) => l.supply.group == g).length - 1,
                  onTap: () => _openSupply(l.supply)),
          ]),
        ],
    ];
  }

  Future<void> _openSupply(ReliefSupply s) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => _SupplySheet(supply: s, dashboard: this),
      );

  /// Null [supply] lets the user choose the type in the sheet
  Future<void> _addStock(ReliefSupply? supply) async {
    final r = await showModalBottomSheet<({String? supplyId, String name, double quantity})>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _AddStockSheet(store: _pointName(_pointId), supply: supply, nameOf: _supplyName),
    );
    if (r == null || _pointId == null) return;
    if (!mounted) return;
    InventoryItem? added;
    await _run(() async => added = await _w!.resources.addItem(_w!.session, resourcePointId: _pointId!, name: r.name, quantity: r.quantity, supplyId: r.supplyId),
        done: context.tr('Stock added: ${r.name}', 'Stok ditambah: ${r.name}'),
        detail: context.tr('Amount: ${_qty(r.quantity)}', 'Jumlah: ${_qty(r.quantity)}'),
        undo: () => _w!.resources.removeItem(_w!.session, added!.id));
  }

  String _pointName(String? id) => _points.where((p) => p.id == id).firstOrNull?.name ?? context.tr('No store', 'Tiada stor');
  String _supplyName(ReliefSupply s) => AppScope.of(context).language == AppLanguage.ms ? s.nameMs : s.name;
  static String _date(DateTime d) => '${d.day}/${d.month}/${d.year}';
}

String _qty(double q) => q == q.roundToDouble() ? q.toStringAsFixed(0) : q.toStringAsFixed(q < 1 ? 2 : 1);

String _amount(BuildContext context, ReliefSupply s, double q) {
  final base = '${_qty(q)} ${s.unit}';
  if (s.packs.isEmpty || q <= 0) return base;
  final p = s.packs.first;
  final n = (q / p.size).ceil();
  final name = AppScope.of(context).language == AppLanguage.ms ? p.nameMs : p.name;
  return '$base ($n × $name)';
}

String _groupName(BuildContext context, SupplyGroup g) => switch (g) {
      SupplyGroup.water => context.tr('Water', 'Air'),
      SupplyGroup.food => context.tr('Food', 'Makanan'),
      SupplyGroup.softFood => context.tr('Soft food (elderly, sick, babies)', 'Makanan lembut (warga emas, sakit, bayi)'),
      SupplyGroup.bedding => context.tr('Bedding and shelter', 'Tempat tidur dan khemah'),
      SupplyGroup.hygiene => context.tr('Hygiene', 'Kebersihan'),
      SupplyGroup.baby => context.tr('Babies', 'Bayi'),
      SupplyGroup.health => context.tr('Health', 'Kesihatan'),
      SupplyGroup.clothing => context.tr('Clothing', 'Pakaian'),
      SupplyGroup.mobility => context.tr('Mobility', 'Mobiliti'),
    };

/// Icon and word, never colour alone.
Widget _centreBadge(BuildContext context, EvacuationPoint c) {
  final (text, level, icon) = !c.isOpen
      ? (context.tr('Closed', 'Ditutup'), null, Icons.do_not_disturb_on)
      : c.isFull
          ? (context.tr('Full', 'Penuh'), RiskLevel.danger, Icons.block)
          : (context.tr('Open', 'Dibuka'), RiskLevel.normal, Icons.check_circle);
  final s = RiskStyle.of(level);
  return TagBadge(text: text, color: s.onTint, tint: s.tint, icon: icon);
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value, this.icon, {super.key, required this.onTap, this.alert = false});
  final String label;
  final String value;
  final IconData icon;
  final VoidCallback onTap;
  final bool alert;

  @override
  Widget build(BuildContext context) {
    final color = alert ? RiskStyle.of(RiskLevel.danger).onTint : context.colors.primary;
    return Semantics(
      button: true,
      label: '$label: $value',
      excludeSemantics: true,
      child: AppCard(
        onTap: onTap,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Icon(icon, color: color), const Spacer(), const Chevron()]),
          const SizedBox(height: 8),
          Text(value, style: context.text.headlineSmall!.copyWith(color: alert ? color : null, fontFeatures: AppText.tabular)),
          Text(label, style: context.text.bodyMedium),
        ]),
      ),
    );
  }
}

class _Fill extends StatelessWidget {
  const _Fill(this.c);
  final EvacuationPoint c;

  @override
  Widget build(BuildContext context) {
    final here = (c.occupancy / c.capacity).clamp(0.0, 1.0), f = (c.taken / c.capacity).clamp(0.0, 1.0);
    final color = f >= 1 ? RiskStyle.of(RiskLevel.danger).color : (f >= 0.9 ? RiskStyle.of(RiskLevel.warning).color : context.colors.primary);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(context.tr('${c.taken} of ${c.capacity} places taken', '${c.taken} daripada ${c.capacity} tempat diisi'),
          style: context.text.bodyLarge!.copyWith(fontFeatures: AppText.tabular)),
      if (c.expected > 0)
        Text(context.tr('${c.occupancy} checked in · ${c.expected} on the way', '${c.occupancy} didaftar masuk · ${c.expected} dalam perjalanan'),
            style: context.text.bodyMedium!.copyWith(color: context.colors.textMuted, fontFeatures: AppText.tabular)),
      const SizedBox(height: 6),
        // Solid is checked in, lighter is held for families on the way
      ExcludeSemantics(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: Stack(children: [
            LinearProgressIndicator(value: f, minHeight: 8, color: color.withValues(alpha: 0.35), backgroundColor: context.colors.divider),
            LinearProgressIndicator(value: here, minHeight: 8, color: color, backgroundColor: Colors.transparent),
          ]),
        ),
      ),
    ]);
  }
}

class _SupplyRow extends StatelessWidget {
  const _SupplyRow({required this.line, required this.name, required this.amount, required this.onTap, this.last = false});
  final SupplyLine line;
  final String name;
  final String Function(double) amount;
  final VoidCallback onTap;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final l = line;
    final (text, level) = l.needed == null
        ? (context.tr('Stock only', 'Stok sahaja'), null)
        : l.short > 0
            ? (context.tr('Short', 'Kurang'), RiskLevel.danger)
            : (context.tr('Enough', 'Cukup'), RiskLevel.normal);
    final s = RiskStyle.of(level);
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: context.colors.divider))),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(name, style: context.text.bodyLarge),
                Text(
                    l.needed == null
                        ? context.tr('${amount(l.inStock)} in stock', '${amount(l.inStock)} dalam stok')
                        : context.tr('Have ${_qty(l.inStock)}, need ${amount(l.needed!)}', 'Ada ${_qty(l.inStock)}, perlu ${amount(l.needed!)}'),
                    style: context.text.bodyMedium!.copyWith(fontFeatures: AppText.tabular)),
              ]),
            ),
            const SizedBox(width: 8),
            StatusPill(text: text, color: s.onTint, tint: s.tint, icon: s.icon, fontSize: 13),
            const SizedBox(width: 4),
            const Chevron(),
          ]),
        ),
      ),
    );
  }
}

class _Sheet extends StatelessWidget {
  const _Sheet({required this.title, required this.action, required this.children});
  final String title;
  final String action;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(kMargin, 16, kMargin, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: context.text.titleLarge),
            const SizedBox(height: 16),
            ...children,
            const SizedBox(height: 16),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(action)),
          ]),
        ),
      );
}

class _AddStockSheet extends StatefulWidget {
  const _AddStockSheet({required this.store, required this.supply, required this.nameOf});
  final String store;
  final ReliefSupply? supply;
  final String Function(ReliefSupply) nameOf;

  @override
  State<_AddStockSheet> createState() => _AddStockSheetState();
}

class _AddStockSheetState extends State<_AddStockSheet> {
  ReliefSupply? _s;
  PackSize? _pack; // null means loose
  final _name = TextEditingController();
  final _count = TextEditingController(text: '1');

  String _auto = '';
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _pick(widget.supply);
  }

  @override
  void dispose() {
    _name.dispose();
    _count.dispose();
    super.dispose();
  }

  String _packName(PackSize p) => AppScope.read(context).language == AppLanguage.ms ? p.nameMs : p.name;

  String _autoName() {
    final s = _s;
    if (s == null) return '';
    return _pack == null ? widget.nameOf(s) : '${widget.nameOf(s)} (${_packName(_pack!)})';
  }

  /// Keeps the user's own typed name
  void _refillName() {
    if (_name.text.trim().isEmpty || _name.text == _auto) _name.text = _auto = _autoName();
  }

  void _pick(ReliefSupply? s) {
    _s = s;
    _pack = s == null || s.packs.isEmpty ? null : s.packs.first;
    _refillName();
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    final unit = _pack == null ? (s?.unit ?? context.tr('items', 'barang')) : _packName(_pack!);
    final count = double.tryParse(_count.text.trim());
    final total = count == null || _pack == null ? null : count * _pack!.size;
    return Padding(
      padding: EdgeInsets.fromLTRB(kMargin, 16, kMargin, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(context.tr('Add stock to ${widget.store}', 'Tambah stok ke ${widget.store}'), style: context.text.titleLarge),
          const SizedBox(height: 16),
          DropdownButtonFormField<String?>(
            key: const ValueKey('stock-type'),
            initialValue: s?.id,
            isExpanded: true,
            decoration: InputDecoration(labelText: context.tr('Supply type', 'Jenis bekalan')),
            items: [
              DropdownMenuItem(value: null, child: Text(context.tr('Other (not on the list)', 'Lain-lain (tiada dalam senarai)'))),
              for (final x in ReliefSupplies.all) DropdownMenuItem(value: x.id, child: Text(widget.nameOf(x), overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) => setState(() => _pick(v == null ? null : ReliefSupplies.byId(v))),
          ),
          if (s != null && s.packs.isNotEmpty) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<PackSize?>(
              key: ValueKey('stock-size-${s.id}'),
              initialValue: _pack,
              isExpanded: true,
              decoration: InputDecoration(labelText: context.tr('Size', 'Saiz')),
              items: [
                for (final p in s.packs) DropdownMenuItem(value: p, child: Text(_packName(p))),
                DropdownMenuItem(value: null, child: Text(context.tr('Loose, in ${s.unit}', 'Longgar, dalam ${s.unit}'))),
              ],
              onChanged: (p) => setState(() {
                _pack = p;
                _refillName();
              }),
            ),
          ],
          const SizedBox(height: 12),
          CardLabel(context.tr('How many ($unit)', 'Berapa ($unit)')),
          const SizedBox(height: 4),
          _HoldStepper(controller: _count, onChanged: () => setState(() {})),
          if (total != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('= ${_qty(total)} ${s!.unit}', key: const ValueKey('stock-total'), style: context.text.bodyMedium),
            ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('stock-name'),
            controller: _name,
            inputFormatters: safeText(80),
            decoration: InputDecoration(
                labelText: context.tr('Item name (optional)', 'Nama barang (pilihan)'),
                helperText: context.tr('Filled in from the supply type; add a brand if you like', 'Diisi daripada jenis bekalan; tambah jenama jika mahu')),
          ),
          const SizedBox(height: 16),
          FilledButton(
            key: const ValueKey('stock-add'),
            onPressed: () {
              final n = double.tryParse(_count.text.trim()) ?? -1;
              final name = _name.text.trim().isEmpty ? _autoName() : _name.text.trim();
              Navigator.pop(context, (supplyId: s?.id, name: name, quantity: _pack == null ? n : n * _pack!.size));
            },
            child: Text(context.tr('Add stock', 'Tambah stok')),
          ),
        ]),
      ),
    );
  }
}

/// Holding speeds up through steps of 1, 5, 10 and 50.
class _HoldStepper extends StatefulWidget {
  const _HoldStepper({required this.controller, required this.onChanged});
  final TextEditingController controller;
  final VoidCallback onChanged;

  @override
  State<_HoldStepper> createState() => _HoldStepperState();
}

class _HoldStepperState extends State<_HoldStepper> {
  Timer? _timer;
  int _ticks = 0;

  static int stepFor(int ticks) => ticks < 10 ? 1 : ticks < 25 ? 5 : ticks < 40 ? 10 : 50;

  void _add(int by) {
    final now = double.tryParse(widget.controller.text.trim()) ?? 0;
    final next = (now + by) < 0 ? 0.0 : now + by;
    widget.controller.text = _qty(next);
    widget.onChanged();
  }

  void _start(int sign) {
    _ticks = 0;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 120), (_) => _add(sign * stepFor(_ticks++)));
  }

  void _stop() => _timer?.cancel();

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Widget _button(BuildContext context, IconData icon, String label, int sign, String key) => Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: GestureDetector(
          key: ValueKey(key),
          onTap: () => _add(sign),
          onLongPressStart: (_) => _start(sign),
          onLongPressEnd: (_) => _stop(),
          onLongPressCancel: _stop,
          child: Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(color: context.colors.primaryTint, borderRadius: BorderRadius.circular(28)),
            child: Icon(icon, color: context.colors.primary),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Row(children: [
        _button(context, Icons.remove, context.tr('One less (hold to go faster)', 'Kurang satu (tahan untuk lebih cepat)'), -1, 'qty-minus'),
        const SizedBox(width: kGap),
        Expanded(
          child: TextField(
            key: const ValueKey('qty-field'),
            controller: widget.controller,
            inputFormatters: amountText,
            textAlign: TextAlign.center,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: context.text.titleLarge!.copyWith(fontFeatures: AppText.tabular),
            onChanged: (_) => widget.onChanged(),
          ),
        ),
        const SizedBox(width: kGap),
        _button(context, Icons.add, context.tr('One more (hold to go faster)', 'Tambah satu (tahan untuk lebih cepat)'), 1, 'qty-plus'),
      ]);
}

Future<double?> _askNumber(BuildContext context, String title, {String? unit, String? initial}) async {
  final t = TextEditingController(text: initial);
  final hint = context.tr('Type a number, like 12.', 'Taip nombor, contoh 12.');
  // Save stays off until the box holds a real number, and the box says why
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, redraw) {
        final good = double.tryParse(t.text.trim()) != null;
        return AlertDialog(
          title: Text(title),
          content: TextField(
            controller: t,
            autofocus: true,
            inputFormatters: amountText,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => redraw(() {}),
            decoration: InputDecoration(suffixText: unit, errorText: good || t.text.isEmpty ? null : hint),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(context.tr('Cancel', 'Batal'))),
            FilledButton(onPressed: good ? () => Navigator.pop(ctx, true) : null, child: Text(context.tr('Save', 'Simpan'))),
          ],
        );
      },
    ),
  );
  return ok == true ? double.tryParse(t.text.trim()) : null;
}

Future<bool> _confirm(BuildContext context, String title, String body, String action) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(context.tr('Cancel', 'Batal'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
        ],
      ),
    ) ==
    true;

Widget _familyFacts(BuildContext context, Iterable<HeadcountRow> rows) {
  int sum(int Function(HeadcountRow) f) => rows.fold(0, (a, r) => a + f(r));
  return Wrap(spacing: 16, runSpacing: 8, children: [
    for (final (label, n) in [
      (context.tr('Families', 'Keluarga'), sum((r) => r.households)),
      (context.tr('People to plan for', 'Orang untuk dirancang'), sum((r) => r.total)),
      (context.tr('Checked in now', 'Sudah daftar masuk'), sum((r) => r.checkedIn)),
      (context.tr('Need sanitary pads', 'Perlu tuala wanita'), sum((r) => r.padUsers)),
      (context.tr('Families asking for paracetamol', 'Keluarga meminta parasetamol'), sum((r) => r.paracetamol)),
      (context.tr('Babies', 'Bayi'), sum((r) => r.babies)),
      (context.tr('Elderly', 'Warga emas'), sum((r) => r.elderly)),
      (context.tr('Need wheelchair', 'Perlu kerusi roda'), sum((r) => r.reducedMobility)),
    ])
      Text('$label: $n', style: context.text.bodyLarge!.copyWith(fontFeatures: AppText.tabular)),
  ]);
}

class _PeopleScreen extends StatelessWidget {
  const _PeopleScreen({required this.dashboard});
  final _StaffDashboardState dashboard;

  @override
  Widget build(BuildContext context) {
    final d = dashboard;
    final open = d._centres.where((c) => c.isOpen).toList()..sort((a, b) => b.occupancy.compareTo(a.occupancy));
    return SubPage(title: context.tr('People sheltered', 'Mangsa ditempatkan'), children: [
      SectionHeader(context.tr('Families who told us they are coming', 'Keluarga yang memaklumkan kedatangan')),
      GroupCard(children: [
        Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: _familyFacts(context, d._families.values)),
      ]),
      SectionHeader(context.tr('By centre (open centres, most people first)', 'Mengikut pusat (pusat dibuka, paling ramai dahulu)')),
      for (final c in open)
        Padding(
          padding: const EdgeInsets.fromLTRB(kMargin, 0, kMargin, kGap),
          child: AppCard(
            onTap: () => d._openCentre(c),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(c.name, style: context.text.titleMedium),
              const SizedBox(height: 6),
              _Fill(c),
            ]),
          ),
        ),
    ]);
  }
}

class _CentreScreen extends StatefulWidget {
  const _CentreScreen({required this.id, required this.dashboard, this.showArrivals = false});
  final String id;
  final _StaffDashboardState dashboard;

  final bool showArrivals;

  @override
  State<_CentreScreen> createState() => _CentreScreenState();
}

class _CentreScreenState extends State<_CentreScreen> {
  int _familySize = 4;
  List<NearbyEvacuation>? _options;

  _StaffDashboardState get d => widget.dashboard;
  StaffWorkspace get w => d._w!;
  final _arrivalsKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    if (widget.showArrivals) WidgetsBinding.instance.addPostFrameCallback((_) => _toArrivals());
  }

  void _toArrivals() {
    final at = _arrivalsKey.currentContext;
    if (at != null) Scrollable.ensureVisible(at, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  /// Keeps this phone's own practice headcount in step
  Future<void> _family(HeadcountEntry e, Future<HeadcountEntry> Function() change, String done) async {
    final mine = e.id == StaffWorkspace.thisPhone && !d._app.reports.reachesStaff;
    await d._run(() async {
      final after = await change();
      if (mine && after.status != e.status) await d._app.setHeadcountStatus(after.status);
    }, done: done, undo: () async {
      await w.headcount.undoConfirm(w.session, e);
      if (mine) await d._app.setHeadcountStatus(e.status);
    });
    if (mounted) setState(() {});
  }

  Future<int?> _askPeople(String title, int initial) async {
    final n = await _askNumber(context, title, initial: '$initial');
    return n == null || n != n.roundToDouble() ? null : n.round();
  }

  Widget _arrival(BuildContext context, HeadcountEntry e, bool last) {
    final now = DateTime.now();
    final name = e.label ?? context.tr('Family', 'Keluarga');
    final people = context.tr('${e.total} ${e.total == 1 ? 'person' : 'people'} said they are coming', '${e.total} orang akan datang');
    final left = e.submittedAt.add(holdPlacesFor).difference(now);
    final hours = (left.inMinutes / 60).ceil();
    final (icon, status) = switch (e.status) {
      HeadcountStatus.arrived => (Icons.how_to_reg, context.tr('Checked in: ${e.arrivedPeople} here', 'Didaftar masuk: ${e.arrivedPeople} di sini')),
      _ when e.isLapsed(now) => (Icons.schedule, context.tr('Late: hold ended, places given back', 'Lewat: tempat sudah dilepaskan')),
      _ => (Icons.directions_walk, context.tr('On the way: places held $hours h more', 'Dalam perjalanan: tempat ditahan $hours jam lagi')),
    };
    final checkedIn = e.status == HeadcountStatus.arrived;
    return Padding(
      key: ValueKey('arrival-${e.id}'),
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(name, style: context.text.titleMedium),
        Text(people, style: context.text.bodyMedium!.copyWith(fontFeatures: AppText.tabular)),
        const SizedBox(height: 4),
        Row(children: [
          Icon(icon, size: 18, color: checkedIn ? context.colors.primary : context.colors.textMuted),
          const SizedBox(width: 6),
          Expanded(child: Text(status, style: context.text.bodyMedium!.copyWith(fontFeatures: AppText.tabular))),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          if (!checkedIn) ...[
            Expanded(
              child: FilledButton.icon(
                key: ValueKey('arrival-in-${e.id}'),
                onPressed: () => _family(e, () => w.headcount.confirmArrived(w.session, e.id),
                    context.tr('$name checked in: ${e.total} people', '$name didaftar masuk: ${e.total} orang')),
                icon: const Icon(Icons.check),
                label: Text(context.tr('Arrived', 'Tiba')),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                key: ValueKey('arrival-none-${e.id}'),
                onPressed: () => _family(e, () => w.headcount.confirmLeft(w.session, e.id),
                    context.tr('$name: places given back', '$name: tempat dilepaskan')),
                child: Text(context.tr('Not coming', 'Tidak datang')),
              ),
            ),
            IconButton(
              key: ValueKey('arrival-some-in-${e.id}'),
              tooltip: context.tr('How many came?', 'Berapa orang yang tiba?'),
              icon: const Icon(Icons.edit_outlined),
              onPressed: () async {
                final n = await _askPeople(context.tr('How many came?', 'Berapa orang yang tiba?'), e.total);
                if (n != null && context.mounted) {
                  await _family(e, () => w.headcount.confirmArrived(w.session, e.id, people: n),
                      context.tr('$name checked in: $n people', '$name didaftar masuk: $n orang'));
                }
              },
            ),
          ] else ...[
            Expanded(
              child: OutlinedButton.icon(
                key: ValueKey('arrival-out-${e.id}'),
                onPressed: () => _family(e, () => w.headcount.confirmLeft(w.session, e.id),
                    context.tr('$name checked out', '$name didaftar keluar')),
                icon: const Icon(Icons.logout),
                label: Text(context.tr('All left', 'Semua keluar')),
              ),
            ),
            IconButton(
              key: ValueKey('arrival-some-out-${e.id}'),
              tooltip: context.tr('How many left?', 'Berapa orang yang keluar?'),
              icon: const Icon(Icons.edit_outlined),
              onPressed: () async {
                final n = await _askPeople(context.tr('How many left?', 'Berapa orang yang keluar?'), e.arrivedPeople);
                if (n != null && context.mounted) {
                  await _family(e, () => w.headcount.confirmLeft(w.session, e.id, people: n),
                      context.tr('$name: $n checked out', '$name: $n didaftar keluar'));
                }
              },
            ),
          ],
        ]),
        if (!last) ...[const SizedBox(height: 12), Divider(height: 1, color: context.colors.divider)],
      ]),
    );
  }

  Future<void> _change(Future<void> Function() f, {String? done, Future<void> Function()? undo}) async {
    await d._run(f, done: done, undo: undo);
    if (mounted) setState(() => _options = null);
  }

  @override
  Widget build(BuildContext context) {
    final c = d._centres.where((x) => x.id == widget.id).firstOrNull;
    if (c == null) return const SizedBox.shrink();
    final fam = d._families[c.id];
    final arrivals = d._arrivals[c.id] ?? const <HeadcountEntry>[];
    final waiting = arrivals.where((e) => e.status == HeadcountStatus.onTheWay).length;
    return SubPage(title: c.name, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 0),
        child: AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [Expanded(child: CardLabel(context.tr('People here now', 'Orang di sini sekarang'))), _centreBadge(context, c)]),
            const SizedBox(height: 8),
            _Fill(c),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: c.occupancy == 0 ? null : () => _change(() => w.evacuation.setOccupancy(w.session, c.id, c.occupancy - 1)),
                  icon: const Icon(Icons.remove),
                  label: Text(context.tr('Left', 'Keluar')),
                ),
              ),
              const SizedBox(width: kGap),
              Expanded(
                child: FilledButton.icon(
                  onPressed: c.occupancy >= c.capacity || !c.isOpen
                      ? null
                      : () => _change(() => w.evacuation.setOccupancy(w.session, c.id, c.occupancy + 1)),
                  icon: const Icon(Icons.add),
                  label: Text(context.tr('Arrived', 'Tiba')),
                ),
              ),
            ]),
            TextButton(
              onPressed: () async {
                final n = await _askNumber(context, context.tr('People here now', 'Orang di sini sekarang'), initial: '${c.occupancy}');
                if (n != null && context.mounted) {
                  final before = c.occupancy;
                  await _change(() => w.evacuation.setOccupancy(w.session, c.id, n.round()),
                      done: context.tr('Count saved. ${n.round()} people here now.', 'Bilangan disimpan. ${n.round()} orang di sini sekarang.'),
                      undo: () => w.evacuation.setOccupancy(w.session, c.id, before));
                }
              },
              child: Text(context.tr('Set the count', 'Tetapkan bilangan')),
            ),
            if (arrivals.isNotEmpty)
              TextButton.icon(
                key: const ValueKey('go-arrivals'),
                onPressed: _toArrivals,
                icon: const Icon(Icons.how_to_reg_outlined),
                label: Text(waiting > 0
                    ? context.tr('Check families in or out ($waiting on the way)', 'Daftar masuk atau keluar keluarga ($waiting dalam perjalanan)')
                    : context.tr('Check families in or out', 'Daftar masuk atau keluar keluarga')),
              ),
          ]),
        ),
      ),
      SectionHeader(key: _arrivalsKey, context.tr('Families coming and checked in', 'Keluarga yang datang dan didaftar masuk')),
      GroupCard(children: [
        if (arrivals.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(context.tr('No families have said they are coming.', 'Tiada keluarga memaklumkan kedatangan.'), style: context.text.bodyLarge),
          ),
        for (final (i, e) in arrivals.indexed) _arrival(context, e, i == arrivals.length - 1),
      ]),
      SectionHeader(context.tr('Status', 'Status')),
      GroupCard(children: [
        // Own Material so the ripple shows on the white card
        Material(
          type: MaterialType.transparency,
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(context.tr('Open to evacuees', 'Dibuka kepada mangsa')),
            subtitle: Text(c.isOpen
                ? context.tr('The public sees it as a place to go', 'Orang awam melihatnya sebagai tempat dituju')
                : context.tr('The public sees it as not open', 'Orang awam melihatnya sebagai belum dibuka')),
            value: c.isOpen,
            onChanged: (open) async {
              if (!open &&
                  c.occupancy > 0 &&
                  !await _confirm(
                      context,
                      context.tr('Close ${c.name}?', 'Tutup ${c.name}?'),
                      context.tr('${c.occupancy} people are still recorded here. The public will see it as not open; set the count to 0 when everyone has gone home.',
                          '${c.occupancy} orang masih direkodkan di sini. Orang awam akan melihatnya sebagai belum dibuka; tetapkan bilangan kepada 0 apabila semua sudah pulang.'),
                      context.tr('Close centre', 'Tutup pusat'))) {
                return;
              }
              if (!context.mounted) return;
              await _change(() => w.evacuation.setOpen(w.session, c.id, open),
                  done: open ? context.tr('${c.name} is open now.', '${c.name} dibuka sekarang.') : context.tr('${c.name} is closed now.', '${c.name} ditutup sekarang.'),
                  undo: () => w.evacuation.setOpen(w.session, c.id, !open));
            },
          ),
        ),
      ]),
      SectionHeader(context.tr('Families who told us they are coming', 'Keluarga yang memaklumkan kedatangan')),
      GroupCard(children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: fam == null ? Text(context.tr('None yet', 'Belum ada'), style: context.text.bodyLarge) : _familyFacts(context, [fam]),
        ),
      ]),
      SectionHeader(context.tr('Send a family to another centre', 'Hantar keluarga ke pusat lain')),
      GroupCard(children: [
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: Text(context.tr('Family size', 'Saiz keluarga'), style: context.text.bodyLarge)),
          IconButton(
              tooltip: context.tr('Fewer people', 'Kurang orang'),
              onPressed: _familySize <= 1 ? null : () => setState(() => (_familySize--, _options = null)),
              icon: const Icon(Icons.remove_circle_outline)),
          Text('$_familySize', style: context.text.titleLarge!.copyWith(fontFeatures: AppText.tabular)),
          IconButton(
              tooltip: context.tr('More people', 'Lebih orang'),
              onPressed: _familySize >= 30 ? null : () => setState(() => (_familySize++, _options = null)),
              icon: const Icon(Icons.add_circle_outline)),
        ]),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: () async {
            final fail = context.tr('Could not look for centres. Check your internet.', 'Tidak dapat mencari pusat. Semak internet.');
            try {
              final list = (await w.evacuation.nearest(c.location, space: _familySize, limit: 4)).where((n) => n.point.id != c.id).take(3).toList();
              if (mounted) setState(() => _options = list);
            } catch (_) {
              if (context.mounted) await showProblem(context, fail);
            }
          },
          child: Text(context.tr('Find centres with space', 'Cari pusat yang ada ruang')),
        ),
        if (_options != null && _options!.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
                context.tr('No open centre has space for $_familySize people. Ask the district to open another centre.',
                    'Tiada pusat dibuka yang ada ruang untuk $_familySize orang. Minta daerah membuka pusat lain.'),
                style: context.text.bodyLarge),
          ),
        for (final (i, n) in (_options ?? const <NearbyEvacuation>[]).indexed)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(n.point.name),
            subtitle: Text(context.tr('${n.distanceKm.toStringAsFixed(1)} km away · ${n.point.spacesLeft} spaces left',
                '${n.distanceKm.toStringAsFixed(1)} km · ${n.point.spacesLeft} tempat kosong')),
            leading: CircleAvatar(child: Text('${i + 1}')),
          ),
        const SizedBox(height: 12),
      ]),
      SectionHeader(context.tr('Details', 'Butiran')),
      GroupCard(children: [
        ListTile(contentPadding: EdgeInsets.zero, title: Text(context.tr('Supplied by', 'Dibekalkan oleh')), subtitle: Text(d._pointName(c.resourcePointId))),
        ListTile(contentPadding: EdgeInsets.zero, title: Text(context.tr('District', 'Daerah')), subtitle: Text(c.district ?? '—')),
        ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(context.tr('Map pin', 'Pin peta')),
            subtitle: Text(c.locationChecked
                ? context.tr('Checked: the public gets a route', 'Disemak: orang awam mendapat laluan')
                : context.tr('Not checked: the public gets no route', 'Belum disemak: orang awam tiada laluan'))),
      ]),
      Padding(
        padding: const EdgeInsets.fromLTRB(kMargin, 24, kMargin, 0),
        child: TextButton.icon(
          style: TextButton.styleFrom(foregroundColor: AppColors.sos),
          onPressed: () async {
            if (!await _confirm(
                context,
                context.tr('Delete ${c.name}?', 'Padam ${c.name}?'),
                context.tr('Only for a centre added by mistake. A centre with people recorded cannot be deleted.',
                    'Hanya untuk pusat yang ditambah secara tersilap. Pusat yang masih ada orang tidak boleh dipadam.'),
                context.tr('Delete', 'Padam'))) {
              return;
            }
            if (!context.mounted) return;
            final nav = Navigator.of(context);
            final sent = await holdAndShow(context,
                done: context.tr('${c.name} will be deleted.', '${c.name} akan dipadam.'),
                detail: context.tr('Tap Undo to keep it.', 'Ketik Batal semula untuk menyimpannya.'),
                send: () async {
                  await w.evacuation.remove(w.session, c.id);
                  await d._reload();
                });
            if (sent && nav.mounted) nav.pop();
          },
          icon: const Icon(Icons.delete_outline),
          label: Text(context.tr('Delete centre', 'Padam pusat')),
        ),
      ),
    ]);
  }
}

class _SupplySheet extends StatefulWidget {
  const _SupplySheet({required this.supply, required this.dashboard});
  final ReliefSupply supply;
  final _StaffDashboardState dashboard;

  @override
  State<_SupplySheet> createState() => _SupplySheetState();
}

class _SupplySheetState extends State<_SupplySheet> {
  _StaffDashboardState get d => widget.dashboard;
  StaffWorkspace get w => d._w!;

  Future<void> _change(Future<void> Function() f, String done, Future<void> Function() undo) async {
    await d._run(f, done: done, undo: undo);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.supply;
    final line = d._lines.where((l) => l.supply.id == s.id).firstOrNull;
    final stock = d._items.where((i) => i.supplyId == s.id && i.resourcePointId == d._pointId).toList();
    final others = d._points.where((p) => p.id != d._pointId).toList();
    String amount(double q) => _amount(context, s, q);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.95,
      builder: (context, scroll) => ListView(controller: scroll, padding: const EdgeInsets.fromLTRB(kMargin, 16, kMargin, 32), children: [
        Text(d._supplyName(s), style: context.text.titleLarge),
        const SizedBox(height: 4),
        Text(
          line?.needed == null
              ? context.tr('${amount(line?.inStock ?? 0)} in stock at ${d._pointName(d._pointId)}', '${amount(line?.inStock ?? 0)} dalam stok di ${d._pointName(d._pointId)}')
              : context.tr('Have ${amount(line!.inStock)}; need ${amount(line.needed!)} for ${d._days} days',
                  'Ada ${amount(line.inStock)}; perlu ${amount(line.needed!)} untuk ${d._days} hari'),
          key: const ValueKey('supply-have-need'),
          style: context.text.bodyLarge,
        ),
        if (s.counted) ...[
          const SizedBox(height: 4),
          Text(_rule(context, s), style: context.text.bodyMedium),
        ],
        if (s.plan != null && s.plan != d._plan) ...[
          const SizedBox(height: 4),
          Text(
              s.plan == FoodPlan.cook
                  ? context.tr('Counted only when food is cooked at the centre.', 'Dikira hanya apabila makanan dimasak di pusat.')
                  : context.tr('Counted only when meal packs are delivered.', 'Dikira hanya apabila makanan bungkus dihantar.'),
              style: context.text.bodyMedium),
        ],
        if (s.note != null) ...[
          const SizedBox(height: 12),
          AmberBanner(s.note!),
        ],
        const SizedBox(height: 16),
        CardLabel(context.tr('Stock lines', 'Baris stok')),
        if (stock.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(context.tr('No stock recorded yet.', 'Belum ada stok direkodkan.'), style: context.text.bodyLarge),
          ),
        for (final i in stock)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: AppCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(i.name, style: context.text.titleMedium),
                Text(
                    '${amount(i.quantity)}${i.expiryDate == null ? '' : context.tr(' · expires ${_StaffDashboardState._date(i.expiryDate!)}', ' · luput ${_StaffDashboardState._date(i.expiryDate!)}')}',
                    style: context.text.bodyLarge!.copyWith(fontFeatures: AppText.tabular)),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  OutlinedButton(
                    onPressed: () async {
                      final n = await _askNumber(context, context.tr('Received', 'Diterima'), unit: s.unit);
                      if (n == null || !context.mounted) return;
                      await _change(() => w.resources.changeQuantity(w.session, i.id, n), context.tr('Added ${amount(n)} of ${i.name}.', 'Ditambah ${amount(n)} ${i.name}.'),
                          () => w.resources.changeQuantity(w.session, i.id, -n));
                    },
                    child: Text(context.tr('Received', 'Diterima')),
                  ),
                  OutlinedButton(
                    onPressed: () async {
                      final n = await _askNumber(context, context.tr('Given out', 'Diagihkan'), unit: s.unit);
                      if (n == null || !context.mounted) return;
                      await _change(() => w.resources.changeQuantity(w.session, i.id, -n), context.tr('Gave out ${amount(n)} of ${i.name}.', 'Diagihkan ${amount(n)} ${i.name}.'),
                          () => w.resources.changeQuantity(w.session, i.id, n));
                    },
                    child: Text(context.tr('Given out', 'Diagihkan')),
                  ),
                  if (others.isNotEmpty)
                    TextButton(
                      onPressed: () async {
                        final to = others.length == 1
                            ? others.first
                            : await showDialog<ResourcePoint>(
                                context: context,
                                builder: (ctx) => SimpleDialog(title: Text(context.tr('Move to', 'Pindah ke')), children: [
                                  for (final p in others) SimpleDialogOption(onPressed: () => Navigator.pop(ctx, p), child: Text(p.name)),
                                ]),
                              );
                        if (to == null || !context.mounted) return;
                        final n = await _askNumber(context, context.tr('Move to ${to.name}', 'Pindah ke ${to.name}'), unit: s.unit);
                        if (n == null || !context.mounted) return;
                        InventoryItem? landed;
                        await _change(() async => landed = await w.resources.transfer(w.session, i.id, to.id, n),
                            context.tr('Moved ${amount(n)} to ${to.name}.', 'Dipindah ${amount(n)} ke ${to.name}.'),
                            () => w.resources.transfer(w.session, landed!.id, i.resourcePointId, n));
                      },
                      child: Text(context.tr('Move to another store', 'Pindah ke stor lain')),
                    ),
                ]),
              ]),
            ),
          ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () async {
            await d._addStock(s);
            if (mounted) setState(() {});
          },
          icon: const Icon(Icons.add),
          label: Text(context.tr('Add stock line', 'Tambah baris stok')),
        ),
        const SizedBox(height: 24),
        CardLabel(context.tr('Why it is on the list', 'Sebab ia dalam senarai')),
        for (final k in s.why)
          if (ReliefSupplies.source(k) case final e?)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('${e.finding}\n${e.cite.split('.').first}. DOI ${e.doi}', style: context.text.bodyMedium),
            ),
      ]),
    );
  }

  static String _rule(BuildContext context, ReliefSupply s) {
    final a = _qty(s.amount!), u = s.unit;
    return switch (s.per!) {
      SupplyPer.personDay => context.tr('Target: $a $u per person per day', 'Sasaran: $a $u seorang sehari'),
      SupplyPer.person => context.tr('Target: $a $u per person for the stay', 'Sasaran: $a $u seorang sepanjang penempatan'),
      SupplyPer.padUser => context.tr('Target: $a $u per person who needs them, for the stay; half for people who did not register',
          'Sasaran: $a $u setiap orang yang memerlukannya sepanjang penempatan; separuh bagi yang tidak mendaftar'),
      SupplyPer.elderlyDay => context.tr('Target: $a $u per person aged 60+ per day', 'Sasaran: $a $u setiap warga emas 60+ sehari'),
      SupplyPer.babyDay => context.tr('Target: $a $u per baby or toddler per day', 'Sasaran: $a $u setiap bayi sehari'),
      SupplyPer.family => context.tr('Target: $a $u per family that asked for it', 'Sasaran: $a $u setiap keluarga yang memintanya'),
      SupplyPer.mobility => context.tr('Target: $a per person who uses a wheelchair or walking aid',
          'Sasaran: $a untuk setiap orang yang menggunakan kerusi roda atau alat bantu jalan'),
    };
  }
}

class SupplySourcesScreen extends StatefulWidget {
  const SupplySourcesScreen({super.key});

  @override
  State<SupplySourcesScreen> createState() => _SupplySourcesScreenState();
}

class _SupplySourcesScreenState extends State<SupplySourcesScreen> {
  String? _copied;
  Timer? _timer;

  /// The card itself says "Copied" for 2 seconds, no pop-up
  void _copy(String doi) {
    Clipboard.setData(ClipboardData(text: 'https://doi.org/$doi'));
    _timer?.cancel();
    setState(() => _copied = doi);
    _timer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = null);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SubPage(
        title: context.tr('Studies behind the supply list', 'Kajian di sebalik senarai bekalan'),
        help: context.tr('Flood and shelter studies from 2023-2026, plus the Sphere Handbook for water and energy. Tap a study to copy its DOI link.',
            'Kajian banjir dan pusat pemindahan 2023-2026, serta Buku Panduan Sphere untuk air dan tenaga. Ketik kajian untuk menyalin pautan DOI.'),
        children: [
          const SizedBox(height: 4),
          for (final e in ReliefSupplies.evidence)
            Padding(
              padding: const EdgeInsets.fromLTRB(kMargin, kGap, kMargin, 0),
              child: AppCard(
                onTap: () => _copy(e.doi),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(e.cite, style: context.text.titleMedium),
                  const SizedBox(height: 6),
                  Text(e.finding, style: context.text.bodyLarge),
                  const SizedBox(height: 6),
                  AnimatedSwitcher(
                    duration: motion(context, kOpenTime),
                    child: _copied == e.doi
                        ? Row(key: const ValueKey('copied'), children: [
                            Icon(Icons.check_circle, size: 18, color: context.colors.primary),
                            const SizedBox(width: 6),
                            Text(context.tr('Link copied', 'Pautan disalin'), style: context.text.labelLarge!.copyWith(color: context.colors.primary)),
                          ])
                        : Text('DOI ${e.doi}', key: const ValueKey('doi'), style: context.text.bodyMedium!.copyWith(color: context.colors.primary)),
                  ),
                ]),
              ),
            ),
        ],
      );
}
