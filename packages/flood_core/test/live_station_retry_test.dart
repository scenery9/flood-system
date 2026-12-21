import 'dart:convert';

import 'package:flood_core/flood_core.dart';
import 'package:test/test.dart';
import 'helpers.dart';

void main() {
  const timeout = '{"code":"57014","message":"canceling statement due to statement timeout"}';
  final row = jsonEncode([
    {'station_code': 'BKLG0002L', 'name': 'Taman Sri Muda', 'lat': 3.04, 'lon': 101.53, 'level_m': 0.9, 'level_at': '2026-11-17T02:45:00Z'},
  ]);

  test('the saved snapshot is used when it exists', () async {
    final http = FakeHttp()..reply('/rest/v1/jps_latest_snapshot', 200, row);
    final repo = LiveStationRepository(http.api(signedIn: false), clock: fixedClock);
    expect((await repo.getStations()).single.id, 'BKLG0002L');
    expect(http.calls.any((c) => c.uri.path == '/rest/v1/jps_latest'), isFalse);
  });

  // FakeHttp answers 404 for the snapshot below, as before latest_snapshot.sql is run
  test('a statement timeout on the first try is retried once', () async {
    final http = FakeHttp()
      ..reply('/rest/v1/jps_latest', 500, timeout)
      ..reply('/rest/v1/jps_latest', 200, row);
    final repo = LiveStationRepository(http.api(signedIn: false), clock: fixedClock);
    expect((await repo.getStations()).single.id, 'BKLG0002L');
    expect(http.calls.where((c) => c.uri.path == '/rest/v1/jps_latest'), hasLength(2));
  });

  test('two timeouts in a row still fail, so the app can say so', () async {
    final http = FakeHttp()..reply('/rest/v1/jps_latest', 500, timeout);
    final repo = LiveStationRepository(http.api(signedIn: false), clock: fixedClock);
    await expectLater(repo.getStations(), throwsA(isA<SupabaseException>()));
  });

  test('other errors are not retried', () async {
    final http = FakeHttp()
      ..reply('/rest/v1/jps_latest_snapshot', 401, '{"message":"no"}')
      ..reply('/rest/v1/jps_latest', 401, '{"message":"no"}');
    final repo = LiveStationRepository(http.api(signedIn: false), clock: fixedClock);
    await expectLater(repo.getStations(), throwsA(isA<SupabaseException>()));
    expect(http.calls.where((c) => c.uri.path.startsWith('/rest/v1/jps_latest')), hasLength(1));
  });
}
