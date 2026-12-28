import 'dart:async';

import 'package:flood_core/flood_core.dart';
import 'package:flutter/gestures.dart' show GestureBinding, PointerDownEvent, PointerEvent;
import 'package:flutter/services.dart' show Clipboard, ClipboardData, FilteringTextInputFormatter, LengthLimitingTextInputFormatter;
// Table also exists in Flutter; this file uses flood_core's.
import 'package:material_ui/material_ui.dart' hide Table;

import '../../app/app_controller.dart';
import '../../security/staff_passkeys.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/pill_nav.dart';
import '../../widgets/result_dialog.dart';
import '../../widgets/skeleton.dart';
import 'centre_pin_screen.dart';
import 'staff_lock_screen.dart';
import 'staff_sign_in.dart';

/// What the staff pages work on: the real tables after sign-in, or practice data in sample mode.
class StaffWorkspace {
  /// Practice data, where [centres] is the public list itself
  StaffWorkspace._(this.centres)
      : live = null,
        session = StaffSession(StaffAccount(id: 'practice', fullName: 'Practice admin', username: 'admin1', role: StaffRole.superAdmin)) {
    evacuation = EvacuationService(points: centres, newId: sequentialIds('pps-new'));
    resources = ResourceService(
        points: _points, items: MemoryTable<InventoryItem>(), catalogue: MemoryTable<CatalogueUnit>(),
        evacuationPoints: centres, newId: sequentialIds('stock'));
    headcount = HeadcountService(entries: _families, evacuationPoints: centres, newId: sequentialIds('hc'));
  }

  StaffWorkspace.live(LiveStaff staff, this.session)
      : live = staff,
        centres = staff.centres,
        evacuation = staff.evacuation,
        resources = staff.resources,
        headcount = staff.headcount;

  final Table<EvacuationPoint> centres;

  /// Null in sample mode
  final LiveStaff? live;
  final StaffSession session;
  final _points = MemoryTable<ResourcePoint>();
  final _families = MemoryTable<HeadcountEntry>();
  late final EvacuationService evacuation;
  late final ResourceService resources;
  late final HeadcountService headcount;

  static Future<StaffWorkspace> forApp(AppController app) async {
    final source = app.deps.centres;
    final w = StaffWorkspace._(source);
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

  /// Goes up after each reload, so pages opened from here redraw too
  final _reloads = ValueNotifier<int>(0);
  StreamSubscription<void>? _live;
  Timer? _liveWait;
  bool _loaded = false;

  /// The last load failed, so the numbers may be old
  bool _loadFailed = false;

  List<SupplyLine> get _lines => _linesByPoint[_pointId] ?? const [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _app = AppScope.read(context);
    final staff = _app.deps.staff;
    if (staff == null) {
      () async {
        _w = await StaffWorkspace.forApp(_app);
        await _reload();
      }();
      return;
    }
    // Changes by other staff and by families on the way
    _live = _app.deps.centreChanges?.listen((_) {
      if (_w == null || (_liveWait?.isActive ?? false)) return;
      _liveWait = Timer(const Duration(milliseconds: 500), _refresh);
    });
    GestureBinding.instance.pointerRouter.addGlobalRoute(_touched);
    _life = AppLifecycleListener(onResume: () {
      if (staff.idle) _lock();
    });
    if (staff.session == null) return;
    if (staff.idle) WidgetsBinding.instance.addPostFrameCallback((_) => _lock());
    _signedIn();
  }

  bool _started = false;
  Timer? _idle;
  AppLifecycleListener? _life;
  bool _locked = false;

  void _touched(PointerEvent e) {
    if (e is PointerDownEvent && !_locked && _w != null) _used();
  }

  void _used() {
    _app.deps.staff!.lastUsed = DateTime.now();
    _idle?.cancel();
    _idle = Timer(LiveStaff.idleLimit, _lock);
  }

  /// Covers every staff page until the phone's own check passes
  Future<void> _lock() async {
    if (_locked || !mounted || _w == null) return;
    _locked = true;
    final nav = Navigator.of(context);
    final here = ModalRoute.of(context);
    bool? open;
    // Asked again if something else closed the lock page
    while (open == null && mounted) {
      open = await nav.push<bool>(MaterialPageRoute(builder: (_) => StaffLockScreen(phone: _app.deps.phone)));
    }
    _locked = false;
    if (!mounted) return;
    if (open == true) return _used();
    nav.popUntil((r) => r == here);
    await _signOut();
  }

  /// "Use fingerprint next time", offered once after a password sign-in. Null hides it.
  bool? _fingerprintSaved;
  bool _savingFingerprint = false;

  Future<void> _offerFingerprint() async {
    final keys = _app.deps.passkeys;
    if (keys == null || (await _app.deps.flagsStore.load())[StaffSignInScreen.passkeyFlag] == 'true') return;
    if (await keys.available() && mounted) setState(() => _fingerprintSaved = false);
  }

  Future<void> _saveFingerprint() async {
    final host = dialogHost(context);
    final failed = context.tr('Could not save the fingerprint. You can still use your password.', 'Cap jari tidak dapat disimpan. Anda masih boleh guna kata laluan.');
    setState(() => _savingFingerprint = true);
    try {
      await _app.deps.staff!.addPasskey(_app.deps.passkeys!.create);
      final flags = _app.deps.flagsStore;
      await flags.save({...await flags.load(), StaffSignInScreen.passkeyFlag: 'true'});
      if (mounted) setState(() => _fingerprintSaved = true);
    } on PasskeyCancelled {
      // The button stays for another try
    } catch (_) {
      if (host.mounted) await showProblem(host, failed);
    }
    if (mounted) setState(() => _savingFingerprint = false);
  }

  void _signedIn({bool byPassword = false}) {
    final staff = _app.deps.staff!;
    if (!staff.idle) _used();
    _fingerprintSaved = null;
    if (byPassword) _offerFingerprint();
    setState(() {
      _w = StaffWorkspace.live(staff, staff.session!);
      _loaded = false;
      _pointId = null;
      _tab = 0;
    });
    _refresh();
  }

  Future<void> _signOut() async {
    _idle?.cancel();
    await _app.deps.staff!.signOut();
    if (mounted) setState(() => _w = null);
  }

  @override
  void dispose() {
    if (_life != null) GestureBinding.instance.pointerRouter.removeGlobalRoute(_touched);
    _life?.dispose();
    _idle?.cancel();
    _live?.cancel();
    _liveWait?.cancel();
    _reloads.dispose();
    super.dispose();
  }

  /// Asks the server again. Without internet the last numbers stay, with a warning.
  Future<void> _refresh() async {
    _w?.live?.refresh();
    try {
      await _reload();
    } catch (e) {
      if (!mounted) return;
      if (_w?.live != null && e is SupabaseException && e.status == 401) return _signOut();
      setState(() => _loadFailed = true);
    }
  }

  Future<void> _reload() async {
    final w = _w;
    if (w == null) return;
    final s = w.session;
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
    if (!mounted || !identical(w, _w)) return;
    setState(() {
      _loaded = true;
      _loadFailed = false;
      _centres = centres;
      _points = points;
      _pointId = _pointId ?? (points.isEmpty ? null : points.first.id);
      _families = {for (final r in rows) if (r.evacuationPointId != null) r.evacuationPointId!: r};
      _linesByPoint = byPoint;
      _notYetIn = notYetIn;
      _items = items;
      _arrivals = arrivals;
    });
    _reloads.value++;
  }

  /// One save at a time, so quick taps are all counted
  Future<void> _line = Future.value();
  Future<void> _save(Future<void> Function() change) {
    final turn = _line.then((_) async {
      try {
        await change();
      } catch (_) {
        await _refresh(); // shows what is really saved now
        rethrow;
      }
      // Saved already, so a failed reload is not a failed save
      try {
        await _reload();
      } catch (_) {
        if (mounted) setState(() => _loadFailed = true);
      }
      unawaited(_app.reloadCentres());
    });
    _line = turn.catchError((Object _) {});
    return turn;
  }

  /// Opens a page that redraws after each reload
  Future<void> _open(Widget Function() page) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => ListenableBuilder(listenable: _reloads, builder: (_, _) => page())));

  /// Saves, reloads and shows the centre pop-up (with Undo when given). No [done] text: the screen itself shows the change.
  Future<bool> _run(Future<void> Function() change, {String? done, String? detail, Future<void> Function()? undo}) => saveAndShow(context,
      action: () => _save(change),
      done: done,
      detail: detail,
      undo: undo == null ? null : () => _save(undo));

  void _go(int tab, {_CentreFilter? filter, bool shortOnly = false}) => setState(() {
        _tab = tab;
        if (filter != null) _filter = filter;
        _shortOnly = shortOnly;
      });

  @override
  Widget build(BuildContext context) {
    final staff = _app.deps.staff;
    if (staff != null && _w == null) return StaffSignInScreen(staff: staff, onDone: _signedIn);
    return Scaffold(
      // Content scrolls behind the glass nav bar
      extendBody: true,
      appBar: AppBar(title: Text(context.tr('Relief centre admin', 'Admin pusat pemindahan')), actions: [
        if (staff != null)
          IconButton(
            key: const ValueKey('staff-sign-out'),
            tooltip: context.tr('Sign out', 'Log keluar'),
            icon: const Icon(Icons.logout),
            onPressed: _signOut,
          ),
        const SizedBox(width: 4),
      ]),
      body: SafeArea(
        top: false,
        bottom: false,
        child: LoadingFade(
          loading: !_loaded,
          child: !_loaded && _loadFailed
              ? _couldNotLoad(context)
              : !_loaded
              ? const Padding(padding: EdgeInsets.only(top: 16), child: SkeletonList(rows: 6))
              : RefreshIndicator(
                  onRefresh: _refresh,
                  // Extra room so the last card clears the add button
                  child: ListView(padding: EdgeInsets.only(bottom: 88 + MediaQuery.paddingOf(context).bottom), children: [
                    if (staff == null || _loadFailed)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(kMargin, 4, kMargin, 0),
                        child: AmberBanner(staff == null
                            ? context.tr('Practice mode. Centre changes show in the public Centres tab. Stores and stock are sample data.',
                                'Mod latihan. Perubahan pusat dipaparkan di tab Pusat awam. Stor dan stok ialah data contoh.')
                            : context.tr('Could not refresh. These numbers may be old. Pull down to try again.',
                                'Tidak dapat dikemas kini. Angka ini mungkin lama. Tarik ke bawah untuk cuba lagi.')),
                      ),
                    if (_fingerprintSaved case final saved?)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(kMargin, 12, kMargin, 0),
                        child: OutlinedButton.icon(
                          key: const ValueKey('staff-add-fingerprint'),
                          onPressed: saved || _savingFingerprint ? null : _saveFingerprint,
                          icon: Icon(saved ? Icons.check_circle : Icons.fingerprint),
                          label: Text(saved
                              ? context.tr('Fingerprint is ready', 'Cap jari sudah sedia')
                              : _savingFingerprint
                                  ? context.tr('Saving…', 'Menyimpan…')
                                  : context.tr('Use fingerprint next time', 'Guna cap jari lain kali')),
                        ),
                      ),
                    ...switch (_tab) {
                      0 => _overview(context),
                      1 => _centreList(context),
                      _ => _supplies(context),
                    },
                  ]),
                ),
          ),
        ),
        floatingActionButton: !_loaded || _tab == 0 || (_tab == 1 && !_canManage) || (_tab == 2 && _points.isEmpty)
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

  Widget _couldNotLoad(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(kMargin, 48, kMargin, 0),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(context.tr('Could not load. Check your internet.', 'Tidak dapat dimuatkan. Semak internet anda.'),
              textAlign: TextAlign.center, style: context.text.bodyLarge),
          const SizedBox(height: 16),
          FilledButton.icon(
              key: const ValueKey('staff-retry'),
              onPressed: () {
                setState(() => _loadFailed = false);
                _refresh();
              },
              icon: const Icon(Icons.refresh),
              label: Text(context.tr('Try again', 'Cuba lagi'))),
        ]),
      );

  /// Adding, deleting and capacity are for admins and coordinators
  bool get _canManage => AccessControl.can(_w!.session.account.role, Permission.managePoints);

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

    List<Widget> rows(List<LinkRow> list) => [
          for (final (i, r) in list.indexed)
            LinkRow(label: r.label, subtitle: r.subtitle, icon: r.icon, onTap: r.onTap, last: i == list.length - 1),
        ];
    // The rest of the short supplies are one tap away, so the list stays short
    const shown = 3;
    final act = [
      for (final c in full)
        LinkRow(icon: Icons.block, label: context.tr('${c.name} is full', '${c.name} penuh'),
            subtitle: context.tr('Send new families to another centre', 'Hantar keluarga baharu ke pusat lain'), onTap: () => _openCentre(c)),
      for (final c in nearlyFull)
        LinkRow(icon: Icons.warning_amber, label: context.tr('${c.name} is nearly full', '${c.name} hampir penuh'),
            subtitle: context.tr('${c.spacesLeft} places left', '${c.spacesLeft} tempat lagi'), onTap: () => _openCentre(c)),
      for (final (c, coming, late) in waiting)
        LinkRow(
            icon: Icons.how_to_reg_outlined,
            label: context.tr('Families to check in at ${c.name}', 'Keluarga untuk didaftar masuk di ${c.name}'),
            subtitle: [
              if (coming > 0) context.tr('$coming on the way', '$coming dalam perjalanan'),
              if (late > 0) context.tr('$late late, places given back', '$late lewat, tempat dilepaskan'),
            ].join(', '),
            onTap: () => _openCentre(c, arrivals: true)),
      for (final (p, l) in short.take(shown))
        LinkRow(
            icon: Icons.inventory_2_outlined,
            label: context.tr('${_supplyName(l.supply)} is short by ${_qty(l.short)} ${l.supply.unit}',
                '${_supplyName(l.supply)} kurang ${_qty(l.short)} ${l.supply.unit}'),
            subtitle: p.name,
            onTap: () {
              _pointId = p.id;
              _openSupply(l.supply);
            }),
      if (short.length > shown)
        LinkRow(
            label: context.tr('See all ${short.length} short supplies', 'Lihat semua ${short.length} bekalan yang kurang'),
            onTap: () => _go(2, shortOnly: true)),
      for (final c in noPin)
        LinkRow(icon: Icons.wrong_location_outlined, label: context.tr('Check the map pin of ${c.name}', 'Semak pin peta ${c.name}'),
            subtitle: context.tr('The public gets no route until it is checked', 'Orang awam tiada laluan sehingga disemak'), onTap: () => _openCentre(c)),
    ];
    final next = [
      for (final i in expiring)
        LinkRow(
            icon: Icons.event_busy,
            label: context.tr('${i.name} expires ${_date(i.expiryDate!)}', '${i.name} luput ${_date(i.expiryDate!)}'),
            subtitle: '${_qty(i.quantity)}, ${_pointName(i.resourcePointId)}',
            onTap: () {
              _pointId = i.resourcePointId;
              _go(2);
            }),
      for (final (c, f) in needs)
        LinkRow(
            icon: Icons.accessible,
            label: context.tr('Special needs at ${c.name}', 'Keperluan khas di ${c.name}'),
            subtitle: [
              if (f.reducedMobility > 0) context.tr('${f.reducedMobility} wheelchair', '${f.reducedMobility} kerusi roda'),
              if (f.babies > 0) context.tr('${f.babies} ${f.babies == 1 ? 'baby' : 'babies'}', '${f.babies} bayi'),
              if (f.elderly > 0) context.tr('${f.elderly} elderly', '${f.elderly} warga emas'),
            ].join(', '),
            onTap: () => _openCentre(c)),
    ];

    final stats = [
      _Stat(context.tr('Centres open', 'Pusat dibuka'), '${open.length} / ${_centres.length}',
          key: const ValueKey('stat-open'), onTap: () => _go(1, filter: _CentreFilter.open)),
      _Stat(context.tr('Centres full', 'Pusat penuh'), '${full.length}',
          key: const ValueKey('stat-full'), alert: full.isNotEmpty, onTap: () => _go(1, filter: _CentreFilter.full)),
      _Stat(context.tr('Supplies short', 'Bekalan kurang'), '${short.length}',
          key: const ValueKey('stat-short'), alert: short.isNotEmpty, onTap: () => _go(2, shortOnly: true)),
    ];
    return [
      const SizedBox(height: 16),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: kMargin),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Semantics(
            button: true,
            child: AppCard(
              key: const ValueKey('stat-people'),
              onTap: () => _open(() => _PeopleScreen(dashboard: this)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(child: Text(context.tr('People sheltered', 'Mangsa ditempatkan'), style: context.text.bodyLarge)),
                  const Chevron(),
                ]),
                _BigCount(count: people, rest: context.tr('of $places places', 'daripada $places tempat')),
                const SizedBox(height: 12),
                _Bar(value: places == 0 ? 0 : people / places, color: context.colors.primary),
              ]),
            ),
          ),
          const SizedBox(height: 8),
          // Large text gets one tile per line
          if (largeText(context))
            for (final s in stats) Padding(padding: const EdgeInsets.only(bottom: 8), child: s)
          else
            IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (final (i, s) in stats.indexed) ...[if (i > 0) const SizedBox(width: 8), Expanded(child: s)],
              ]),
            ),
        ]),
      ),
      SectionHeader(context.tr('Act now', 'Bertindak sekarang')),
      if (act.isEmpty) NoteText(context.tr('Nothing to act on.', 'Tiada tindakan diperlukan.')) else GroupCard(children: rows(act)),
      if (next.isNotEmpty) ...[SectionHeader(context.tr('Coming up', 'Akan datang')), GroupCard(children: rows(next))],
      const SizedBox(height: kGroupGap),
      GroupCard(children: [
        LinkRow(
          label: context.tr('Studies behind the supply list', 'Kajian di sebalik senarai bekalan'),
          last: true,
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SupplySourcesScreen())),
        ),
      ]),
    ];
  }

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
                ?_centreBadge(context, c),
              ]),
              const SizedBox(height: 12),
              _Fill(c),
            ]),
          ),
        ),
    ];
  }

  void _openCentre(EvacuationPoint c, {bool arrivals = false}) =>
      _open(() => _CentreScreen(id: c.id, dashboard: this, showArrivals: arrivals));

  Future<GeoPoint?> _choosePin(String name, GeoPoint start) =>
      Navigator.of(context).push(MaterialPageRoute<GeoPoint>(builder: (_) => CentrePinScreen(name: name, start: start)));

  Future<void> _addCentre() async {
    final name = TextEditingController(), cap = TextEditingController();
    String? store = _pointId;
    GeoPoint? pin;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => _Sheet(
          title: context.tr('Add relief centre', 'Tambah pusat pemindahan'),
          action: context.tr('Add centre', 'Tambah pusat'),
          ready: name.text.trim().isNotEmpty && (int.tryParse(cap.text) ?? 0) > 0 && pin != null,
          children: [
            TextField(key: const ValueKey('add-name'), controller: name, onChanged: (_) => set(() {}), inputFormatters: safeText(80), decoration: InputDecoration(labelText: context.tr('Name', 'Nama'))),
            const SizedBox(height: 12),
            TextField(
                key: const ValueKey('add-capacity'),
                controller: cap,
                onChanged: (_) => set(() {}),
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
            const SizedBox(height: 12),
            OutlinedButton.icon(
              key: const ValueKey('add-pin'),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              onPressed: () async {
                final at = await _choosePin(name.text.trim(), pin ?? _points.where((p) => p.id == store).firstOrNull?.location ?? _app.userLocation);
                if (at != null && ctx.mounted) set(() => pin = at);
              },
              icon: Icon(pin == null ? Icons.place_outlined : Icons.check),
              label: Text(pin == null
                  ? context.tr('Set on map', 'Tetapkan pada peta')
                  : switch (_app.placeNear(pin!)) {
                      final near? => context.tr('Near $near', 'Berhampiran $near'),
                      null => context.tr('Map pin set', 'Pin peta ditetapkan'),
                    }),
            ),
            const SizedBox(height: 8),
            Text(
                pin == null
                    ? context.tr('Fill in everything and set the map pin to add the centre.', 'Isi semua dan tetapkan pin peta untuk menambah pusat.')
                    : context.tr('The public is guided to this pin.', 'Orang awam dipandu ke pin ini.'),
                style: context.text.bodyMedium),
          ],
        ),
      ),
    );
    final loc = pin;
    if (ok != true || loc == null) return;
    final p = _points.where((p) => p.id == store).firstOrNull;
    final capacity = int.tryParse(cap.text) ?? 0;
    if (!mounted) return;
    String? added;
    final chooseStore = context.tr('Please choose a store first.', 'Sila pilih stor dahulu.');
    await _run(() async {
      if (p?.district != null) {
        added = (await _w!.evacuation.add(_w!.session,
                name: name.text, capacity: capacity, resourcePointId: store, location: loc, district: p!.district))
            .id;
        return;
      }
      if (_w!.live != null) throw ValidationException(chooseStore);
      // shortcut: sample centres (Johor) have no Selangor/Melaka district, so the service's district rule is skipped here; same name and capacity checks.
      final n = name.text.trim();
      if (n.isEmpty) throw ValidationException('Please type a name.');
      if (capacity <= 0) throw ValidationException('Please type how many people fit.');
      if (_centres.any((c) => c.name.toLowerCase() == n.toLowerCase())) {
        throw ConflictException('A centre with this name is already here.');
      }
      final id = 'pps-new-${DateTime.now().microsecondsSinceEpoch}';
      await _w!.centres.put(id, EvacuationPoint(id: id, name: n, location: loc, capacity: capacity, resourcePointId: store));
      added = id;
    },
        done: context.tr('Centre added: ${name.text.trim()}', 'Pusat ditambah: ${name.text.trim()}'),
        detail: context.tr('Room for $capacity people. The public can see it and get a route.',
            'Muat $capacity orang. Orang awam boleh melihatnya dan mendapat laluan.'),
        undo: () => p?.district != null ? _w!.evacuation.remove(_w!.session, added!) : _w!.centres.remove(added!));
  }

  List<Widget> _supplies(BuildContext context) {
    final here = _centres.where((c) => c.isOpen && c.resourcePointId == _pointId).fold(0, (a, c) => a + c.occupancy);
    final coming = _notYetIn[_pointId] ?? 0;
    final people = here + coming;
    final lines = _lines.where((l) => !_shortOnly || l.short > 0).toList();
    if (_points.isEmpty) return [NoteText(context.tr('No store in your area yet.', 'Belum ada stor di kawasan anda.'))];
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

  Future<void> _openSupply(ReliefSupply s) =>
      _open(() => _SupplyScreen(supply: s, dashboard: this));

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
        // Field officers may not delete stock lines, so theirs goes back to 0
        undo: () => _canManage
            ? _w!.resources.removeItem(_w!.session, added!.id)
            : _w!.resources.setQuantity(_w!.session, added!.id, 0));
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

/// Only Closed and Full get a label. Icon and word, never colour alone.
Widget? _centreBadge(BuildContext context, EvacuationPoint c) {
  if (c.isOpen && !c.isFull) return null;
  final (text, level, icon) = !c.isOpen
      ? (context.tr('Closed', 'Ditutup'), null, Icons.do_not_disturb_on)
      : (context.tr('Full', 'Penuh'), RiskLevel.danger, Icons.block);
  final s = RiskStyle.of(level);
  return TagBadge(text: text, color: s.onTint, tint: s.tint, icon: icon);
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value, {super.key, required this.onTap, this.alert = false});
  final String label;
  final String value;
  final VoidCallback onTap;
  final bool alert;

  @override
  Widget build(BuildContext context) {
    final color = alert ? RiskStyle.of(RiskLevel.danger).onTint : null;
    return Semantics(
      button: true,
      label: '$label: $value',
      excludeSemantics: true,
      child: AppCard(
        padding: const EdgeInsets.all(12),
        onTap: onTap,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(value, style: context.text.headlineSmall!.copyWith(color: color, fontFeatures: AppText.tabular)),
          Text(label, style: context.text.bodyMedium),
        ]),
      ),
    );
  }
}

/// The main number of a page, with the total in smaller text
class _BigCount extends StatelessWidget {
  const _BigCount({required this.count, required this.rest});
  final int count;
  final String rest;

  @override
  Widget build(BuildContext context) => Text.rich(
        TextSpan(text: '$count ', style: context.text.headlineLarge!.copyWith(fontSize: 40, height: 1.15, fontFeatures: AppText.tabular), children: [
          TextSpan(text: rest, style: context.text.titleLarge!.copyWith(color: context.colors.textMuted, fontWeight: FontWeight.w500)),
        ]),
      );
}

/// Progress bar, always next to the same numbers in words
class _Bar extends StatelessWidget {
  const _Bar({required this.value, required this.color});
  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(value: value.clamp(0, 1), minHeight: 8, color: color, backgroundColor: context.colors.divider),
        ),
      );
}

class _Fill extends StatelessWidget {
  const _Fill(this.c, {this.words = true});

  /// False where a large number already says how full it is
  final bool words;
  final EvacuationPoint c;

  @override
  Widget build(BuildContext context) {
    final here = (c.occupancy / c.capacity).clamp(0.0, 1.0), f = (c.taken / c.capacity).clamp(0.0, 1.0);
    final color = f >= 1 ? RiskStyle.of(RiskLevel.danger).color : (f >= 0.9 ? RiskStyle.of(RiskLevel.warning).color : context.colors.primary);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (words)
        Text(context.tr('${c.taken} of ${c.capacity} places taken', '${c.taken} daripada ${c.capacity} tempat diisi'),
          style: context.text.bodyLarge!.copyWith(fontFeatures: AppText.tabular)),
      if (c.expected > 0)
        Text(
            words
                ? context.tr('${c.occupancy} checked in, ${c.expected} on the way', '${c.occupancy} didaftar masuk, ${c.expected} dalam perjalanan')
                : context.tr('${c.expected} more on the way', '${c.expected} lagi dalam perjalanan'),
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
    final s = RiskStyle.of(RiskLevel.danger);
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
            if (l.short > 0) StatusPill(text: context.tr('Short', 'Kurang'), color: s.onTint, tint: s.tint, icon: s.icon, fontSize: 13),
            const SizedBox(width: 4),
            const Chevron(),
          ]),
        ),
      ),
    );
  }
}

class _Sheet extends StatelessWidget {
  const _Sheet({required this.title, required this.action, required this.children, this.ready = true});

  /// False keeps the button off until everything is filled in
  final bool ready;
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
            FilledButton(key: const ValueKey('sheet-action'), onPressed: ready ? () => Navigator.pop(context, true) : null, child: Text(action)),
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

Future<double?> _askNumber(BuildContext context, String title, {String? initial, bool whole = false}) async {
  final t = TextEditingController(text: initial);
  final hint = context.tr('Type a number, like 12.', 'Taip nombor, contoh 12.');
  // Save stays off until the box holds a real number, and the box says why
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, redraw) {
        final good = double.tryParse(t.text.trim()) != null;
        return PopupFrame(
          title: title,
          body: TextField(
            controller: t,
            autofocus: true,
            inputFormatters: whole ? [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(5)] : amountText,
            keyboardType: TextInputType.numberWithOptions(decimal: !whole),
            onChanged: (_) => redraw(() {}),
            decoration: InputDecoration(errorText: good || t.text.isEmpty ? null : hint),
          ),
          primary: PopupAction(context.tr('Save', 'Simpan'), good ? () => Navigator.pop(ctx, true) : null),
          secondary: PopupAction(context.tr('Cancel', 'Batal'), () => Navigator.pop(ctx, false)),
        );
      },
    ),
  );
  return ok == true ? double.tryParse(t.text.trim()) : null;
}

/// One line per fact, and only the facts that are not zero
Widget _familyFacts(BuildContext context, Iterable<HeadcountRow> rows) {
  int sum(int Function(HeadcountRow) f) => rows.fold(0, (a, r) => a + f(r));
  final facts = [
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
      if (n > 0) (label, n),
  ];
  if (facts.isEmpty) return Text(context.tr('None yet', 'Belum ada'), style: context.text.bodyLarge);
  return Column(children: [
    for (final (label, n) in facts)
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Expanded(child: Text(label, style: context.text.bodyLarge)),
          const SizedBox(width: 16),
          Text('$n', style: context.text.bodyLarge!.copyWith(fontWeight: FontWeight.w600, fontFeatures: AppText.tabular)),
        ]),
      ),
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
      SectionHeader(context.tr('Registered families', 'Keluarga berdaftar')),
      GroupCard(children: [
        Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: _familyFacts(context, d._families.values)),
      ]),
      SectionHeader(context.tr('Open centres, most people first', 'Pusat dibuka, paling ramai dahulu')),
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
    final people = context.tr('${e.total} ${e.total == 1 ? 'person' : 'people'}', '${e.total} orang');
    final hours = (e.submittedAt.add(holdPlacesFor).difference(now).inMinutes / 60).ceil();
    final checkedIn = e.status == HeadcountStatus.arrived;
    final status = checkedIn
        ? context.tr('Checked in, ${e.arrivedPeople} here', 'Didaftar masuk, ${e.arrivedPeople} di sini')
        : e.isLapsed(now)
            ? context.tr('$people, late, places given back', '$people, lewat, tempat dilepaskan')
            : context.tr('$people, places held $hours more ${hours == 1 ? 'hour' : 'hours'}', '$people, tempat ditahan $hours jam lagi');
    return Container(
      key: ValueKey('arrival-${e.id}'),
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: context.colors.divider))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(name, style: context.text.titleMedium),
        Text(status, style: context.text.bodyMedium!.copyWith(fontFeatures: AppText.tabular)),
        const SizedBox(height: 8),
        Row(children: [
          if (!checkedIn) ...[
            Expanded(
              child: OutlinedButton(
                key: ValueKey('arrival-in-${e.id}'),
                onPressed: () => _family(e, () => w.headcount.confirmArrived(w.session, e.id),
                    context.tr('$name checked in: ${e.total} people', '$name didaftar masuk: ${e.total} orang')),
                child: Text(context.tr('Check in', 'Daftar masuk')),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextButton(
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
              child: OutlinedButton(
                key: ValueKey('arrival-out-${e.id}'),
                onPressed: () => _family(e, () => w.headcount.confirmLeft(w.session, e.id),
                    context.tr('$name checked out', '$name didaftar keluar')),
                child: Text(context.tr('All left', 'Semua keluar')),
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
      ]),
    );
  }

  bool _canSetPin(EvacuationPoint c) => d._canManage && !c.fromFile;

  Future<void> _setPin(EvacuationPoint c) async {
    final at = await d._choosePin(c.name, c.location);
    if (at == null || !mounted) return;
    await _change(() => w.evacuation.setLocation(w.session, c.id, at),
        done: context.tr('Map pin saved.', 'Pin peta disimpan.'),
        detail: context.tr('The public can now get a route to ${c.name}.', 'Orang awam kini boleh mendapat laluan ke ${c.name}.'),
        undo: () => w.evacuation.setLocation(w.session, c.id, c.location, checked: c.locationChecked));
  }

  Future<void> _editCapacity(EvacuationPoint c) async {
    final n = await _askNumber(context, context.tr('How many people fit here?', 'Berapa orang muat di sini?'),
        initial: '${c.capacity}', whole: true);
    if (n == null || n == c.capacity || !mounted) return;
    await _change(() => w.evacuation.setCapacity(w.session, c.id, n.round()),
        done: context.tr('Capacity saved. Room for ${n.round()} people.', 'Kapasiti disimpan. Muat ${n.round()} orang.'),
        undo: () => w.evacuation.setCapacity(w.session, c.id, c.capacity, estimated: c.capacityEstimated));
  }

  Future<void> _change(Future<void> Function() f, {String? done, String? detail, Future<void> Function()? undo}) async {
    await d._run(f, done: done, detail: detail, undo: undo);
    if (mounted) setState(() => _options = null);
  }

  Future<void> _setOpen(EvacuationPoint c, bool open) async {
    if (!open &&
        c.occupancy > 0 &&
        !await askFirst(
            context,
            context.tr('Close ${c.name}?', 'Tutup ${c.name}?'),
            context.tr('${c.occupancy} people are still recorded here. The public will see it as not open; set the count to 0 when everyone has gone home.',
                '${c.occupancy} orang masih direkodkan di sini. Orang awam akan melihatnya sebagai belum dibuka; tetapkan bilangan kepada 0 apabila semua sudah pulang.'),
            context.tr('Close centre', 'Tutup pusat'))) {
      return;
    }
    if (!mounted) return;
    await _change(() => w.evacuation.setOpen(w.session, c.id, open),
        done: open ? context.tr('${c.name} is open now.', '${c.name} dibuka sekarang.') : context.tr('${c.name} is closed now.', '${c.name} ditutup sekarang.'),
        undo: () => w.evacuation.setOpen(w.session, c.id, !open));
  }

  /// Nothing is sent until the user taps OK, so no extra question is needed
  Future<void> _delete(EvacuationPoint c) async {
    final nav = Navigator.of(context);
    final sent = await holdAndShow(context,
        done: context.tr('${c.name} will be deleted.', '${c.name} akan dipadam.'),
        detail: context.tr('Only for a centre added by mistake. A centre with people recorded cannot be deleted. Tap Undo to keep it.',
            'Hanya untuk pusat yang ditambah secara tersilap. Pusat yang masih ada orang tidak boleh dipadam. Ketik Batal semula untuk menyimpannya.'),
        send: () async {
          await d._save(() => w.evacuation.remove(w.session, c.id));
        });
    if (sent && nav.mounted) nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = d._centres.where((x) => x.id == widget.id).firstOrNull;
    if (c == null) {
      return SubPage(title: context.tr('Relief centre', 'Pusat pemindahan'), children: [
        NoteText(context.tr('This centre is no longer on the list.', 'Pusat ini tiada lagi dalam senarai.')),
      ]);
    }
    final fam = d._families[c.id];
    final arrivals = d._arrivals[c.id] ?? const <HeadcountEntry>[];
    Widget detail(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: context.text.bodyLarge!.copyWith(color: context.colors.textMuted)),
            const SizedBox(width: 16),
            Expanded(child: Text(value, textAlign: TextAlign.end, style: context.text.bodyLarge)),
          ]),
        );
    return SubPage(
      title: c.name,
      actions: [
        if (d._canManage) PopupMenuButton<void>(
          key: const ValueKey('centre-menu'),
          tooltip: context.tr('More actions', 'Tindakan lain'),
          itemBuilder: (_) => [
            PopupMenuItem(
              key: const ValueKey('centre-delete'),
              onTap: () => _delete(c),
              child: Text(context.tr('Delete centre', 'Padam pusat'), style: const TextStyle(color: AppColors.sos)),
            ),
          ],
        ),
      ],
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 0),
          child: AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Text(context.tr('People here now', 'Orang di sini sekarang'), style: context.text.bodyLarge)),
                ?_centreBadge(context, c),
              ]),
              _BigCount(count: c.occupancy, rest: context.tr('of ${c.capacity} places', 'daripada ${c.capacity} tempat')),
              const SizedBox(height: 12),
              _Fill(c, words: false),
              const SizedBox(height: 16),
              Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    key: const ValueKey('count-left'),
                    onPressed: c.occupancy == 0 ? null : () => _change(() => w.evacuation.changeOccupancy(w.session, c.id, -1)),
                    icon: const Icon(Icons.remove),
                    label: Text(context.tr('Left', 'Keluar')),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: FilledButton.icon(
                    key: const ValueKey('count-arrived'),
                    onPressed: c.occupancy >= c.capacity || !c.isOpen
                        ? null
                        : () => _change(() => w.evacuation.changeOccupancy(w.session, c.id, 1)),
                    icon: const Icon(Icons.add),
                    label: Text(context.tr('Arrived', 'Tiba')),
                  ),
                ),
              ]),
              const SizedBox(height: 4),
              TextButton(
                key: const ValueKey('count-exact'),
                onPressed: () async {
                  final n = await _askNumber(context, context.tr('People here now', 'Orang di sini sekarang'), initial: '${c.occupancy}', whole: true);
                  if (n != null && context.mounted) {
                    final before = c.occupancy;
                    await _change(() => w.evacuation.setOccupancy(w.session, c.id, n.round()),
                        done: context.tr('Count saved. ${n.round()} people here now.', 'Bilangan disimpan. ${n.round()} orang di sini sekarang.'),
                        // Takes back only this change, not people counted since
                        undo: () => w.evacuation.changeOccupancy(w.session, c.id, before - n.round()));
                  }
                },
                child: Text(context.tr('Type the exact number', 'Taip bilangan tepat')),
              ),
              if (d._canManage)
                TextButton.icon(
                  key: const ValueKey('capacity-edit'),
                  onPressed: () => _editCapacity(c),
                  icon: const Icon(Icons.edit_outlined, size: 20),
                  label: Text(context.tr('Edit capacity', 'Ubah kapasiti')),
                ),
            ]),
          ),
        ),
        if (!c.locationChecked && _canSetPin(c))
          Padding(
            padding: const EdgeInsets.fromLTRB(kMargin, kGap, kMargin, 0),
            child: AppCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(context.tr('Map pin not set', 'Pin peta belum ditetapkan'), style: context.text.titleMedium),
                const SizedBox(height: 4),
                Text(context.tr('The public gets no route here until you set it.', 'Orang awam tiada laluan ke sini sehingga anda menetapkannya.'),
                    style: context.text.bodyLarge),
                const SizedBox(height: 12),
                FilledButton.icon(
                  key: const ValueKey('pin-set'),
                  onPressed: () => _setPin(c),
                  icon: const Icon(Icons.place_outlined),
                  label: Text(context.tr('Set map pin', 'Tetapkan pin peta')),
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
        if (fam != null) ...[
          SectionHeader(context.tr('What these families need', 'Keperluan keluarga ini')),
          GroupCard(children: [Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: _familyFacts(context, [fam]))]),
        ],
        const SizedBox(height: kGroupGap),
        GroupCard(children: [
          DecoratedBox(
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: context.colors.divider))),
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(context.tr('Open to evacuees', 'Dibuka kepada mangsa'), style: context.text.bodyLarge),
              subtitle: Text(
                  c.isOpen
                      ? context.tr('The public sees it as a place to go', 'Orang awam melihatnya sebagai tempat dituju')
                      : context.tr('The public sees it as not open', 'Orang awam melihatnya sebagai belum dibuka'),
                  style: context.text.bodyMedium),
              value: c.isOpen,
              onChanged: (open) => _setOpen(c, open),
            ),
          ),
          _OpenRow(
            key: const ValueKey('send-family'),
            label: context.tr('Send a family to another centre', 'Hantar keluarga ke pusat lain'),
            children: [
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
                    final list = (await d._app.evacuation.nearest(c.location, space: _familySize, limit: 4)).where((n) => n.point.id != c.id).take(3).toList();
                    if (mounted) setState(() => _options = list);
                  } catch (_) {
                    if (context.mounted) await showProblem(context, fail);
                  }
                },
                child: Text(context.tr('Find centres with space', 'Cari pusat yang ada ruang')),
              ),
              if (_options != null && _options!.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                      context.tr('No open centre has space for $_familySize people. Ask the district to open another centre.',
                          'Tiada pusat dibuka yang ada ruang untuk $_familySize orang. Minta daerah membuka pusat lain.'),
                      style: context.text.bodyLarge),
                ),
              for (final n in _options ?? const <NearbyEvacuation>[])
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(n.point.name, style: context.text.titleMedium),
                    Text(
                        context.tr('${n.distanceKm.toStringAsFixed(1)} km away, room for ${n.point.spacesLeft} people',
                            '${n.distanceKm.toStringAsFixed(1)} km, muat ${n.point.spacesLeft} orang lagi'),
                        style: context.text.bodyMedium!.copyWith(fontFeatures: AppText.tabular)),
                  ]),
                ),
            ],
          ),
          _OpenRow(
            label: context.tr('Centre details', 'Butiran pusat'),
            last: true,
            children: [
              detail(context.tr('Store', 'Stor'), d._pointName(c.resourcePointId)),
              if (c.district != null) detail(context.tr('District', 'Daerah'), c.district!),
              detail(
                  context.tr('Map pin', 'Pin peta'),
                  c.locationChecked
                      ? context.tr('Checked, the public gets a route', 'Disemak, orang awam mendapat laluan')
                      : context.tr('Not checked, the public gets no route', 'Belum disemak, orang awam tiada laluan')),
              if (c.locationChecked && _canSetPin(c))
                TextButton.icon(
                  key: const ValueKey('pin-move'),
                  onPressed: () => _setPin(c),
                  icon: const Icon(Icons.place_outlined, size: 20),
                  label: Text(context.tr('Move map pin', 'Alih pin peta')),
                ),
            ],
          ),
        ]),
      ],
    );
  }
}

/// A whole row that opens its details in place, never on top of the page
class _OpenRow extends StatelessWidget {
  const _OpenRow({super.key, required this.label, required this.children, this.last = false});
  final String label;
  final List<Widget> children;
  final bool last;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: context.colors.divider))),
        child: ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 16),
          shape: const Border(),
          collapsedShape: const Border(),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          title: Text(label, style: context.text.bodyLarge),
          children: children,
        ),
      );
}

class _SupplyScreen extends StatefulWidget {
  const _SupplyScreen({required this.supply, required this.dashboard});
  final ReliefSupply supply;
  final _StaffDashboardState dashboard;

  @override
  State<_SupplyScreen> createState() => _SupplyScreenState();
}

enum _StockAction { received, givenOut, move }

class _SupplyScreenState extends State<_SupplyScreen> {
  _StaffDashboardState get d => widget.dashboard;
  StaffWorkspace get w => d._w!;

  /// Only one stock line is open for typing at a time
  String? _open;
  _StockAction _action = _StockAction.received;
  String? _to;
  final _amountField = TextEditingController(text: '0');

  @override
  void dispose() {
    _amountField.dispose();
    super.dispose();
  }

  Future<void> _save(InventoryItem i, double n, ResourcePoint? to) async {
    final name = i.name, q = _amount(context, widget.supply, n);
    InventoryItem? landed;
    final (change, done, undo) = switch (_action) {
      _StockAction.received => (
          () => w.resources.changeQuantity(w.session, i.id, n),
          context.tr('Added $q of $name.', 'Ditambah $q $name.'),
          () => w.resources.changeQuantity(w.session, i.id, -n),
        ),
      _StockAction.givenOut => (
          () => w.resources.changeQuantity(w.session, i.id, -n),
          context.tr('Gave out $q of $name.', 'Diagihkan $q $name.'),
          () => w.resources.changeQuantity(w.session, i.id, n),
        ),
      _StockAction.move => (
          () async => landed = await w.resources.transfer(w.session, i.id, to!.id, n),
          context.tr('Moved $q to ${to!.name}.', 'Dipindah $q ke ${to.name}.'),
          () => w.resources.transfer(w.session, landed!.id, i.resourcePointId, n),
        ),
    };
    final ok = await d._run(() async => change(), done: done, undo: () async => undo());
    if (mounted) {
      setState(() {
        if (ok) _amountField.text = '0';
      });
    }
  }

  Widget _stockRow(BuildContext context, InventoryItem i, List<ResourcePoint> others) {
    final s = widget.supply;
    final open = _open == i.id;
    final n = double.tryParse(_amountField.text.trim()) ?? 0;
    final to = others.where((p) => p.id == _to).firstOrNull ?? others.firstOrNull;
    final amount = '${_qty(n)} ${s.unit}';
    final date = i.expiryDate == null ? '' : _StaffDashboardState._date(i.expiryDate!);
    return Container(
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: context.colors.divider))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Semantics(
          button: true,
          expanded: open,
          child: InkWell(
            key: ValueKey('stock-${i.id}'),
            onTap: () => setState(() {
              _open = open ? null : i.id;
              _action = _StockAction.received;
              _amountField.text = '0';
            }),
            child: Container(
              constraints: const BoxConstraints(minHeight: 64),
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(i.name, style: context.text.titleMedium),
                    Text(
                        '${_amount(context, s, i.quantity)}${date.isEmpty ? '' : context.tr(', expires $date', ', luput $date')}',
                        style: context.text.bodyMedium!.copyWith(fontFeatures: AppText.tabular)),
                  ]),
                ),
                const SizedBox(width: 8),
                Icon(open ? Icons.expand_less : Icons.expand_more, color: AppColors.chevron, size: 28),
              ]),
            ),
          ),
        ),
        if (open) ...[
          PillSegments<_StockAction>(
            values: [_StockAction.received, _StockAction.givenOut, if (others.isNotEmpty) _StockAction.move],
            selected: _action,
            semanticsLabel: context.tr('What happened to the stock', 'Apa yang berlaku pada stok'),
            label: (a) => switch (a) {
              _StockAction.received => context.tr('Received', 'Diterima'),
              _StockAction.givenOut => context.tr('Given out', 'Diagihkan'),
              _StockAction.move => context.tr('Move', 'Pindah'),
            },
            onChanged: (a) => setState(() => _action = a),
          ),
          if (_action == _StockAction.move) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: to?.id,
              isExpanded: true,
              decoration: InputDecoration(labelText: context.tr('Move to', 'Pindah ke')),
              items: [for (final p in others) DropdownMenuItem(value: p.id, child: Text(p.name))],
              onChanged: (v) => setState(() => _to = v),
            ),
          ],
          const SizedBox(height: 12),
          CardLabel(context.tr('Amount in ${s.unit}', 'Jumlah dalam ${s.unit}')),
          const SizedBox(height: 4),
          _HoldStepper(controller: _amountField, onChanged: () => setState(() {})),
          const SizedBox(height: 12),
          FilledButton(
            key: const ValueKey('stock-save'),
            onPressed: n <= 0 ? null : () => _save(i, n, to),
            child: Text(switch (_action) {
              _StockAction.received => context.tr('Add $amount', 'Tambah $amount'),
              _StockAction.givenOut => context.tr('Give out $amount', 'Agihkan $amount'),
              _StockAction.move => context.tr('Move $amount', 'Pindah $amount'),
            }),
          ),
          const SizedBox(height: 16),
        ],
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.supply;
    final line = d._lines.where((l) => l.supply.id == s.id).firstOrNull;
    final stock = d._items.where((i) => i.supplyId == s.id && i.resourcePointId == d._pointId).toList();
    final others = d._points.where((p) => p.id != d._pointId).toList();
    final have = line?.inStock ?? 0, need = line?.needed, short = line?.short ?? 0;
    String amount(double q) => _amount(context, s, q);
    final danger = RiskStyle.of(RiskLevel.danger);
    return SubPage(
      title: d._supplyName(s),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 0),
          child: AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(
                  need == null
                      ? context.tr('${amount(have)} in stock', '${amount(have)} dalam stok')
                      : short > 0
                          ? context.tr('Short by ${_qty(short)} ${s.unit}', 'Kurang ${_qty(short)} ${s.unit}')
                          : context.tr('Enough for ${d._days} ${d._days == 1 ? 'day' : 'days'}', 'Cukup untuk ${d._days} hari'),
                  style: context.text.headlineSmall!.copyWith(color: short > 0 ? danger.onTint : null, fontFeatures: AppText.tabular)),
              if (need != null) ...[
                const SizedBox(height: 12),
                _Bar(value: need == 0 ? 1 : have / need, color: short > 0 ? danger.color : context.colors.primary),
                const SizedBox(height: 12),
                Text(
                  context.tr('You have ${amount(have)} and need ${amount(need)} for ${d._days} ${d._days == 1 ? 'day' : 'days'}.',
                      'Anda ada ${amount(have)} dan perlu ${amount(need)} untuk ${d._days} hari.'),
                  key: const ValueKey('supply-have-need'),
                  style: context.text.bodyLarge,
                ),
              ],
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
            ]),
          ),
        ),
        if (s.note != null) Padding(padding: const EdgeInsets.fromLTRB(kMargin, kGap, kMargin, 0), child: AmberBanner(s.note!)),
        SectionHeader(context.tr('Stock at ${d._pointName(d._pointId)}', 'Stok di ${d._pointName(d._pointId)}')),
        GroupCard(children: [
          for (final i in stock) _stockRow(context, i, others),
          LinkRow(
            key: const ValueKey('supply-add-stock'),
            icon: Icons.add,
            label: context.tr('Add stock', 'Tambah stok'),
            last: true,
            onTap: () async {
              await d._addStock(s);
              if (mounted) setState(() {});
            },
          ),
        ]),
        if (s.why.isNotEmpty) ...[
          const SizedBox(height: kGroupGap),
          GroupCard(children: [
            _OpenRow(
              label: context.tr('Why it is on the list', 'Sebab ia dalam senarai'),
              last: true,
              children: [
                for (final k in s.why)
                  if (ReliefSupplies.source(k) case final e?)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text('${e.finding}\n${e.cite.split('.').first}. DOI ${e.doi}', style: context.text.bodyMedium),
                    ),
              ],
            ),
          ]),
        ],
      ],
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
