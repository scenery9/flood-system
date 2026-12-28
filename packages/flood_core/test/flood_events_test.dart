import 'package:flood_core/flood_core.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  test('FE1 a jkr_flood_event row reads into a flood event with its rivers', () {
    final e = FloodEvent.fromRow({
      'spot_id': 10637,
      'occurred_at': '2026-11-25T01:00:00+00:00',
      'lat': 2.814308,
      'lon': 101.65328,
      'district': 'Kuala Langat',
      'route_name': 'JALAN 2 RTB',
      'max_depth_m': 0.1,
      'reports': 2,
      'situation': 'Water Receding',
      'rivers_fell_at': '2026-11-27T00:00:00+00:00',
      'settled_at': null,
      'settled_reason': null,
      'rivers': [
        {'station_code': 'A', 'distance_km': 1.2, 'alert_m': 3, 'warning_m': 4, 'danger_m': 5, 'peak_m': 4.5, 'latest_m': 2.1},
        {'station_code': 'B', 'distance_km': 3.0, 'alert_m': 3, 'warning_m': 4, 'danger_m': 5, 'peak_m': 5.2},
      ],
    });
    expect(e.ongoing, isTrue);
    expect(e.reports, 2);
    expect(e.settlesBy, DateTime.utc(2026, 12, 5));
    expect(e.rivers.first.peakLevel, RiskLevel.warning);
    expect(e.rivers.first.latestLevel, RiskLevel.normal);
    expect(e.peakLevel, RiskLevel.danger, reason: 'the highest of the nearby rivers');
  });

  test('FE2 a settled row keeps its reason; missing values stay null', () {
    final e = FloodEvent.fromRow({
      'spot_id': 1,
      'occurred_at': '2026-11-01T00:00:00Z',
      'settled_at': '2026-11-09T00:00:00Z',
      'settled_reason': 'jkr_removed',
      'rivers': [
        {'station_code': 'C'}
      ],
    });
    expect(e.ongoing, isFalse);
    expect(e.settledReason, SettledReason.jkrRemoved);
    expect(e.location, isNull);
    expect(e.rivers.single.peakLevel, isNull, reason: 'no lines known');
    expect(e.peakLevel, isNull);
  });

  test('FE3 the practice source has one ongoing and one settled flood', () async {
    final list = await SampleFloodEventSource().events();
    expect(list.where((e) => e.ongoing), hasLength(1));
    expect(list.where((e) => !e.ongoing), hasLength(1));
  });

  test('FE4 the last check time is the newest logger run, or null when it never ran', () async {
    final http = FakeHttp()
      ..reply('/rest/v1/jkr_run', 200, '[{"ran_at": "2026-12-28T12:17:13+00:00"}]')
      ..reply('/rest/v1/jkr_run', 200, '[]');
    final source = LiveFloodEventSource(http.api(signedIn: false));
    expect(await source.lastChecked(), DateTime.utc(2026, 12, 28, 12, 17, 13));
    expect(http.calls.single.uri.queryParameters['order'], 'ran_at.desc');
    expect(await source.lastChecked(), isNull);
  });
}
