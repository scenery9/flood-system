/// A family as my_family() returns it, up to 10 people.
library;

enum AgeGroup {
  baby('baby'),
  child('child'),
  adult('adult'),
  elderly('elderly');

  const AgeGroup(this.code);
  final String code;

  static AgeGroup? parse(Object? s) {
    for (final a in values) {
      if (a.code == s) return a;
    }
    return null;
  }
}

class FamilyMember {
  const FamilyMember({
    required this.id,
    required this.name,
    required this.age,
    this.isAdmin = false,
    this.phone,
    this.linked = false,
    this.isMe = false,
    this.mobilityAid = false,
    this.outstation = false,
    this.sharing = false,
    this.sharingUntil,
    this.canSeeMe = false,
  });
  final String id;
  final String name;
  final AgeGroup age;
  final bool isAdmin;
  final String? phone;

  /// Joined with the invite on their own phone
  final bool linked;
  final bool isMe;
  final bool mobilityAid;

  /// Not counted as coming, and location sharing is paused
  final bool outstation;

  final bool sharing;
  final DateTime? sharingUntil;

  final bool canSeeMe;

  static FamilyMember? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'], name = j['name'], age = AgeGroup.parse(j['age_category']);
    if (id is! String || name is! String || age == null) return null;
    return FamilyMember(
      id: id,
      name: name,
      age: age,
      isAdmin: j['role'] == 'admin',
      phone: j['phone_e164'] as String?,
      linked: j['linked'] == true,
      isMe: j['is_me'] == true,
      mobilityAid: j['mobility_aid'] == true,
      outstation: j['is_outstation'] == true,
      sharing: j['sharing'] == true,
      sharingUntil: DateTime.tryParse('${j['sharing_expires_at']}'),
      canSeeMe: j['can_see_me'] == true,
    );
  }
}

class FamilyCheckIn {
  const FamilyCheckIn({
    required this.total,
    required this.status,
    this.centreId,
    this.centreName,
    this.note,
    this.memberIds = const [],
    this.extraPeople = 0,
    this.pets = 0,
    this.registeredBy,
    this.registeredByMe = false,
    this.expiresAt,
    this.crowded = false,
  });
  final int total;

  final String status;
  final String? centreId;
  final String? centreName;
  final String? note;
  final List<String> memberIds;
  final int extraPeople;
  final int pets;
  final String? registeredBy;
  final bool registeredByMe;
  final DateTime? expiresAt;

  /// More people are on the way than the centre can promise places to
  final bool crowded;

  bool get arrived => status == 'arrived';

  static FamilyCheckIn? fromJson(Object? j) {
    if (j is! Map || j['total'] is! num || j['status'] is! String) return null;
    return FamilyCheckIn(
      total: (j['total'] as num).toInt(),
      status: j['status'] as String,
      centreId: j['centre_id'] as String?,
      centreName: j['centre_name'] as String?,
      note: j['allocation_note'] as String?,
      memberIds: [
        for (final m in (j['members'] is List ? j['members'] as List : const []))
          if (m is Map && m['id'] is String) m['id'] as String,
      ],
      extraPeople: (j['extra_people'] as num?)?.toInt() ?? 0,
      pets: (j['pets'] as num?)?.toInt() ?? 0,
      registeredBy: j['registered_by'] as String?,
      registeredByMe: j['registered_by_me'] == true,
      expiresAt: DateTime.tryParse('${j['expires_at']}'),
      crowded: j['crowded'] == true,
    );
  }
}

class Family {
  const Family({
    required this.id,
    required this.name,
    required this.keyVersion,
    required this.meId,
    required this.members,
    this.inviteCode,
    this.checkIn,
  });
  final String id;
  final String name;
  final int keyVersion;

  /// Admin only
  final String? inviteCode;
  final String meId;
  final List<FamilyMember> members;
  final FamilyCheckIn? checkIn;

  FamilyMember get me => members.firstWhere((m) => m.id == meId);
  bool get isAdmin => me.isAdmin;

  /// The only people who can see a location
  List<FamilyMember> get othersWithApp => [for (final m in members) if (m.linked && !m.isMe) m];

  List<FamilyMember> get atHome => [for (final m in members) if (!m.outstation) m];

  static Family? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'], me = j['me'], v = j['key_version'];
    if (id is! String || me is! String || v is! num) return null;
    final members = [
      for (final m in (j['members'] is List ? j['members'] as List : const []))
        if (FamilyMember.fromJson(m) != null) FamilyMember.fromJson(m)!,
    ];
    if (!members.any((m) => m.id == me)) return null;
    return Family(
      id: id,
      name: (j['name'] as String?) ?? 'My Family',
      keyVersion: v.toInt(),
      inviteCode: j['invite_code'] as String?,
      meId: me,
      members: members,
      checkIn: FamilyCheckIn.fromJson(j['active_headcount']),
    );
  }
}
