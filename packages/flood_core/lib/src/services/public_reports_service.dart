import 'dart:convert';

import '../data/supabase_api.dart';
import '../errors.dart';
import '../models/headcount.dart';
import '../util/geo.dart';
import 'robot_check.dart';
import 'settings_service.dart';

// Same rules as supabase/public_reports.sql, which is what counts live.


enum SpecialNeed {
  wheelchair('wheelchair'),
  power('power'),
  babyFormula('formula'),
  diapers('diapers'),
  coldMedicine('cold_medicine'),
  paracetamol('paracetamol'),
  pet('pet'),
  other('other');

  const SpecialNeed(this.code);
  final String code;

  static SpecialNeed? fromCode(Object? v) {
    for (final s in values) {
      if (s.code == v) return s;
    }
    return null;
  }
}

class HeadcountDraft {
  HeadcountDraft({
    required this.total,
    this.babies = 0,
    this.children = 0,
    this.adults = 0,
    this.elderly = 0,
    this.reducedMobility = 0,
    this.pets = 0,
    this.dailyMedicine = false,
    this.powerMachine = false,
    this.needs = const {},
    this.otherNeed = '',
    this.centreId,
    this.location,
    this.status = HeadcountStatus.onTheWay,
    this.padUsers = 0,
  });
  final int total;

  /// At most adults plus older people
  final int padUsers;

  /// Age groups never add up to more than [total]
  final int babies;
  final int children;
  final int adults;
  final int elderly;
  final int reducedMobility;
  final int pets;
  final bool dailyMedicine;

  /// Someone uses oxygen or a machine that needs power.
  final bool powerMachine;
  final Set<SpecialNeed> needs;

  final String otherNeed;

  /// If the server does not know this centre it picks the nearest open one. The location is not stored.
  final String? centreId;
  final GeoPoint? location;
  final HeadcountStatus status;

  Map<String, Object?> toJson() => {
        'total': total,
        'babies': babies,
        'children': children,
        'adults': adults,
        'elderly': elderly,
        'reduced_mobility': reducedMobility,
        'pets': pets,
        'daily_medicine': dailyMedicine,
        'power_machine': powerMachine,
        'needs': [for (final n in SpecialNeed.values) if (needs.contains(n)) n.code],
        'other_need': needs.contains(SpecialNeed.other) ? otherNeed.trim() : '',
        'pad_users': padUsers,
        'centre_id': centreId,
        if (location != null) 'lat': location!.lat,
        if (location != null) 'lon': location!.lon,
        'status': status.code,
      };
}

class MyHeadcount {
  MyHeadcount({
    required this.total,
    required this.babies,
    required this.elderly,
    required this.reducedMobility,
    required this.needs,
    this.children = 0,
    this.adults = 0,
    this.pets = 0,
    this.dailyMedicine = false,
    this.powerMachine = false,
    required this.status,
    required this.updatedAt,
    required this.expiresAt,
    this.otherNeed = '',
    this.centreId,
    this.centreName,
    this.padUsers = 0,
    this.crowded = false,
  });
  final int total;
  final int babies;
  final int elderly;
  final int reducedMobility;
  final int padUsers;
  final int children;
  final int adults;
  final int pets;
  final bool dailyMedicine;
  final bool powerMachine;
  final Set<SpecialNeed> needs;
  final String otherNeed;
  final HeadcountStatus status;
  final DateTime updatedAt;

  /// After this the count stops, so forgotten "Left" taps do not count for ever
  final DateTime expiresAt;
  final String? centreId;
  final String? centreName;

  /// More people are on the way than the centre can promise places to
  final bool crowded;

  bool isCurrent(DateTime now) => status != HeadcountStatus.left && now.isBefore(expiresAt);

  Map<String, Object?> toJson() => {
        'total': total,
        'babies': babies,
        'elderly': elderly,
        'reduced_mobility': reducedMobility,
        'children': children,
        'adults': adults,
        'pets': pets,
        'daily_medicine': dailyMedicine,
        'power_machine': powerMachine,
        'needs': [for (final n in needs) n.code],
        'other_need': otherNeed,
        'status': status.code,
        'updated_at': updatedAt.toUtc().toIso8601String(),
        'expires_at': expiresAt.toUtc().toIso8601String(),
        'centre_id': centreId,
        'centre_name': centreName,
        'pad_users': padUsers,
      };

  static MyHeadcount? fromJson(Object? j) {
    try {
      final m = j as Map;
      int n(String k) => (m[k] as num).toInt();
      int opt(String k) => m[k] is num ? (m[k] as num).toInt() : 0;
      final centre = m['centre_id'] ?? m['evacuation_point_id'];
      final name = m['centre_name'];
      return MyHeadcount(
          total: n('total'),
          babies: n('babies'),
          elderly: n('elderly'),
          reducedMobility: n('reduced_mobility'),
          children: opt('children'),
          adults: opt('adults'),
          pets: opt('pets'),
          dailyMedicine: m['daily_medicine'] == true,
          powerMachine: m['power_machine'] == true,
          needs: {
            for (final c in (m['needs'] as List?) ?? const [])
              if (SpecialNeed.fromCode(c) != null) SpecialNeed.fromCode(c)!,
          },
          otherNeed: '${m['other_need'] ?? ''}',
          status: HeadcountStatus.fromCode(m['status']),
          updatedAt: DateTime.parse('${m['updated_at']}').toLocal(),
          expiresAt: DateTime.parse('${m['expires_at']}').toLocal(),
          centreId: centre == null ? null : '$centre',
          centreName: name is String && name.isNotEmpty ? name : null,
          padUsers: opt('pad_users'),
          crowded: m['crowded'] == true);
    } catch (_) {
      return null;
    }
  }
}

abstract class PublicReportsBackend {
  /// False for the phone-only version, so the app can say staff will not see it
  bool get reachesStaff;

  Future<MyHeadcount> submitHeadcount(HeadcountDraft draft);
  Future<MyHeadcount?> myHeadcount();
  Future<MyHeadcount> setHeadcountStatus(HeadcountStatus status);
  Future<void> removeHeadcount();
}

/// Headcounts sent to relief centres. Checks forms before sending. Throws [ValidationException].
class PublicReportsService {
  PublicReportsService(this.backend);
  final PublicReportsBackend backend;

  static const maxOtherNeed = 200;
  static const maxPeople = 30;
  static const maxPets = 20;

  /// Same as supabase/arrivals.sql
  static DateTime headcountExpiry(HeadcountStatus s, DateTime now) => switch (s) {
        HeadcountStatus.onTheWay => now.add(holdPlacesFor),
        HeadcountStatus.arrived => now.add(const Duration(days: 30)),
        HeadcountStatus.left => now,
      };

  bool get reachesStaff => backend.reachesStaff;

  void checkHeadcount(HeadcountDraft d) {
    if (d.total < 1 || d.total > maxPeople) {
      throw ValidationException('Number of people must be 1 to $maxPeople');
    }
    if (d.babies < 0 || d.children < 0 || d.adults < 0 || d.elderly < 0 || d.reducedMobility < 0 || d.pets < 0) {
      throw ValidationException('Numbers cannot be negative');
    }
    // 0 means age groups not given by older app versions
    final grouped = d.babies + d.children + d.adults + d.elderly;
    if (grouped != 0 && grouped != d.total) {
      throw ValidationException('Babies, children, adults and older people must add up to the ${d.total} people coming');
    }
    if (d.pets > maxPets) throw ValidationException('At most $maxPets pets');
    if (d.reducedMobility > d.total) {
      throw ValidationException('People who need help moving cannot be more than the total');
    }
    if (d.padUsers < 0 || d.padUsers > d.adults + d.elderly) {
      throw ValidationException('People who need sanitary pads cannot be more than the adults and older people');
    }
    if (d.otherNeed.trim().length > maxOtherNeed) {
      throw ValidationException('Other need is too long (max $maxOtherNeed characters)');
    }
  }

  Future<MyHeadcount> submitHeadcount(HeadcountDraft d) async {
    checkHeadcount(d);
    return backend.submitHeadcount(d);
  }

  Future<MyHeadcount?> myHeadcount() => backend.myHeadcount();
  Future<MyHeadcount> setHeadcountStatus(HeadcountStatus s) => backend.setHeadcountStatus(s);
  Future<void> removeHeadcount() => backend.removeHeadcount();
}

class SupabaseReportsBackend implements PublicReportsBackend {
  SupabaseReportsBackend(this.api);
  final SupabaseApi api;

  @override
  bool get reachesStaff => true;

  MyHeadcount _one(Object? r) =>
      MyHeadcount.fromJson(r) ?? (throw SupabaseException('Unexpected reply from the server'));

  @override
  Future<MyHeadcount> submitHeadcount(HeadcountDraft d) async {
    final robot = await solveRobotCheck(api.rpc);
    return _one(await api.rpc('submit_headcount', {
      'p': {...d.toJson(), if (robot != null) 'robot': robot}
    }));
  }

  @override
  Future<MyHeadcount?> myHeadcount() async {
    final r = await api.rpc('my_headcount', {});
    return r == null ? null : MyHeadcount.fromJson(r);
  }

  @override
  Future<MyHeadcount> setHeadcountStatus(HeadcountStatus s) async =>
      _one(await api.rpc('set_headcount_status', {'p_status': s.code}));

  @override
  Future<void> removeHeadcount() async {
    await api.rpc('remove_headcount', {});
  }
}

/// Phone-only backend for sample mode and tests. Nothing reaches staff.
class LocalReportsBackend implements PublicReportsBackend {
  LocalReportsBackend(this.store, {DateTime Function()? clock, this.centreName}) : _clock = clock ?? DateTime.now;
  final SettingsStore store;
  final DateTime Function() _clock;

  final String? Function(String centreId)? centreName;

  @override
  bool get reachesStaff => false;

  Future<Map<String, String>> _all() => store.load();

  @override
  Future<MyHeadcount> submitHeadcount(HeadcountDraft d) async {
    final now = _clock();
    final h = MyHeadcount(
        total: d.total,
        babies: d.babies,
        elderly: d.elderly,
        reducedMobility: d.reducedMobility,
        children: d.children,
        adults: d.adults,
        pets: d.pets,
        dailyMedicine: d.dailyMedicine,
        powerMachine: d.powerMachine,
        needs: d.needs,
        otherNeed: d.needs.contains(SpecialNeed.other) ? d.otherNeed.trim() : '',
        status: d.status,
        updatedAt: now,
        expiresAt: PublicReportsService.headcountExpiry(d.status, now),
        centreId: d.centreId,
        centreName: d.centreId == null ? null : centreName?.call(d.centreId!),
        padUsers: d.padUsers);
    await _keep(h);
    return h;
  }

  Future<void> _keep(MyHeadcount h) async {
    final all = await _all();
    all['headcount'] = jsonEncode(h.toJson());
    await store.save(all);
  }

  @override
  Future<MyHeadcount?> myHeadcount() async {
    final raw = (await _all())['headcount'];
    return raw == null ? null : MyHeadcount.fromJson(jsonDecode(raw));
  }

  @override
  Future<MyHeadcount> setHeadcountStatus(HeadcountStatus s) async {
    final h = await myHeadcount() ?? (throw NotFoundException('headcount', 'this phone'));
    final now = _clock();
    final updated = MyHeadcount(
        total: h.total,
        babies: h.babies,
        elderly: h.elderly,
        reducedMobility: h.reducedMobility,
        children: h.children,
        adults: h.adults,
        pets: h.pets,
        dailyMedicine: h.dailyMedicine,
        powerMachine: h.powerMachine,
        needs: h.needs,
        otherNeed: h.otherNeed,
        padUsers: h.padUsers,
        status: s,
        updatedAt: now,
        expiresAt: PublicReportsService.headcountExpiry(s, now),
        centreId: h.centreId,
        centreName: h.centreName);
    await _keep(updated);
    return updated;
  }

  @override
  Future<void> removeHeadcount() async {
    final all = await _all()..remove('headcount');
    await store.save(all);
  }
}
