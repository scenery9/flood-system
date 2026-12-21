import 'package:flood_core/flood_core.dart';
import 'package:test/test.dart';

/// Server-side rules are tested in supabase/test/family_test.mjs.
void main() {
  NearbyEvacuation c(String id, double km, {int capacity = 100, int occupancy = 0, int expected = 0, bool open = true, bool checked = true}) =>
      NearbyEvacuation(
          EvacuationPoint(
              id: id, name: id, location: GeoPoint(0, 0), capacity: capacity, occupancy: occupancy,
              expected: expected, isOpen: open, locationChecked: checked),
          km);

  group('FA1 Recommended centre for the family size', () {
    test('skips a nearer centre without room for the whole family', () {
      final r = EvacuationService.recommend([c('A', 1, capacity: 50, occupancy: 47), c('B', 3), c('C', 5)], people: 5);
      expect(r.best!.point.id, 'B');
      expect([for (final o in r.others) o.point.id], ['C']);
    });
    test('the nearest centre with room is picked, even if busier (47 of 100 incl. on the way)', () {
      expect(EvacuationService.recommend([c('A', 1, capacity: 100, occupancy: 40, expected: 7), c('B', 3)], people: 3).best!.point.id, 'A');
    });
    test('a centre that would be over 90% full goes after ones that would not', () {
      final r = EvacuationService.recommend([c('A', 1, capacity: 100, occupancy: 88), c('B', 6)], people: 4);
      expect(r.best!.point.id, 'B');
      expect(r.others.single.point.id, 'A');
    });
    test('closed, unchecked and over-150-km centres are never recommended', () {
      final r = EvacuationService.recommend(
          [c('A', 1, open: false), c('B', 2, checked: false), c('C', 151)], people: 1);
      expect(r.best, isNull);
      expect(r.others, isEmpty);
    });
    test('two picks: nearest, and less crowded / safer by the server score', () {
      // A: 1 km but 80% full after the family; B: 4 km and empty.
      final r = EvacuationService.recommend([c('A', 1, capacity: 100, occupancy: 76), c('B', 4), c('C', 9)], people: 4);
      expect(r.best!.point.id, 'A');
      expect(r.safer!.point.id, 'B'); // 0.5*4/50 + 0.3*4/100 = 0.052 < 0.01 + 0.24
      expect([for (final o in r.others) o.point.id], ['C']); // neither pick repeated
    });
    test('river danger near a centre counts against it; same centre twice gives no second pick', () {
      final list = [c('A', 1), c('B', 2)];
      expect(EvacuationService.recommend(list, people: 2).safer, isNull); // A is both
      final r = EvacuationService.recommend(list, people: 2, hazard: (p) => p.id == 'A' ? 1.0 : 0);
      expect([r.best!.point.id, r.safer!.point.id], ['A', 'B']);
    });
    test('river hazard: nearest gauge within 5 km with a fresh level, as the server does', () {
      StationStatus st(String id, GeoPoint at, RiskLevel? level, {bool stale = false}) => StationStatus(
          station: Station(id: id, name: id, district: 'D', state: 'S', location: at),
          reading: null, level: level, targetLevel: null, percentToTarget: null, isStale: stale,
          age: null, rainIntensity: null, distanceKm: null, mainCause: '');
      final centre = GeoPoint(2.5, 102.8);
      expect(EvacuationService.riverHazard(centre, [st('far', GeoPoint(2.6, 102.8), RiskLevel.danger)]), 0); // ~11 km
      expect(EvacuationService.riverHazard(centre, [
        st('near', GeoPoint(2.51, 102.8), RiskLevel.warning),
        st('nearer-old', GeoPoint(2.501, 102.8), RiskLevel.danger, stale: true),
      ]), 0.67);
    });
    test('at most 2 others to switch to', () {
      final r = EvacuationService.recommend([c('A', 1), c('B', 2), c('C', 3), c('D', 4)], people: 2);
      expect([r.best!.point.id, for (final o in r.others) o.point.id], ['A', 'B', 'C']);
    });
  });

  group('FA1b Centres tab short list (3 centres, 30 km then 150 km)', () {
    List<String> ids(List<(NearbyEvacuation, CentrePick)> l) => [for (final p in l) p.$1.point.id];
    test('3 picks within 30 km; a nearer closed centre is left out while enough fit', () {
      final l = EvacuationService.shortlist([c('X', 1, open: false), c('A', 2), c('B', 5), c('C', 9), c('D', 12)], people: 2);
      expect(ids(l), ['A', 'B', 'C']);
      expect(l.first.$2, CentrePick.nearestSafest);
    });
    test('only 30 km counts while a centre fits there; 150 km is not used', () {
      expect(ids(EvacuationService.shortlist([c('A', 3), c('B', 40)], people: 1)), ['A']);
    });
    test('none fits within 30 km: open centres up to 150 km come first, then nearby fillers', () {
      final l = EvacuationService.shortlist([c('X', 2, open: false), c('A', 80), c('Z', 151)], people: 1);
      expect(ids(l), ['A', 'X']);
      expect(l.last.$2, CentrePick.filler);
    });
    test('nothing open: the 3 nearest of any status within 30 km', () {
      final l = EvacuationService.shortlist([c('A', 1, open: false), c('B', 2, open: false), c('C', 3, open: false), c('D', 4, open: false)], people: 1);
      expect(ids(l), ['A', 'B', 'C']);
      expect(l.every((p) => p.$2 == CentrePick.filler), isTrue);
    });
    test('nothing within 30 km: fillers come from up to 150 km', () {
      expect(ids(EvacuationService.shortlist([c('A', 60, open: false), c('B', 160, open: false)], people: 1)), ['A']);
    });
  });

  // A tiny stand-in for the server: answers by function name, keeps calls.
  Map<String, Object?> familyJson({int v = 1, bool admin = true, String me = 'm1', Object? checkIn}) => {
        'id': 'g1', 'name': 'Tan', 'key_version': v, 'invite_code': admin ? 'ABCDEFGHIJKL' : null, 'me': me,
        'members': [
          {'id': 'm1', 'name': 'Sam', 'role': 'admin', 'age_category': 'adult', 'linked': true, 'is_me': me == 'm1'},
          {'id': 'm2', 'name': 'Mei', 'role': 'member', 'age_category': 'adult', 'linked': true, 'is_me': me == 'm2'},
          {'id': 'm3', 'name': 'Ah Ma', 'role': 'member', 'age_category': 'elderly', 'linked': false, 'mobility_aid': true},
        ],
        'active_headcount': checkIn,
      };

  late List<(String, Map<String, Object?>)> calls;
  late List<Map<String, dynamic>> rows;
  FamilyService service(Map<String, Object?> Function(String) reply, [SettingsStore? store]) => FamilyService(
      rpc: (name, args) async {
        calls.add((name, args));
        return reply(name);
      },
      readLocations: () async => rows,
      keyStore: store ?? InMemorySettingsStore());
  setUp(() {
    calls = [];
    rows = [];
  });

  group('FA2 Family list and invite link', () {
    test('my_family is read into members with roles', () async {
      final f = (await service((_) => familyJson()).load())!;
      expect(f.isAdmin, isTrue);
      expect(f.me.name, 'Sam');
      expect([for (final m in f.othersWithApp) m.name], ['Mei']);
      expect(f.members[2].linked, isFalse);
      expect(f.members[2].mobilityAid, isTrue);
    });
    test('creating a family makes a key; the invite link carries it after #', () async {
      final store = InMemorySettingsStore();
      final s = service((_) => familyJson(), store);
      final f = await s.create(myName: 'Sam', myAge: AgeGroup.adult);
      final link = s.inviteLink(f)!;
      expect(link.query, contains('code=ABCDEFGHIJKL'));
      expect(link.query, isNot(contains('key')));
      expect(link.fragment, startsWith('key='));
      // Kept on the phone: a new start finds the same key.
      final again = service((_) => familyJson(), store);
      await again.load();
      expect(again.key!.toBase64Url(), s.key!.toBase64Url());
    });
    test('joining with the link saves the same key on the new phone', () async {
      final admin = service((_) => familyJson());
      final link = admin.inviteLink(await admin.create(myName: 'Sam', myAge: AgeGroup.adult))!;
      final mei = service((_) => familyJson(admin: false, me: 'm2'));
      final f = await mei.join('$link', myName: 'Mei', myAge: AgeGroup.adult);
      expect(mei.keyOk(f), isTrue);
      expect(mei.key!.toBase64Url(), admin.key!.toBase64Url());
      expect(calls.last.$2['p'], containsPair('code', 'ABCDEFGHIJKL'));
    });
    test('an old link (family key renewed since) is refused', () async {
      final admin = service((_) => familyJson());
      final link = admin.inviteLink(await admin.create(myName: 'Sam', myAge: AgeGroup.adult))!;
      final mei = service((_) => familyJson(v: 2, admin: false, me: 'm2'));
      expect(() => mei.join('$link', myName: 'Mei', myAge: AgeGroup.adult), throwsA(isA<ValidationException>()));
    });
    test('a link with the key in the query is refused before anything is sent', () async {
      final s = service((_) => familyJson());
      expect(() => s.join('floodready://family/join?code=ABCDEFGHIJKL&v=1&key=abc', myName: 'X', myAge: AgeGroup.adult),
          throwsA(isA<ValidationException>()));
      expect(calls, isEmpty);
    });
    test('with the invite web page set, the link is https and everything is after #', () async {
      final s = FamilyService(
          rpc: (n, a) async => familyJson(), readLocations: () async => const [], keyStore: InMemorySettingsStore(),
          web: Uri.parse('https://example.github.io/join/'));
      final link = s.inviteLink(await s.create(myName: 'Sam', myAge: AgeGroup.adult))!;
      expect('$link', startsWith('https://example.github.io/join/#code=ABCDEFGHIJKL&v=1&key='));
      expect(link.query, isEmpty); // the web page's host learns nothing
      final back = s.readInvite('$link');
      expect([back.code, back.key.toBase64Url()], ['ABCDEFGHIJKL', s.key!.toBase64Url()]);
      // Another site's look-alike link is not accepted.
      expect(() => s.readInvite('https://evil.example/join/#code=ABCDEFGHIJKL&v=1&key=${s.key!.toBase64Url()}'),
          throwsA(isA<ValidationException>()));
      expect(() => s.readInvite('https://example.github.io/join/?key=abc#code=ABCDEFGHIJKL&v=1'),
          throwsA(isA<ValidationException>()));
      // What the web page's "Open in FloodReady" hands to the app: all after #.
      final handed = s.readInvite('floodready://family/join#code=ABCDEFGHIJKL&v=1&key=${s.key!.toBase64Url()}');
      expect(handed.code, 'ABCDEFGHIJKL');
    });
    test('preview sends only the code; "I am Ah Ma" joins as her row', () async {
      final admin = service((_) => familyJson());
      final link = '${admin.inviteLink(await admin.create(myName: 'Sam', myAge: AgeGroup.adult))!}';
      final p = service((n) => n == 'preview_family_invite'
          ? {'name': 'Tan', 'key_version': 1, 'people': 3, 'already_in': false, 'in_other_family': false,
              'unclaimed': [{'id': 'm3', 'name': 'Ah Ma', 'age_category': 'elderly'}]}
          : familyJson(admin: false, me: 'm3'));
      final pv = await p.preview(p.readInvite(link));
      expect(calls.last.$2, {'p_code': 'ABCDEFGHIJKL'});
      expect([pv.familyName, pv.people, pv.unclaimed.single.name, pv.unclaimed.single.age, pv.oldLink],
          ['Tan', 3, 'Ah Ma', AgeGroup.elderly, false]);
      final f = await p.join(link, myName: 'Ah Ma', myAge: AgeGroup.elderly, memberId: 'm3');
      expect(calls.last.$2['p'], containsPair('member_id', 'm3'));
      expect(f.me.name, 'Ah Ma');
      expect(p.keyOk(f), isTrue);
    });
    test('preview flags an old link', () async {
      final admin = service((_) => familyJson());
      final link = '${admin.inviteLink(await admin.create(myName: 'Sam', myAge: AgeGroup.adult))!}';
      final p = service((_) => {'name': 'Tan', 'key_version': 2, 'people': 3, 'unclaimed': []});
      expect((await p.preview(p.readInvite(link))).oldLink, isTrue);
    });
    test('renewing the invite makes a new key with the new version', () async {
      var v = 1;
      final s = service((n) => n == 'regenerate_family_invite' ? {'invite_code': 'NEWCODE12345', 'key_version': ++v} : familyJson(v: v));
      final old = await s.create(myName: 'Sam', myAge: AgeGroup.adult);
      final before = s.key!.toBase64Url();
      final f = await s.renewInvite();
      expect(f.keyVersion, 2);
      expect(s.keyOk(f), isTrue);
      expect(s.keyOk(old), isFalse);
      expect(s.key!.toBase64Url(), isNot(before));
    });
  });

  group('FA3 Location: encrypted on the phone, read only by the family', () {
    test('Mei sees Sam\'s pin; the server only ever gets ciphertext', () async {
      final sam = service((_) => familyJson());
      final f = await sam.create(myName: 'Sam', myAge: AgeGroup.adult);
      await sam.sendLocation(f, GeoPoint(2.19, 102.25), DateTime.utc(2026, 12, 7, 9));
      final p = calls.last.$2['p'] as Map;
      expect(p.toString(), isNot(contains('102.25')));
      rows = [
        {'member_id': 'm1', 'ciphertext': p['ciphertext'], 'iv': p['iv'], 'key_version': p['key_version'], 'updated_at': '2026-12-07T09:00:00Z'}
      ];
      final mei = service((_) => familyJson(admin: false, me: 'm2'));
      final mf = await mei.join('${sam.inviteLink(f)}', myName: 'Mei', myAge: AgeGroup.adult);
      final pins = await mei.pins(mf);
      expect(pins.single.member.name, 'Sam');
      expect([pins.single.location.lat, pins.single.location.lon], [2.19, 102.25]);
    });
    test('a pin copied onto another member does not decrypt and is left out', () async {
      final sam = service((_) => familyJson());
      final f = await sam.create(myName: 'Sam', myAge: AgeGroup.adult);
      await sam.sendLocation(f, GeoPoint(2.19, 102.25), DateTime.utc(2026, 12, 7, 9));
      final p = calls.last.$2['p'] as Map;
      rows = [
        {'member_id': 'm3', 'ciphertext': p['ciphertext'], 'iv': p['iv'], 'key_version': 1}
      ];
      final mei = service((_) => familyJson(admin: false, me: 'm2'));
      expect(await mei.pins(await mei.join('${sam.inviteLink(f)}', myName: 'Mei', myAge: AgeGroup.adult)), isEmpty);
    });
    test('sharing needs at least one person chosen', () async {
      final s = service((_) => familyJson());
      expect(() => s.setSharing(on: true, viewerIds: const []), throwsA(isA<ValidationException>()));
      await s.setSharing(on: true, hours: 8, viewerIds: const ['m2']);
      expect(calls.last.$2['p'], {'enabled': true, 'hours': 8, 'viewer_ids': ['m2']});
    });
  });

  group('FA4 One registration for the whole family, one centre', () {
    final checkIn = {
      'total': 3, 'status': 'on_the_way', 'centre_id': 'pps-2', 'centre_name': 'Dewan B',
      'allocation_note': 'Assigned to Dewan B (3.1 km). Dewan A: full (50 of 50 places taken)',
      'members': [{'id': 'm1'}, {'id': 'm2'}, {'id': 'm3'}], 'registered_by_me': true,
    };
    test('sends who is coming and where from; reads the centre and the reason', () async {
      final s = service((_) => {'status': 'registered', 'headcount': checkIn});
      final r = await s.register(memberIds: const ['m1', 'm2', 'm3'], from: GeoPoint(2.2, 102.2), centreId: 'pps-1');
      expect(calls.last.$1, 'submit_family_headcount');
      expect(calls.last.$2['p'], containsPair('lat', 2.2));
      expect(calls.last.$2['p'], containsPair('centre_id', 'pps-1'));
      expect(r.registered, isTrue);
      expect(r.checkIn!.centreName, 'Dewan B');
      expect(r.checkIn!.memberIds, ['m1', 'm2', 'm3']);
      expect(r.checkIn!.note, contains('full'));
    });
    test('another member already registered: nothing changes, theirs is shown', () async {
      final s = service((_) => {'status': 'already_registered', 'existing': {...checkIn, 'registered_by': 'Mei', 'registered_by_me': false}});
      final r = await s.register(memberIds: const ['m1']);
      expect(r.registered, isFalse);
      expect(r.checkIn!.registeredBy, 'Mei');
    });
    test('nobody chosen is refused', () async {
      expect(() => service((_) => {}).register(memberIds: const []), throwsA(isA<ValidationException>()));
    });
  });
}
