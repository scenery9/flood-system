// A river with no recent JPS reading uses the forecast of a named river nearby.
import 'dart:convert';

import 'package:flood_app/app/sample_data.dart';
import 'package:flood_app/screens/home/forecast_why_screen.dart';
import 'package:flood_app/screens/home/home_screen.dart';
import 'package:flood_app/screens/home/station_detail_screen.dart';
import 'package:flood_app/widgets/read_aloud_button.dart';
import 'package:flood_core/flood_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

class _Repo implements StationRepository {
  _Repo({this.neighbour = true, this.quietFor = const Duration(hours: 4)});
  final Duration quietFor;
  final bool neighbour;
  final _sample = SampleStationRepository();
  static final _t = Thresholds(normal: 1.0, alert: 3.0, warning: 4.0, danger: 5.0);

  @override
  Future<List<Station>> getStations() async => [
        ...await _sample.getStations(),
        Station(id: 'QUIET', name: 'Batu Hampar', district: 'MELAKA TENGAH', state: 'Melaka', location: GeoPoint(2.22689, 102.261), thresholds: _t),
        if (neighbour)
          Station(id: 'NEAR', name: 'Sg. Putat', district: 'MELAKA TENGAH', state: 'Melaka', location: GeoPoint(2.25697, 102.272), thresholds: _t),
      ];

  @override
  Future<Map<String, StationReading>> getLatestReadings() async {
    final now = DateTime.now();
    return {
      ...await _sample.getLatestReadings(),
      'QUIET': StationReading.fromRaw(stationId: 'QUIET', time: now.subtract(quietFor), riverLevel: 1.5),
      if (neighbour) 'NEAR': StationReading.fromRaw(stationId: 'NEAR', time: now, riverLevel: 5.2),
    };
  }
}

class _Forecasts implements ForecastSource {
  _Forecasts({this.covered});
  final List<String>? covered;
  static const _leftOut = {'QUIET': 'stuck_sensor'};
  @override
  Future<String> fetch() async {
    final now = DateTime.now().toUtc().toIso8601String();
    return jsonEncode({
      'schema': 1, 'generated_at': now, 'horizon_hours': 3, 'model': {'name': 'test'}, 'is_practice_data': false, 'covered': ?covered, 'not_covered': _leftOut,
      'stations': [
        {'station_id': 'NEAR', 'based_on': now, 'current_level_m': 5.2, 'predicted_level_m': 5.3, 'low_m': 5.1, 'high_m': 5.5, 'factors': <Object>[]},
      ],
    });
  }
}

class _Broken implements ForecastSource {
  _Broken([this.body]);
  final String? body;
  @override
  Future<String> fetch() async => body ?? (throw StateError('no internet'));
}

String _empty(Duration when) => jsonEncode({
      'schema': 1, 'generated_at': DateTime.now().add(when).toUtc().toIso8601String(), 'horizon_hours': 3, 'model': {'name': 'test'}, 'is_practice_data': false, 'stations': <Object>[],
    });

void main() {
  const wait = 'JPS has yet to update its latest readings.';
  Finder inForecast(Finder f) => find.descendant(of: find.byType(ForecastCard), matching: f);

  testWidgets('Station page names the river, says why, and Why opens that river', (tester) async {
    final app = TestApp(followed: const ['QUIET'], repository: _Repo(), forecastSource: _Forecasts());
    await app.start(tester);
    expect(app.controller.forecastFor('QUIET'), isNull);
    Navigator.of(tester.element(find.byType(HomeScreen)))
        .push(MaterialPageRoute<void>(builder: (_) => const StationDetailScreen(stationId: 'QUIET')));
    await tester.pumpAndSettle();
    await reveal(tester, find.byKey(const ValueKey('no-forecast')));
    expect(find.text(wait), findsWidgets);
    expect(find.textContaining('Sg. Putat (3.6\u00A0km) is at the JPS Danger level now'), findsWidgets);
    await tapIt(tester, find.text('Why does the AI say this?').last);
    expect(tester.widget<ForecastWhyScreen>(find.byType(ForecastWhyScreen)).stationId, 'NEAR');
  });

  testWidgets('Home with readings but no forecast: names the nearby river, and both buttons use it', (tester) async {
    await TestApp(followed: const ['QUIET'], repository: _Repo(quietFor: const Duration(minutes: 10)), forecastSource: _Forecasts()).start(tester);
    await reveal(tester, find.byType(ForecastCard));
    expect(inForecast(find.text(wait)), findsOneWidget);
    expect(inForecast(find.textContaining('Sg. Putat (3.6\u00A0km) is at the JPS Danger level now')), findsOneWidget);
    expect(tester.widget<ReadAloudButton>(inForecast(find.byType(ReadAloudButton))).id, 'forecast-NEAR');
    expect(inForecast(find.byType(ReadAloudButton)), findsOneWidget);
    await tapIt(tester, inForecast(find.text('Why does the AI say this?')));
    expect(tester.widget<ForecastWhyScreen>(find.byType(ForecastWhyScreen)).stationId, 'NEAR');
  });

  testWidgets('No river nearby: Home says JPS has not updated, with no dead buttons', (tester) async {
    await TestApp(followed: const ['QUIET'], repository: _Repo(neighbour: false)).start(tester);
    await reveal(tester, find.byKey(const ValueKey('no-forecast')));
    expect(inForecast(find.text(wait)), findsOneWidget);
    expect(inForecast(find.byType(ReadAloudButton)), findsNothing);
  });

  testWidgets('A station outside the AI list: badge on Home, badge and reason on its page', (tester) async {
    await TestApp(followed: const ['QUIET'], repository: _Repo(quietFor: const Duration(minutes: 10)), forecastSource: _Forecasts(covered: ['NEAR'])).start(tester);
    await reveal(tester, find.byKey(const ValueKey('no-forecast')));
    expect(inForecast(find.text('No AI forecast here')), findsOneWidget);
    expect(inForecast(find.byKey(const ValueKey('no-ai-reason'))), findsNothing);
    expect(inForecast(find.text(wait)), findsNothing);
    Navigator.of(tester.element(find.byType(HomeScreen)))
        .push(MaterialPageRoute<void>(builder: (_) => const StationDetailScreen(stationId: 'QUIET')));
    await tester.pumpAndSettle();
    await reveal(tester, find.byKey(const ValueKey('no-ai-reason')));
    expect(find.text('The river sensor looks stuck.'), findsOneWidget);
  });

  testWidgets('A station outside the AI list with no recent reading gets no badge', (tester) async {
    await TestApp(followed: const ['QUIET'], repository: _Repo(neighbour: false), forecastSource: _Forecasts(covered: ['NEAR'])).start(tester);
    await reveal(tester, find.byKey(const ValueKey('no-forecast')));
    expect(inForecast(find.text(wait)), findsOneWidget);
    expect(find.byKey(const ValueKey('no-ai-badge')), findsNothing);
  });

  for (final (name, source, action) in [
    ('no internet', _Broken(), 'Please check your internet, then pull down to reload.'),
    ('damaged file', _Broken('x'), 'Please wait a while for the next one.'),
    ('old file', _Broken(_empty(const Duration(hours: -4))), 'Please wait a while for the next one.'),
    ('phone clock behind', _Broken(_empty(const Duration(hours: 1))), "Please check your phone's date and time."),
  ]) {
    testWidgets('Failed forecast, $name: the action fits', (tester) async {
      final text = 'We could not get the AI forecast. $action';
      await TestApp(followed: const ['JHR-BULOH'], forecastSource: source).start(tester);
      await reveal(tester, find.byKey(const ValueKey('no-forecast')));
      expect(inForecast(find.text(text)), findsOneWidget);
    });
    testWidgets('Practice forecast in place, $name: Home says why', (tester) async {
      late final TestApp app;
      app = TestApp(followed: const ['JHR-BULOH'], forecastSource: FallbackForecastSource(source, PracticeForecastSource(() => app.controller.statuses)));
      await app.start(tester);
      await reveal(tester, find.byKey(const ValueKey('forecast-failed')));
      expect(inForecast(find.text('We could not get the AI forecast. $action')), findsOneWidget);
    });
  }
}
