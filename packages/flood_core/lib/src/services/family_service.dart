import '../errors.dart';
import '../models/family.dart';
import '../security/family_location_crypto.dart';
import '../util/geo.dart';
import 'robot_check.dart';
import 'settings_service.dart';

/// Calls a database function as this phone (SupabaseApi.rpc).
typedef FamilyRpc = Future<Object?> Function(String name, Map<String, Object?> args);

/// Reads the family_locations rows this phone may see (ciphertext only).
typedef FamilyLocationRows = Future<List<Map<String, dynamic>>> Function();

class FamilyPin {
  const FamilyPin(this.member, this.location, this.updatedAt);
  final FamilyMember member;
  final SharedLocation location;
  final DateTime updatedAt;
}

class FamilyRegistration {
  const FamilyRegistration({required this.registered, this.checkIn});

  /// False when another member already registered, so nothing changed
  final bool registered;
  final FamilyCheckIn? checkIn;
}

class InvitePreview {
  const InvitePreview({
    required this.invite,
    required this.familyName,
    required this.people,
    required this.unclaimed,
    this.alreadyIn = false,
    this.inOtherFamily = false,
    this.oldLink = false,
  });
  final FamilyInvite invite;
  final String familyName;
  final int people;

  /// People with no app yet, so "I am ..." links to them
  final List<({String id, String name, AgeGroup age})> unclaimed;

  /// This phone is already in the family: opening the link only updates the key.
  final bool alreadyIn;

  /// This phone is in another family: it must leave that one first.
  final bool inOtherFamily;

  /// The admin has made a newer link since this one.
  final bool oldLink;

  bool get full => people >= FamilyService.maxPeople;
}

/// Family list, invites, location and shelter registration. The AES-256 family key stays on the phones and travels in the link's #fragment.
class FamilyService {
  FamilyService({required this.rpc, required this.readLocations, required this.keyStore, this.web});
  final FamilyRpc rpc;
  final FamilyLocationRows readLocations;
  final SettingsStore keyStore;

  /// Invite web page, so chat apps make the link tappable. Null uses floodready://
  final Uri? web;

  static const maxPeople = 10;

  static const shareHours = [1, 8, 24];

  FamilyKey? _key;
  FamilyKey? get key => _key;

  bool keyOk(Family f) => _key != null && _key!.version == f.keyVersion;

  Future<void> _loadKey() async {
    final m = await keyStore.load();
    final k = m['key'], v = int.tryParse(m['v'] ?? '');
    try {
      _key = k == null || v == null ? null : FamilyKey.fromBase64Url(k, v);
    } on ValidationException {
      _key = null;
    }
  }

  Future<void> _saveKey(FamilyKey? k) async {
    _key = k;
    await keyStore.save(k == null ? {} : {'key': k.toBase64Url(), 'v': '${k.version}'});
  }

  Family _family(Object? r) => Family.fromJson(r) ?? (throw ValidationException('Unexpected reply from the server'));

  Future<Family?> load() async {
    await _loadKey();
    return Family.fromJson(await rpc('my_family', {}));
  }

  static Map<String, Object?> _person(String name, AgeGroup age, {String? phone, bool? mobilityAid, bool? outstation}) {
    final n = name.trim();
    if (n.isEmpty || n.length > 40) throw ValidationException('Name must be 1 to 40 characters');
    return {
      'display_name': n,
      'age_category': age.code,
      if (phone != null) 'phone_e164': phone.trim(),
      if (mobilityAid != null) 'mobility_aid': mobilityAid,
      if (outstation != null) 'is_outstation': outstation,
    };
  }

  Future<Family> create({required String myName, required AgeGroup myAge, String familyName = 'My Family'}) async {
    final f = _family(await rpc('create_family_group', {
      'p': {'name': familyName.trim(), ..._person(myName, myAge)}
    }));
    await _saveKey(await FamilyKey.generate(version: f.keyVersion));
    return f;
  }

  Future<Family> addMember(Family f, {required String name, required AgeGroup age, String? phone, bool mobilityAid = false}) async {
    if (f.members.length >= maxPeople) throw ValidationException('A family can have up to $maxPeople people');
    await rpc('add_family_member', {
      'p': _person(name, age, phone: phone == null || phone.trim().isEmpty ? null : phone, mobilityAid: mobilityAid)
    });
    return (await load())!;
  }

  Future<Family> updateMember(String memberId,
          {String? name, AgeGroup? age, bool? mobilityAid, bool? outstation}) async =>
      _family(await rpc('update_family_member', {
        'p_member': memberId,
        'p': {
          if (name != null) 'display_name': name.trim(),
          if (age?.code != null) 'age_category': age?.code,
          if (mobilityAid != null) 'mobility_aid': mobilityAid,
          if (outstation != null) 'is_outstation': outstation,
        }
      }));

  Future<Family> removeMember(String memberId) async =>
      _family(await rpc('remove_family_member', {'p_member': memberId}));

  Future<void> leave() async {
    await rpc('leave_family_group', {});
    await _saveKey(null);
  }

  Future<void> forgetKey() => _saveKey(null);

  /// Null when this phone has no current key, e.g. after a reinstall
  Uri? inviteLink(Family f) =>
      f.inviteCode == null || !keyOk(f) ? null : FamilyInvite(f.inviteCode!, _key!).toUri(web: web);

  /// New code and key. The old link stops working.
  Future<Family> renewInvite() async {
    final r = await rpc('regenerate_family_invite', {});
    final v = r is Map ? r['key_version'] : null;
    if (v is! num) throw ValidationException('Unexpected reply from the server');
    await _saveKey(await FamilyKey.generate(version: v.toInt()));
    return (await load())!;
  }

  FamilyInvite readInvite(String link) {
    final Uri uri;
    try {
      uri = Uri.parse(link.trim());
    } on FormatException {
      throw ValidationException('Not a FloodReady family invite');
    }
    return FamilyInvite.parse(uri, web: web);
  }

  /// Sends only the invite code, never the key
  Future<InvitePreview> preview(FamilyInvite invite) async {
    final r = await rpc('preview_family_invite', {'p_code': invite.code});
    if (r is! Map) throw ValidationException('Unexpected reply from the server');
    final v = r['key_version'];
    return InvitePreview(
      invite: invite,
      familyName: '${r['name'] ?? ''}',
      people: (r['people'] as num?)?.toInt() ?? 0,
      alreadyIn: r['already_in'] == true,
      inOtherFamily: r['in_other_family'] == true,
      oldLink: v is num && v.toInt() != invite.key.version,
      unclaimed: [
        for (final m in (r['unclaimed'] as List? ?? const []))
          if (m is Map && m['id'] is String)
            (id: m['id'] as String, name: '${m['name'] ?? ''}', age: AgeGroup.parse(m['age_category']) ?? AgeGroup.adult),
      ],
    );
  }

  /// [memberId] claims an existing person instead of adding a new one
  Future<Family> join(String link,
      {required String myName, required AgeGroup myAge, String? phone, String? memberId}) async {
    final invite = readInvite(link);
    final f = _family(await rpc('join_family_group', {
      'p': {
        'code': invite.code,
        ..._person(myName, myAge, phone: phone == null || phone.trim().isEmpty ? null : phone),
        if (memberId != null) 'member_id': memberId,
      }
    }));
    if (f.keyVersion != invite.key.version) {
      throw ValidationException('This invite is old. Ask the family admin for the new link');
    }
    await _saveKey(invite.key);
    return f;
  }

  Future<Family> setSharing({required bool on, int hours = 8, List<String> viewerIds = const []}) async {
    if (on && viewerIds.isEmpty) throw ValidationException('Choose who can see your location');
    return _family(await rpc('set_location_sharing', {
      'p': {'enabled': on, if (on) 'hours': hours, if (on) 'viewer_ids': viewerIds}
    }));
  }

  Future<void> sendLocation(Family f, GeoPoint at, DateTime now) async {
    if (!keyOk(f)) throw ValidationException('Open the newest family invite link first');
    final e = await FamilyLocationCrypto.encrypt(SharedLocation(lat: at.lat, lon: at.lon, at: now), _key!,
        groupId: f.id, memberId: f.meId);
    await rpc('put_family_location', {
      'p': {'ciphertext': e.ciphertext, 'iv': e.iv, 'key_version': e.keyVersion}
    });
  }

  /// Rows that do not decrypt are left out, never guessed
  Future<List<FamilyPin>> pins(Family f) async {
    if (!keyOk(f)) return const [];
    final out = <FamilyPin>[];
    for (final row in await readLocations()) {
      final id = row['member_id'];
      final m = f.members.where((x) => x.id == id && !x.isMe).firstOrNull;
      if (m == null || row['ciphertext'] is! String || row['iv'] is! String || row['key_version'] is! num) continue;
      try {
        final loc = await FamilyLocationCrypto.decrypt(
            EncryptedLocation(
                ciphertext: row['ciphertext'] as String,
                iv: row['iv'] as String,
                keyVersion: (row['key_version'] as num).toInt()),
            _key!,
            groupId: f.id,
            memberId: m.id);
        out.add(FamilyPin(m, loc, DateTime.tryParse('${row['updated_at']}') ?? loc.at));
      } on Exception {
        continue;
      }
    }
    return out;
  }

  /// The server picks a centre with room for everyone, keeping [centreId] if it is under 90% full
  Future<FamilyRegistration> register(
      {required List<String> memberIds,
      int extraPeople = 0,
      int pets = 0,
      String? centreId,
      GeoPoint? from,
      bool replaceOther = false}) async {
    if (memberIds.length + extraPeople < 1) throw ValidationException('Choose who is coming');
    final robot = await solveRobotCheck(rpc);
    final r = await rpc('submit_family_headcount', {
      'p': {
        'member_ids': memberIds,
        'extra_people': extraPeople,
        'pets': pets,
        if (centreId != null) 'centre_id': centreId,
        if (from?.lat != null) 'lat': from?.lat,
        if (from?.lon != null) 'lon': from?.lon,
        'force_update': replaceOther,
        if (robot != null) 'robot': robot,
      }
    });
    if (r is! Map) throw ValidationException('Unexpected reply from the server');
    if (r['status'] == 'already_registered') {
      return FamilyRegistration(registered: false, checkIn: FamilyCheckIn.fromJson(r['existing']));
    }
    return FamilyRegistration(registered: true, checkIn: FamilyCheckIn.fromJson(r['headcount']));
  }

  Future<FamilyCheckIn?> reassign(GeoPoint from) async =>
      FamilyCheckIn.fromJson(await rpc('allocate_family_shelter', {'p_lat': from.lat, 'p_lon': from.lon}));

  /// Checking in is done by centre staff
  Future<void> cancel() async {
    await rpc('set_family_headcount_status', {'p_status': 'left'});
  }
}
