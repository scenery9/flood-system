// How long the river has been at its level and how long it has rained, on Home and the station page.
import 'package:flood_app/screens/home/home_screen.dart';
import 'package:flood_core/flood_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

/// One river gauge at Danger for 5 hours, with rain for the last 3 hours.
class SpellRepository implements StationRepository {
  SpellRepository({this.raining = true});
  final bool raining;
  final _sample = SampleStationRepository();
  static final _at = GeoPoint(2.25697, 102.272);

  @override
  Future<List<Station>> getStations() async => [
        ...await _sample.getStations(),
        Station(id: 'SPELL', name: 'Sg. Ujian', district: 'MELAKA TENGAH', state: 'Melaka',
            location: _at, thresholds: Thresholds(normal: 1.0, alert: 3.0, warning: 4.0, danger: 5.0)),
      ];

  @override
  Future<Map<String, StationReading>> getLatestReadings() async {
    final now = DateTime.now().subtract(const Duration(minutes: 5));
    final start = DateTime.now().toUtc();
    return {
      ...await _sample.getLatestReadings(),
      'SPELL': StationReading.fromRaw(
        stationId: 'SPELL', time: now, riverLevel: 5.4, rainfall: raining ? 6 : 0,
        levelSpell: Spell(since: start.subtract(const Duration(hours: 5, minutes: 10))),
        rainSpell: Spell(since: start.subtract(const Duration(hours: 3, minutes: 5)), mm: 42.4),
        lastRainAt: start.subtract(const Duration(hours: 6, minutes: 2)),
      ),
    };
  }
}

void main() {
  Finder inCard(String text) => find.descendant(of: find.byType(AreaCard), matching: find.textContaining(text));

  testWidgets('Home shows how long the river is at Danger and how long it has rained', (tester) async {
    await TestApp(followed: const ['SPELL'], repository: SpellRepository()).start(tester);
    expect(inCard('Danger for 5 hours'), findsOneWidget);
    expect(inCard('Raining for 3 hours, about 42 mm'), findsOneWidget);
  });

  testWidgets('when dry, Home says how long since the last rain', (tester) async {
    await TestApp(followed: const ['SPELL'], repository: SpellRepository(raining: false)).start(tester);
    expect(inCard('No rain for 6 hours'), findsOneWidget);
    expect(inCard('Raining for'), findsNothing);
  });
}
