import 'dart:convert';

import 'package:flood_core/flood_core.dart';
import 'package:test/test.dart';
import 'helpers.dart';

/// RS1-RS4: long rain spells at Danger (leave now when more rain is coming).
void main() {
  final now = DateTime.utc(2026, 11, 30, 12);
  Map<DateTime, double> hours(int count, double mm, {int startAgo = 1, int every = 1}) => {
        for (var i = 0; i < count; i += every) now.subtract(Duration(hours: startAgo + i)): mm,
      };

  group('RS1 Rain spells', () {
    test('heavy pour for half a day: 20 mm in 12 h, rain in 9+ hours', () {
      final s = detectRainSpell(hours(10, 2.5), now)!;
      expect((s.kind, s.mm, s.wetHours), (RainSpellKind.heavyHalfDay, 25.0, 10));
      expect(detectRainSpell(hours(8, 3), now)?.kind, isNot(RainSpellKind.heavyHalfDay), reason: 'only 8 wet hours');
    });
    test('steady rain for a day: 10 mm in 24 h, rain in 18+ hours', () {
      final s = detectRainSpell(hours(20, 0.6), now)!;
      expect((s.kind, s.wetHours), (RainSpellKind.steadyDay, 20));
      expect(detectRainSpell(hours(17, 0.8), now), isNull, reason: '17 wet hours, other days dry');
    });
    test('light rain for days: 1 mm in each of the last three days', () {
      final light = {...hours(2, 0.6), ...hours(2, 0.6, startAgo: 30), ...hours(2, 0.6, startAgo: 60)};
      expect(detectRainSpell(light, now)?.kind, RainSpellKind.severalDays);
      final gap = {...hours(2, 0.6), ...hours(2, 0.6, startAgo: 60)};
      expect(detectRainSpell(gap, now), isNull, reason: 'a dry day in between');
    });
    test('no data or no rain: nothing', () {
      expect(detectRainSpell({}, now), isNull);
      expect(detectRainSpell(hours(72, 0), now), isNull);
    });
  });

  group('RS2 More rain expected', () {
    RainOutlook o({double? next3h, double? day1, MetRainClass? met, MetWarningLevel warning = MetWarningLevel.none}) =>
        RainOutlook(stationId: 'X', next3hMm: next3h, warning: warning, days: [DayRain(day: 1, mm: day1, met: met)]);
    test('warning, rain soon, rain tomorrow or MET rain: yes', () {
      expect(moreRainExpected(o(warning: MetWarningLevel.waspada)), isTrue);
      expect(moreRainExpected(o(next3h: 2)), isTrue);
      expect(moreRainExpected(o(day1: 5)), isTrue);
      expect(moreRainExpected(o(met: MetRainClass.somePlaces)), isTrue);
    });
    test('dry forecast or no outlook: no', () {
      expect(moreRainExpected(o(day1: 0.2, met: MetRainClass.none, next3h: 0)), isFalse);
      expect(moreRainExpected(null), isFalse);
    });
  });

  group('RS3 Rain history from Supabase', () {
    test('asks jps_rainfall for the last 72 h; one value per clock hour (the latest)', () async {
      final http = FakeHttp()
        ..reply('/rest/v1/jps_rainfall', 200, jsonEncode([
          {'observed_at': '2026-11-30T10:15:00Z', 'hourly_mm': 1.0},
          {'observed_at': '2026-11-30T10:45:00Z', 'hourly_mm': 3.0},
          {'observed_at': '2026-11-30T11:00:00Z', 'hourly_mm': 2.0},
          {'observed_at': 'bad', 'hourly_mm': 9.0},
          {'observed_at': '2026-11-30T11:15:00Z', 'hourly_mm': null},
        ]));
      final src = LiveRainHistorySource(http.api(signedIn: false), clock: () => now);
      final h = await src.hourly('BKLG0002L');
      expect(h, {DateTime.utc(2026, 11, 30, 10): 3.0, DateTime.utc(2026, 11, 30, 11): 2.0});
      final q = http.calls.single.uri.queryParameters;
      expect(q['station_code'], 'eq.BKLG0002L');
      expect(q['observed_at'], 'gte.2026-11-27T12:00:00.000Z');
    });
  });
}
