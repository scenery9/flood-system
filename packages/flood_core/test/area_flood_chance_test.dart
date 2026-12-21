import 'dart:convert';

import 'package:flood_core/flood_core.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  // Danger rows per fill band: [n, k, n_fall, k_fall, n_steady, k_steady, n_rise, k_rise].
  String json({Map<String, Object>? byStation}) => jsonEncode({
        'fill_edges': [0, 0.25, 0.5, 0.75, 1],
        'trend_m': 0.05,
        'min_hours': 30,
        'from': '2026-11-17',
        'to': '2026-11-27',
        'levels': {
          'danger': [
            [100, 2, 30, 0, 40, 1, 30, 1],
            [100, 4, 30, 0, 40, 1, 30, 3], // band 1: 4%, rising 10%
            [100, 10, 0, 0, 0, 0, 0, 0],
            [100, 20, 0, 0, 0, 0, 0, 0],
            [100, 50, 0, 0, 0, 0, 0, 0],
          ]
        },
        'by_station': byStation ?? {},
      });
  // th(): Normal 10, Danger 16, so 11 m is 1/6 of the way (band 1) and 15 m is 5/6 (band 4).
  final here = GeoPoint(3.000, 101.500);
  StationStatus river(String id, GeoPoint? loc, double level) => assess(st(id, loc: loc), rd(id, river: level));

  group('TP106 Flood chance from past readings', () {
    test('all stations: by fill band, then by trend when the 3-hour change is known', () {
      final t = FloodHistoryTable.fromJson(json());
      final s = river('A', here, 11);
      expect(t.dangerChance(s)!.chance, 0.04);
      expect(t.dangerChance(s, change3hM: 0.2)!.chance, 0.1);
      expect(t.dangerChance(s)!.ownHistory, isFalse);
      expect(t.dangerChance(river('A', here, 16.2))!.atDanger, isTrue);
    });

    test("a station's own history wins when it has enough hours; too few falls back", () {
      final rows = List.generate(5, (_) => [0, 0, 0, 0, 0, 0, 0, 0]);
      rows[1] = [40, 8, 0, 0, 0, 0, 0, 0]; // tidal river: 20% from band 1
      rows[4] = [10, 9, 0, 0, 0, 0, 0, 0]; // only 10 hours: not enough
      final t = FloodHistoryTable.fromJson(json(byStation: {'TIDE': {'danger': rows}}));
      final own = t.dangerChance(river('TIDE', here, 11))!;
      expect((own.chance, own.ownHistory, own.hours), (0.2, true, 40));
      expect(t.dangerChance(river('TIDE', here, 15))!.chance, 0.5); // all stations' band 4
    });

    test('area: the most likely river within 10 km is shown; far, stale or levelless gauges are not', () {
      final t = FloodHistoryTable.fromJson(json());
      final area = assess(st('RAIN', loc: here, thresholds: false), rd('RAIN', rain: 30));
      final calm = river('CALM', GeoPoint(3.020, 101.500), 11); // ~2.2 km, 4%
      final high = river('HIGH', GeoPoint(3.040, 101.500), 15); // ~4.4 km, 50%
      final far = river('FAR', GeoPoint(3.200, 101.500), 16.5); // ~22 km, at Danger
      final old = assess(st('OLD', loc: here), rd('OLD', river: 16.5, minAgo: 600));
      final a = areaFloodChance(area, [area, calm, high, far, old], t, heavyRainNow: true)!;
      expect(a.rivers.map((r) => r.gauge.station.id), ['HIGH', 'CALM']);
      expect(a.top.chance, 0.5);
      expect(a.top.distanceKm, closeTo(4.4, 0.1));
      // the nearest river is shown first, the riskier one under it
      expect(a.nearest.gauge.station.id, 'CALM');
      expect(a.higher!.gauge.station.id, 'HIGH');
      expect(a.heavyRainNow, isTrue);
      expect(areaFloodChance(area, [area, far], t), isNull);
    });

    test('a river already at Danger comes first', () {
      final t = FloodHistoryTable.fromJson(json());
      final a = areaFloodChance(river('A', here, 15), [river('B', GeoPoint(3.02, 101.5), 16.3)], t)!;
      expect(a.top.gauge.station.id, 'B');
      expect(a.top.atDanger, isTrue);
      expect(a.nearest.gauge.station.id, 'A'); // the area's own river
      expect(a.higher!.gauge.station.id, 'B');
      // no riskier river: nothing extra
      final calm = areaFloodChance(river('A', here, 16.3), [river('B', GeoPoint(3.02, 101.5), 11)], t)!;
      expect((calm.nearest.gauge.station.id, calm.higher), ('A', null));
    });

    test('main alert: the AI 3-hour Danger chance is used when there is one; a river at Danger is never hidden', () {
      final t = FloodHistoryTable.fromJson(json());
      final a = river('A', here, 11);
      final b = river('B', GeoPoint(3.02, 101.5), 16.3); // at Danger, no AI chance
      final c = river('C', GeoPoint(3.04, 101.5), 15); // no AI chance, not at Danger: left out
      RiverDangerChance? ai(StationStatus s) => s.station.id == 'A' ? RiverDangerChance(gauge: s, chance: 0.6, hoursAhead: 3, fromModel: true) : null;
      final m = areaFloodChance(a, [a, b, c], t, modelChance: ai)!;
      expect(m.rivers.map((r) => r.gauge.station.id).toSet(), {'A', 'B'});
      expect((m.nearest.chance, m.nearest.hoursAhead, m.nearest.fromModel), (0.6, 3, true));
      expect(m.top.atDanger, isTrue);
      // no AI chance anywhere: the 24-hour chance from past readings
      final h = areaFloodChance(a, [a, c], t, modelChance: (_) => null)!;
      expect((h.nearest.hoursAhead, h.nearest.fromModel), (24, false));
      // 24-hour view hidden (no table) and no AI chance: a river at Danger still shows, calm ones do not
      final d = areaFloodChance(a, [a, b, c], null, modelChance: (_) => null)!;
      expect(d.rivers.map((r) => r.gauge.station.id), ['B']);
      expect(d.top.atDanger, isTrue);
      expect(areaFloodChance(a, [a, c], null, modelChance: (_) => null), isNull);
    });

    test('percent text', () {
      expect([percentText(0.004), percentText(0.04), percentText(0.995)], ['<1%', '4%', '>99%']);
    });
  });
}
