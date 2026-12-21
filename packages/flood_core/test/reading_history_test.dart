// TP117: which station's past readings explain each forecast reason.
import 'dart:convert';
import 'dart:io';

import 'package:flood_core/flood_core.dart';
import 'package:test/test.dart';

void main() {
  group('TP117 Forecast reason detail', () {
    test('each model input points at the right readings', () {
      expect(factorSource('level_change_3h'), FactorSource.river);
      expect(factorSource('level_above_normal'), FactorSource.river);
      expect(factorSource('same_time_12h_ago'), FactorSource.river);
      expect(factorSource(ForecastService.tideFeature), FactorSource.river);
      expect(factorSource('rain_response'), FactorSource.river, reason: 'how the river reacts, not rain itself');
      expect(factorSource('rain_sum_3h'), FactorSource.rain);
      expect(factorSource('wet_hours_24h'), FactorSource.rain);
      expect(factorSource('api_7d'), FactorSource.rain);
      expect(factorSource('up_level_change_1h'), FactorSource.upstreamRiver);
      expect(factorSource('up_rain_sum_6h'), FactorSource.upstreamRain);
      expect(factorSource('near_rain_mean_3h'), FactorSource.nearbyRain);
      expect(factorSource('fc_rain_next_3h'), FactorSource.weather);
      expect(factorSource('met_rain_class_day1'), FactorSource.weather);
    });

    test('upstream readings use the upstream stations; nearby and forecast use none', () {
      expect(factorStations(FactorSource.river, 'X'), ['X']);
      expect(factorStations(FactorSource.upstreamRiver, 'BKLG0002L'), ['BPTL0004L', 'BPTL0061L']);
      expect(factorStations(FactorSource.upstreamRain, 'NOPE'), isEmpty);
      expect(factorStations(FactorSource.weather, 'X'), isEmpty);
    });

    test('upstream list matches the live and practice station files', () {
      final s = [
        for (final f in ['../../ml/stations_training.json', '../../ml/stations.json']) ...jsonDecode(File(f).readAsStringSync()) as List,
      ];
      final fromFile = {
        for (final x in s.cast<Map<String, dynamic>>())
          if ((x['upstream'] as List?)?.isNotEmpty ?? false) x['id'] as String: [...(x['upstream'] as List).cast<String>()],
      };
      expect(upstreamStations, fromFile);
    });

    test('bad rows are skipped', () {
      final p = LiveReadingHistory.pointsFromRows([
        {'observed_at': '2026-11-17T01:00:00Z', 'level_m': 2.5},
        {'observed_at': 'bad', 'level_m': 2.6},
        {'observed_at': '2026-11-17T01:15:00Z', 'level_m': null},
        {'observed_at': '2026-11-17T01:30:00Z', 'level_m': 2.7},
      ], 'level_m');
      expect([for (final x in p) x.value], [2.5, 2.7]);
      expect(p.first.time, DateTime.utc(2026, 11, 17, 1));
    });
  });
}
