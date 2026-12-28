import 'dart:math';

import '../errors.dart';
import '../models/evacuation_point.dart';
import '../models/headcount.dart';
import '../models/resources.dart';
import '../models/staff.dart';
import '../services/evacuation_service.dart';
import '../services/headcount_service.dart';
import '../services/resource_service.dart';
import '../services/settings_service.dart';
import '../services/staff_account_service.dart';
import '../services/staff_login.dart';
import '../util/geo.dart';
import 'live_centres.dart';
import 'supabase_api.dart';
import 'table.dart';

/// A Supabase table for staff. Only changed columns are saved, and only if nobody else changed them first.
class LiveTable<T> implements Table<T> {
  LiveTable(this.api, this.name,
      {required this.columns, required this.read, this.write, this.key = 'id', this.query = const {}});
  final SupabaseApi api;
  final String name;
  final String columns;
  final String key;
  final Map<String, String> query;

  /// Null leaves a broken row out
  final T? Function(Map<String, dynamic> row) read;

  /// Null makes the table read-only
  final Map<String, Object?> Function(T value)? write;

  Map<String, T>? _rows;

  int _age = 0;

  /// The next read asks the server again
  void clear() {
    _rows = null;
    _age++;
  }

  Future<Map<String, T>> _load() async {
    final known = _rows;
    if (known != null) return known;
    final age = _age;
    final rows = <String, T>{};
    for (final r in await api.select(name, {'select': columns, ...query}, asUser: true)) {
      if (read(r) case final v?) rows['${r[key]}'] = v;
    }
    // Cleared while loading, so these rows may already be old
    if (age == _age) _rows = rows;
    return rows;
  }

  @override
  Future<List<T>> all() async => (await _load()).values.toList();

  @override
  Future<T?> byId(String id) async => (await _load())[id];

  @override
  Future<void> put(String id, T value) async {
    final toRow = write ?? (throw UnsupportedError('$name is read-only'));
    final before = (await _load())[id];
    final row = toRow(value);
    final List<Map<String, dynamic>> saved;
    if (before == null) {
      saved = await api.write('POST', name, query: {'select': columns}, row: {key: id, ...row});
    } else {
      final old = toRow(before);
      final changed = {for (final e in row.entries) if (e.value != old[e.key]) e.key: e.value};
      if (changed.isEmpty) return;
      saved = await api.write('PATCH', name, row: changed, query: {
        'select': columns,
        key: 'eq.$id',
        for (final c in changed.keys) c: old[c] == null ? 'is.null' : 'eq.${old[c]}',
      });
    }
    final kept = _firstOrConflict(saved);
    if (read(kept) case final v?) _rows?[id] = v;
  }

  @override
  Future<void> remove(String id) async {
    _firstOrConflict(await api.write('DELETE', name, query: {'select': columns, key: 'eq.$id'}));
    _rows?.remove(id);
  }

  Map<String, dynamic> _firstOrConflict(List<Map<String, dynamic>> rows) {
    if (rows.isNotEmpty) return rows.first;
    clear();
    throw ConflictException('Someone else changed this just now. Check it and try again.');
  }
}

/// Real staff sign-in and saving. The session is only in memory, so closing the app signs staff out.
class LiveStaff {
  LiveStaff(SupabaseConfig config, HttpSend send) {
    _auth = SupabaseAuth(config: config, send: send, store: InMemorySettingsStore(), anonymous: false);
    final api = SupabaseApi(config: config, send: send, auth: _auth);
    centres = LiveTable(api, 'evacuation_points', columns: '*', read: LiveCentreTable.centreFromRow, write: _centreRow);
    points = LiveTable(api, 'resource_points', columns: 'id,name,lat,lon,district', read: _point);
    items = LiveTable(api, 'inventory_items',
        columns: 'id,resource_point_id,name,quantity,catalogue_unit_id,expiry_date,supply_kind', read: _item, write: _itemRow);
    families = LiveTable(api, 'headcounts',
        key: 'household_id',
        columns: 'household_id,evacuation_point_id,total,babies,children,adults,elderly,reduced_mobility,needs,'
            'pad_users,status,arrived_people,family_group_id,updated_at,expires_at',
        query: {'status': 'neq.left'},
        read: _family);
    evacuation = EvacuationService(points: centres, newId: newUuid);
    resources = _LiveResources(api, points: points, items: items, evacuationPoints: centres);
    headcount = _LiveHeadcounts(api, entries: families, evacuationPoints: centres, changed: refresh);
    _accounts = StaffAccountService(
        accounts: LiveTable(api, 'staff_profiles',
            columns: 'id,full_name,username,role,assigned_district,assigned_resource_point_id,active', read: _account),
        resourcePoints: points);
    _login = StaffLoginService(signIn: supabaseStaffSignIn(_auth), accounts: _accounts);
  }

  late final SupabaseAuth _auth;
  late final StaffAccountService _accounts;
  late final StaffLoginService _login;
  late final LiveTable<EvacuationPoint> centres;
  late final LiveTable<ResourcePoint> points;
  late final LiveTable<InventoryItem> items;
  late final LiveTable<HeadcountEntry> families;
  late final EvacuationService evacuation;
  late final ResourceService resources;
  late final HeadcountService headcount;

  /// Null until someone signs in
  StaffSession? session;

  /// The staff pages ask for the fingerprint again after this long without a touch
  static const idleLimit = Duration(minutes: 15);
  DateTime lastUsed = DateTime.now();
  bool get idle => DateTime.now().difference(lastUsed) >= idleLimit;

  Future<StaffSession> signIn(String username, String password) => _start(() => _login.login(username, password));

  Future<StaffSession> signInWithPasskey(PasskeyPrompt ask) =>
      _start(() async => _accounts.sessionFor(await _auth.signInWithPasskey(ask)));

  Future<void> addPasskey(PasskeyPrompt ask) => _auth.addPasskey(ask, name: session!.account.username);

  Future<StaffSession> _start(Future<StaffSession> Function() login) async {
    await signOut();
    try {
      session = await login();
      lastUsed = DateTime.now();
      return session!;
    } catch (_) {
      await signOut();
      rethrow;
    }
  }

  Future<void> signOut() async {
    session = null;
    refresh();
    await _auth.forget();
  }

  /// The next read of every table asks the server again
  void refresh() {
    for (final t in [centres, points, items, families]) {
      t.clear();
    }
  }

  static Map<String, Object?> _centreRow(EvacuationPoint c) => {
        'name': c.name,
        'lat': c.location.lat,
        'lon': c.location.lon,
        'capacity': c.capacity,
        'occupancy': c.occupancy,
        'is_open': c.isOpen,
        'resource_point_id': c.resourcePointId,
        'district': c.district,
        'location_checked': c.locationChecked,
        'capacity_estimated': c.capacityEstimated,
      };

  static ResourcePoint _point(Map<String, dynamic> r) => ResourcePoint(
      id: '${r['id']}', name: '${r['name']}', district: r['district'] as String?,
      location: GeoPoint((r['lat'] as num).toDouble(), (r['lon'] as num).toDouble()));

  static InventoryItem _item(Map<String, dynamic> r) => InventoryItem(
      id: '${r['id']}', resourcePointId: '${r['resource_point_id']}', name: '${r['name']}',
      quantity: (r['quantity'] as num).toDouble(), catalogueUnitId: r['catalogue_unit_id'] as String?,
      expiryDate: DateTime.tryParse('${r['expiry_date']}'), supplyId: r['supply_kind'] as String?);

  static Map<String, Object?> _itemRow(InventoryItem i) => {
        'resource_point_id': i.resourcePointId,
        'name': i.name,
        'quantity': i.quantity,
        'catalogue_unit_id': i.catalogueUnitId,
        'expiry_date': i.expiryDate?.toIso8601String().substring(0, 10),
        'supply_kind': i.supplyId,
      };

  static HeadcountEntry? _family(Map<String, dynamic> r) {
    int n(String k) => (r[k] as num?)?.toInt() ?? 0;
    final status = HeadcountStatus.fromCode(r['status']);
    final expires = DateTime.parse('${r['expires_at']}').toLocal();
    if (status == HeadcountStatus.arrived && !expires.isAfter(DateTime.now())) return null;
    final grown = n('adults') + n('elderly');
    return HeadcountEntry(
        id: '${r['household_id']}', householdId: '${r['household_id']}', evacuationPointId: r['evacuation_point_id'] as String?,
        total: n('total'), babies: n('babies'), elderly: n('elderly'), reducedMobility: n('reduced_mobility'),
        // The server decides when the hold ends, so the start is counted back from there
        submittedAt: status == HeadcountStatus.onTheWay
            ? expires.subtract(holdPlacesFor)
            : DateTime.parse('${r['updated_at']}').toLocal(),
        // Same rule as shelter_supply_demand: half when nobody said how many
        padUsers: grown + n('babies') + n('children') == 0
            ? (n('total') / 2).ceil()
            : r['family_group_id'] != null
                ? (grown / 2).ceil()
                : n('pad_users'),
        paracetamol: (r['needs'] as List?)?.contains('paracetamol') ?? false,
        status: status, arrivedPeople: n('arrived_people'));
  }

  static StaffAccount? _account(Map<String, dynamic> r) {
    final role = switch (r['role']) {
      'super_admin' => StaffRole.superAdmin,
      'coordinator' => StaffRole.coordinator,
      'field_officer' => StaffRole.fieldOfficer,
      _ => null,
    };
    return role == null
        ? null
        : StaffAccount(
            id: '${r['id']}', fullName: '${r['full_name']}', username: '${r['username']}', role: role,
            assignedDistrict: r['assigned_district'] as String?,
            assignedResourcePointId: r['assigned_resource_point_id'] as String?, active: r['active'] == true);
  }
}

/// Random version 4 UUID, the id type the database uses
String newUuid() {
  final r = Random.secure();
  final b = [for (var i = 0; i < 16; i++) r.nextInt(256)];
  b[6] = b[6] & 0x0f | 0x40;
  b[8] = b[8] & 0x3f | 0x80;
  final h = [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join();
  return [h.substring(0, 8), h.substring(8, 12), h.substring(12, 16), h.substring(16, 20), h.substring(20)].join('-');
}

/// Moving stock is one step in the database, so it cannot stop halfway
class _LiveResources extends ResourceService {
  _LiveResources(this.api, {required super.points, required LiveTable<InventoryItem> items, required super.evacuationPoints})
      : _live = items,
        super(items: items, catalogue: MemoryTable<CatalogueUnit>(), newId: newUuid);
  final SupabaseApi api;
  final LiveTable<InventoryItem> _live;

  @override
  Future<InventoryItem> transfer(StaffSession? session, String itemId, String toPointId, double quantity) async {
    try {
      final id = await api.rpc('transfer_stock', {'p_item': itemId, 'p_to': toPointId, 'p_quantity': quantity});
      _live.clear();
      return await _live.byId('$id') ?? (throw NotFoundException('stock item', '$id'));
    } finally {
      _live.clear();
    }
  }
}

/// Check-in and check-out change the family and the centre count together in the database
class _LiveHeadcounts extends HeadcountService {
  _LiveHeadcounts(this.api, {required super.entries, required super.evacuationPoints, required this.changed})
      : super(newId: newUuid);
  final SupabaseApi api;
  final void Function() changed;

  @override
  Future<HeadcountEntry> confirmArrived(StaffSession? session, String entryId, {int? people}) =>
      _confirm(entryId, HeadcountStatus.arrived, people);

  @override
  Future<HeadcountEntry> confirmLeft(StaffSession? session, String entryId, {int? people}) =>
      _confirm(entryId, HeadcountStatus.left, people);

  Future<HeadcountEntry> _confirm(String id, HeadcountStatus status, int? people) async {
    final before = await entries.byId(id) ?? (throw NotFoundException('headcount', id));
    final j = await _call('confirm_headcount', id, status, people) as Map<String, dynamic>;
    return before.copyWith(
        status: HeadcountStatus.fromCode(j['status']), arrivedPeople: (j['arrived_people'] as num).toInt());
  }

  @override
  Future<void> undoConfirm(StaffSession? session, HeadcountEntry before) =>
      _call('undo_confirm_headcount', before.id, before.status, before.arrivedPeople);

  Future<Object?> _call(String name, String id, HeadcountStatus status, int? people) async {
    try {
      return await api.rpc(name, {'p_household': id, 'p_status': status.code, 'p_people': people});
    } finally {
      changed();
    }
  }
}
