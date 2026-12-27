import 'dart:convert';

import 'package:flood_core/flood_core.dart';
import 'package:test/test.dart';
import 'helpers.dart';

void main() {
  late World w;
  late ResourcePoint kajang;
  late StaffLoginService login;
  // Test logins only. Real accounts are made in the Supabase dashboard.
  const passwords = {'admin1': 'Admin1@123', 'admin2': 'Admin2@123', 'admin3': 'Admin3@123'};

  setUp(() async {
    w = World();
    kajang = await w.resources.addPoint(admin, district: 'HULU LANGAT', name: 'Stor Bantuan Kajang', location: GeoPoint(2.99, 101.79));
    for (final (n, role) in [(1, StaffRole.superAdmin), (2, StaffRole.coordinator), (3, StaffRole.fieldOfficer)]) {
      await w.staffTable.put('auth-$n', StaffAccount(
          id: 'auth-$n', fullName: 'Admin $n', username: 'admin$n', role: role,
          assignedDistrict: role == StaffRole.coordinator ? 'HULU LANGAT' : null,
          assignedResourcePointId: role == StaffRole.fieldOfficer ? kajang.id : null));
    }
    login = StaffLoginService(
        accounts: w.staff,
        signIn: (u, p) async =>
            passwords[u] == p ? 'auth-${u.substring(5)}' : throw PermissionDeniedException('Wrong username or password'));
  });

  group('RA1 Staff password rule', () {
    test('the three test passwords pass', () {
      for (final p in passwords.values) {
        expect(staffPasswordProblem(p), isNull, reason: p);
      }
    });
    test('each missing part is named', () {
      expect(staffPasswordProblem('Ab1@'), 'Use at least 8 characters');
      expect(staffPasswordProblem('admin1@123'), 'Add a capital letter');
      expect(staffPasswordProblem('ADMIN1@123'), 'Add a small letter');
      expect(staffPasswordProblem('Admin@abc'), 'Add a number');
      expect(staffPasswordProblem('Admin1234'), 'Add a symbol, such as @ or #');
    });
  });

  group('RA2 Staff sign-in', () {
    test('each account gets its role and area', () async {
      final a1 = await login.login('admin1', 'Admin1@123');
      final a2 = await login.login(' Admin2 ', 'Admin2@123');
      final a3 = await login.login('admin3', 'Admin3@123');
      expect(a1.account.role, StaffRole.superAdmin);
      expect((a2.account.role, a2.district), (StaffRole.coordinator, 'HULU LANGAT'));
      expect((a3.account.role, a3.district), (StaffRole.fieldOfficer, 'HULU LANGAT'));
      expect(AccessControl.can(a3.account.role, Permission.managePoints), isFalse);
    });
    test('wrong password, blank fields and deactivated staff are refused', () async {
      await expectLater(login.login('admin1', 'Admin2@123'), throwsA(isA<PermissionDeniedException>()));
      await expectLater(login.login('', 'x'), throwsA(isA<ValidationException>()));
      await w.staffTable.put('auth-3', (await w.staffTable.byId('auth-3'))!.copyWith(active: false));
      await expectLater(login.login('admin3', 'Admin3@123'), throwsA(isA<PermissionDeniedException>()));
    });
    test('Supabase sign-in sends the login email and reads the user id', () async {
      final http = FakeHttp();
      const config = SupabaseConfig(url: 'https://demo.supabase.co', publishableKey: 'sb_publishable_test');
      StaffSignIn via(FakeHttp h) =>
          supabaseStaffSignIn(SupabaseAuth(config: config, send: h.send, store: InMemorySettingsStore(), anonymous: false));
      final signIn = via(http);
      http.reply('/auth/v1/token', 200,
          jsonEncode({'access_token': 'a', 'refresh_token': 'r', 'expires_in': 3600, 'user': {'id': 'auth-1'}}));
      expect(await signIn('admin1', 'Admin1@123'), 'auth-1');
      final call = http.calls.single;
      expect(call.uri.queryParameters['grant_type'], 'password');
      expect(call.json, {'email': 'admin1@staff.floodready.invalid', 'password': 'Admin1@123'});

      final bad = FakeHttp()..reply('/auth/v1/token', 400, '{"error":"invalid_grant"}');
      await expectLater(via(bad)('admin1', 'x'), throwsA(isA<PermissionDeniedException>()));
      final down = FakeHttp()..offline = true;
      await expectLater(via(down)('admin1', 'x'), throwsA(isA<SupabaseException>()));
    });
  });

  group('RA3 Supply list and check', () {
    test('every supply cites a listed study', () {
      final keys = {for (final e in ReliefSupplies.evidence) e.key};
      for (final s in ReliefSupplies.all) {
        expect(s.why, isNotEmpty, reason: s.id);
        for (final k in s.packs) {
          expect(k.size, greaterThan(0), reason: s.id);
        }
        expect(keys.containsAll(s.why), isTrue, reason: s.id);
        expect(s.counted, s.per != null, reason: s.id);
      }
    });
    test('needed vs in stock for 3 days', () async {
      final c = await w.evacuation.add(admin, district: 'HULU LANGAT', name: 'SK Kajang', location: GeoPoint(2.99, 101.78),
          capacity: 100, resourcePointId: kajang.id);
      await w.evacuation.setOccupancy(admin, c.id, 40);
      await w.resources.addItem(admin, resourcePointId: kajang.id, name: 'Air botol 1.5L', quantity: 300, supplyId: 'water');
      // Expired water does not count.
      await w.resources.addItem(admin, resourcePointId: kajang.id, name: 'Old water', quantity: 999, supplyId: 'water',
          expiryDate: kNow.subtract(const Duration(days: 1)));
      final lines = {for (final l in await w.resources.supplyCheck(admin, kajang.id, babies: 3, elderly: 2, reducedMobility: 2)) l.supply.id: l};
      expect((lines['water']!.needed, lines['water']!.inStock, lines['water']!.short), (360.0, 300.0, 60.0));
      // Cooking at the centre (default): rice, canned food, oil...; meal packs have no target.
      expect(lines['meal']!.needed, isNull);
      expect(lines['rice']!.needed, 42); // 0.35 kg x 40 x 3 days = 4.2 bags of 10 kg
      expect(lines['canned']!.needed, 120);
      expect(lines['oil']!.needed, 3); // 0.025 L x 120 = 3 L
      expect(lines['blanket']!.needed, 40);
      expect(lines['sanitary_pads']!.needed, 480); // nobody registered: 40 / 2 x 24 pads
      expect(lines['porridge']!.needed, 12); // 2 a day x 2 elderly x 3 days
      expect(lines['infant_cereal']!.needed, 18);
      expect(lines['diapers']!.needed, 54); // 6 a day x 3 babies x 3 days
      expect(lines['wheelchair']!.needed, 2);
      expect(lines['paracetamol']!.needed, 0, reason: 'no family asked for it');
      expect((lines['mat']!.needed, lines['mat']!.short), (null, 0));
      // 30 people registered, 10 of them need pads; 10 people did not register.
      final known = {
        for (final l in await w.resources.supplyCheck(admin, kajang.id, padUsers: 10, registered: 30, plan: FoodPlan.mealPacks)) l.supply.id: l
      };
      expect(known['sanitary_pads']!.needed, 360); // 24 x (10 + 10 / 2)
      expect((known['meal']!.needed, known['rice']!.needed), (360.0, null));
      final asked = {for (final l in await w.resources.supplyCheck(admin, kajang.id, paracetamolFamilies: 4)) l.supply.id: l};
      expect(asked['paracetamol']!.needed, 4, reason: 'one strip per family, not per day');
      // 40 here + 5 registered and not here yet: plan for 45 so we do not run short.
      final coming = {for (final l in await w.resources.supplyCheck(admin, kajang.id, notYetIn: 5)) l.supply.id: l};
      expect(coming['blanket']!.needed, 45);
    });
    test('closed centres do not count; other areas are refused', () async {
      final c = await w.evacuation.add(admin, district: 'HULU LANGAT', name: 'Dewan', location: GeoPoint(2.99, 101.78),
          capacity: 50, resourcePointId: kajang.id);
      await w.evacuation.setOccupancy(admin, c.id, 10);
      await w.evacuation.setOpen(admin, c.id, false);
      final water = (await w.resources.supplyCheck(admin, kajang.id)).firstWhere((l) => l.supply.id == 'water');
      expect(water.needed, 0);
      await expectLater(w.resources.supplyCheck(coordinator, kajang.id), throwsA(isA<PermissionDeniedException>()));
      await expectLater(w.resources.addItem(admin, resourcePointId: kajang.id, name: 'x', quantity: 1, supplyId: 'nope'),
          throwsA(isA<ValidationException>()));
    });
  });

  group('RA4 Stock in, out and transfer', () {
    late StaffSession coord, field;
    setUp(() async {
      coord = await login.login('admin2', 'Admin2@123');
      field = await login.login('admin3', 'Admin3@123');
    });
    test('receive and give out, never below zero', () async {
      final i = await w.resources.addItem(field, resourcePointId: kajang.id, name: 'Selimut', quantity: 10, supplyId: 'blanket');
      expect((await w.resources.changeQuantity(field, i.id, 25)).quantity, 35);
      expect((await w.resources.changeQuantity(field, i.id, -30)).quantity, 5);
      await expectLater(w.resources.changeQuantity(field, i.id, -6), throwsA(isA<ValidationException>()));
    });
    test('transfer joins a matching line and keeps the supply', () async {
      final other = await w.resources.addPoint(coord, name: 'Stor Semenyih', location: GeoPoint(2.95, 101.84));
      final i = await w.resources.addItem(coord, resourcePointId: kajang.id, name: 'Selimut', quantity: 50, supplyId: 'blanket');
      final first = await w.resources.transfer(coord, i.id, other.id, 20);
      final again = await w.resources.transfer(coord, i.id, other.id, 10);
      expect(again.id, first.id);
      expect((again.quantity, again.supplyId), (30.0, 'blanket'));
      expect((await w.itemTable.byId(i.id))!.quantity, 20);
      await expectLater(w.resources.transfer(coord, i.id, other.id, 21), throwsA(isA<ValidationException>()));
      await expectLater(w.resources.transfer(coord, i.id, kajang.id, 1), throwsA(isA<ValidationException>()));
      // A field officer works only at their own store.
      await expectLater(w.resources.transfer(field, i.id, other.id, 1), throwsA(isA<PermissionDeniedException>()));
    });
  });

  group('RA5 Centre with room for a family', () {
    test('skips full, closed and too-small centres', () async {
      Future<EvacuationPoint> centre(String name, double lon, int cap, int occ, {bool open = true}) async {
        final c = await w.evacuation.add(admin, district: 'HULU LANGAT', name: name, location: GeoPoint(3.0, lon), capacity: cap);
        await w.evacuation.setOccupancy(admin, c.id, occ);
        return open ? c : w.evacuation.setOpen(admin, c.id, false);
      }
      await centre('Near, 3 left', 101.70, 50, 47);
      await centre('Closed', 101.71, 50, 0, open: false);
      await centre('Far, room', 101.80, 50, 10);
      final names = [for (final n in await w.evacuation.nearest(GeoPoint(3.0, 101.70), space: 5)) n.point.name];
      expect(names, ['Far, room']);
      expect((await w.evacuation.nearest(GeoPoint(3.0, 101.70))).first.point.name, 'Near, 3 left');
    });
  });

  group('RA6 Age groups add up; sanitary pads within adults and elderly', () {
    test('household profile: groups must add up to the people; pads at most adults + elderly', () async {
      final hh = HouseholdService(profileStore: InMemorySettingsStore(), progressStore: InMemorySettingsStore());
      await expectLater(hh.saveProfile(const HouseholdProfile(people: 4, adults: 2, elderly: 1)), throwsA(isA<ValidationException>()));
      await expectLater(hh.saveProfile(const HouseholdProfile(people: 4, adults: 2, children: 1, elderly: 1, padUsers: 4)),
          throwsA(isA<ValidationException>()));
      final saved = await hh.saveProfile(const HouseholdProfile(people: 4, adults: 2, children: 1, elderly: 1, padUsers: 2));
      expect(HouseholdProfile.fromMap(saved.toMap()).padUsers, 2);
      // Fewer people: adults go first, and pads come down with them.
      final fewer = saved.copyWith(people: 2).fitted();
      expect((fewer.adults, fewer.elderly, fewer.padUsers), (0, 1, 1));
      expect(saved.copyWith(adults: 0, elderly: 1).fitted().padUsers, 1);
    });
    test('headcount: groups add up to the people coming; pads within adults + elderly', () async {
      final s = PublicReportsService(LocalReportsBackend(InMemorySettingsStore()));
      expect(() => s.checkHeadcount(HeadcountDraft(total: 3, adults: 2)), throwsA(isA<ValidationException>()));
      expect(() => s.checkHeadcount(HeadcountDraft(total: 3, adults: 2, children: 1, padUsers: 3)), throwsA(isA<ValidationException>()));
      s.checkHeadcount(HeadcountDraft(total: 3, adults: 2, children: 1, padUsers: 2));
      s.checkHeadcount(HeadcountDraft(total: 3)); // groups not given (older app versions)
      final f = await s.backend.submitHeadcount(HeadcountDraft(total: 2, adults: 2, needs: {SpecialNeed.paracetamol}));
      expect(MyHeadcount.fromJson(f.toJson())!.needs, {SpecialNeed.paracetamol});
      final h = await s.backend.submitHeadcount(HeadcountDraft(total: 3, adults: 2, children: 1, padUsers: 1));
      expect(MyHeadcount.fromJson(h.toJson())!.padUsers, 1);
    });
    test('staff summary adds up the people who need pads', () async {
      final c = await w.evacuation.add(admin, district: 'HULU LANGAT', name: 'SK', location: GeoPoint(3, 101.7), capacity: 50);
      await w.headcountTable.put('a', HeadcountEntry(id: 'a', householdId: 'a', evacuationPointId: c.id, total: 4, babies: 0,
          elderly: 0, reducedMobility: 0, submittedAt: kNow, padUsers: 2));
      await w.headcountTable.put('b', HeadcountEntry(id: 'b', householdId: 'b', evacuationPointId: c.id, total: 2, babies: 0,
          elderly: 0, reducedMobility: 0, submittedAt: kNow, padUsers: 1, paracetamol: true));
      final row = (await w.headcount.summary(admin)).rows.single;
      expect((row.total, row.padUsers, row.paracetamol), (6, 3, 1));
    });
  });
}
