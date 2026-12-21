import 'package:flood_core/flood_core.dart';
import 'package:test/test.dart';
import 'helpers.dart';

Map<String, dynamic> row({double level = 16.5, double rain = 0, Map<String, dynamic> extra = const {}}) => {
      'station_code': 'A', 'level_m': level, 'level_at': '2026-11-17T02:50:00Z',
      'hourly_mm': rain, 'rain_at': '2026-11-17T02:50:00Z', ...extra,
    };

void main() {
  group('How long the river and rain have been in their state (durations.sql)', () {
    test('the time at Danger is read, and kept only at Alert or above', () {
      final r = LiveStationRepository.readingFromRow(
          row(extra: {'level_since': '2026-11-16T22:00:00Z', 'level_since_at_least': true}))!;
      final s = assess(st('A'), r);
      expect(s.level, RiskLevel.danger);
      expect(s.levelSpell!.since, DateTime.utc(2026, 11, 16, 22));
      expect(s.levelSpell!.atLeast, isTrue);
      // A Normal reading never shows a time, even if one came with it
      final low = LiveStationRepository.readingFromRow(row(level: 10.5, extra: {'level_since': '2026-11-16T22:00:00Z'}))!;
      expect(assess(st('A'), low).levelSpell, isNull);
    });

    test('raining: start and rain so far; dry: the last rain', () {
      final wet = assess(st('A'), LiveStationRepository.readingFromRow(row(rain: 4, extra: {
        'rain_since': '2026-11-17T00:00:00Z', 'rain_since_at_least': false, 'rain_spell_mm': 42.4,
        'last_rain_at': '2026-11-17T02:50:00Z',
      }))!);
      expect((wet.rainSpell!.since, wet.rainSpell!.mm, wet.rainSpell!.atLeast), (DateTime.utc(2026, 11, 17), 42.4, false));
      expect(wet.lastRainAt, isNull);
      final dry = assess(st('A'), LiveStationRepository.readingFromRow(row(extra: {
        'rain_since': '2026-11-17T00:00:00Z', 'last_rain_at': '2026-11-16T21:00:00Z',
      }))!);
      expect(dry.rainSpell, isNull);
      expect(dry.lastRainAt, DateTime.utc(2026, 11, 16, 21));
    });

    test('rows from before durations.sql have no times', () {
      final s = assess(st('A'), LiveStationRepository.readingFromRow(row(rain: 3))!);
      expect((s.levelSpell, s.rainSpell, s.lastRainAt), (null, null, null));
    });
  });
}
