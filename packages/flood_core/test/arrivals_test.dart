import 'package:flood_core/flood_core.dart';
import 'package:test/test.dart';
import 'helpers.dart';

/// Same rules as supabase/arrivals.sql.
void main() {
  late World w;
  late HeadcountService hc;
  late DateTime now;
  setUp(() async {
    w = World();
    now = kNow;
    hc = HeadcountService(entries: w.headcountTable, evacuationPoints: w.evacTable, newId: sequentialIds('hc'), clock: () => now);
    await w.evacuation.add(admin, district: kDistrict, resourcePointId: 'res-1', name: 'Dewan A', location: GeoPoint(0, 100), capacity: 200);
  });
  Future<EvacuationPoint> centre() async => (await w.evacTable.byId('evac-1'))!;
  Future<int> expected() async => (await hc.expectedByCentre())['evac-1'] ?? 0;

  group('TP112 Places held for families on the way', () {
    test('a family of 3 on the way: 0/200 becomes 3/200', () async {
      await hc.submit(householdId: 'fam-1', total: 3, evacuationPointId: 'evac-1');
      expect(await expected(), 3);
      final c = (await centre()).copyWith(expected: await expected());
      expect([c.occupancy, c.taken, c.spacesLeft], [0, 3, 197]);
    });
    test('the hold ends after 6 hours if staff have not confirmed them', () async {
      await hc.submit(householdId: 'fam-1', total: 3, evacuationPointId: 'evac-1');
      now = kNow.add(const Duration(hours: 5, minutes: 59));
      expect(await expected(), 3);
      now = kNow.add(holdPlacesFor);
      expect(await expected(), 0);
      final e = (await hc.mine('fam-1'))!;
      expect(e.isLapsed(now), isTrue);
      expect(await hc.forCentre(admin, 'evac-1'), hasLength(1)); // staff still see them, marked late
    });
    test('sending again starts the hold again', () async {
      await hc.submit(householdId: 'fam-1', total: 3, evacuationPointId: 'evac-1');
      now = kNow.add(const Duration(hours: 5));
      await hc.submit(householdId: 'fam-1', total: 4, evacuationPointId: 'evac-1');
      now = kNow.add(const Duration(hours: 10));
      expect(await expected(), 4);
    });
    test('a full centre counts held places', () async {
      await w.evacuation.setOccupancy(admin, 'evac-1', 198);
      await hc.submit(householdId: 'fam-1', total: 2, evacuationPointId: 'evac-1');
      final c = (await centre()).copyWith(expected: await expected());
      expect(c.isFull, isTrue);
    });
  });

  group('TP113 Staff confirm arrivals and departures', () {
    test('confirm arrived: held places move into occupancy (all 3 by default)', () async {
      final e = await hc.submit(householdId: 'fam-1', total: 3, evacuationPointId: 'evac-1');
      final a = await hc.confirmArrived(officer, e.id);
      expect([a.status, a.arrivedPeople], [HeadcountStatus.arrived, 3]);
      expect((await centre()).occupancy, 3);
      expect(await expected(), 0); // not counted twice
      now = kNow.add(const Duration(days: 3));
      expect((await centre()).occupancy, 3); // checked-in people do not run out
    });
    test('staff may say how many actually came, and correct it', () async {
      final e = await hc.submit(householdId: 'fam-1', total: 5, evacuationPointId: 'evac-1');
      await hc.confirmArrived(admin, e.id, people: 4);
      expect((await centre()).occupancy, 4);
      await hc.confirmArrived(admin, e.id, people: 6);
      expect((await centre()).occupancy, 6);
    });
    test('a late family can still be checked in', () async {
      final e = await hc.submit(householdId: 'fam-1', total: 2, evacuationPointId: 'evac-1');
      now = kNow.add(const Duration(hours: 9));
      await hc.confirmArrived(admin, e.id);
      expect((await centre()).occupancy, 2);
    });
    test('some leave, then the rest', () async {
      final e = await hc.submit(householdId: 'fam-1', total: 5, evacuationPointId: 'evac-1');
      await hc.confirmArrived(admin, e.id);
      final part = await hc.confirmLeft(admin, e.id, people: 2);
      expect([part.status, part.arrivedPeople], [HeadcountStatus.arrived, 3]);
      expect((await centre()).occupancy, 3);
      final rest = await hc.confirmLeft(admin, e.id);
      expect(rest.status, HeadcountStatus.left);
      expect((await centre()).occupancy, 0);
      expect(await hc.forCentre(admin, 'evac-1'), isEmpty);
    });
    test('"not coming" gives the held places back without touching occupancy', () async {
      await w.evacuation.setOccupancy(admin, 'evac-1', 10);
      final e = await hc.submit(householdId: 'fam-1', total: 3, evacuationPointId: 'evac-1');
      await hc.confirmLeft(admin, e.id);
      expect(await expected(), 0);
      expect((await centre()).occupancy, 10);
    });
    test('a family editing its count stays checked in', () async {
      final e = await hc.submit(householdId: 'fam-1', total: 3, evacuationPointId: 'evac-1');
      await hc.confirmArrived(admin, e.id);
      final again = await hc.submit(householdId: 'fam-1', total: 4, evacuationPointId: 'evac-1');
      expect([again.status, again.arrivedPeople], [HeadcountStatus.arrived, 3]);
      expect(await expected(), 0);
    });
    test('refused: too many, more than are there, over capacity, already left', () async {
      final e = await hc.submit(householdId: 'fam-1', total: 3, evacuationPointId: 'evac-1');
      await expectLater(hc.confirmArrived(admin, e.id, people: 0), throwsA(isA<ValidationException>()));
      await w.evacuation.setOccupancy(admin, 'evac-1', 199);
      await expectLater(hc.confirmArrived(admin, e.id), throwsA(isA<ConflictException>()));
      await w.evacuation.setOccupancy(admin, 'evac-1', 0);
      await hc.confirmArrived(admin, e.id);
      await expectLater(hc.confirmLeft(admin, e.id, people: 4), throwsA(isA<ValidationException>()));
      await hc.confirmLeft(admin, e.id);
      await expectLater(hc.confirmLeft(admin, e.id), throwsA(isA<ConflictException>()));
      await expectLater(hc.confirmArrived(admin, e.id), throwsA(isA<ConflictException>()));
    });
    test('only staff, and only for their own area', () async {
      final e = await hc.submit(householdId: 'fam-1', total: 3, evacuationPointId: 'evac-1');
      await expectLater(hc.confirmArrived(null, e.id), throwsA(isA<NotSignedInException>()));
      await w.evacuation.add(admin, district: kDistrict, name: 'Elsewhere', location: GeoPoint(0, 101), capacity: 50);
      final other = await hc.submit(householdId: 'fam-2', total: 2, evacuationPointId: 'evac-2');
      await expectLater(hc.confirmArrived(officer, other.id), throwsA(isA<PermissionDeniedException>()));
    });
    test('supplies are planned for everyone registered; checked-in shown too', () async {
      final a = await hc.submit(householdId: 'fam-1', total: 5, evacuationPointId: 'evac-1');
      await hc.confirmArrived(admin, a.id, people: 4); // registered 5, 4 came: plan 5
      final b = await hc.submit(householdId: 'fam-2', total: 3, evacuationPointId: 'evac-1');
      final c = await hc.submit(householdId: 'fam-3', total: 2, evacuationPointId: 'evac-1');
      await hc.confirmArrived(admin, c.id, people: 6); // more came than registered: plan 6
      var g = (await hc.summary(admin)).grandTotal;
      expect([g.total, g.checkedIn], [14, 10]);
      now = kNow.add(holdPlacesFor); // fam-2 is late: still planned for
      g = (await hc.summary(admin)).grandTotal;
      expect([g.total, g.checkedIn], [14, 10]);
      await hc.confirmLeft(admin, b.id); // staff: not coming
      g = (await hc.summary(admin)).grandTotal;
      expect([g.total, g.checkedIn], [11, 10]);
    });
    test('a late family stops counting for supplies after 30 days', () async {
      await hc.submit(householdId: 'fam-1', total: 3, evacuationPointId: 'evac-1');
      now = kNow.add(keepForSupplies);
      expect((await hc.summary(admin)).grandTotal.total, 0);
    });
  });
}
