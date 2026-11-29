import 'package:flood_app/screens/home/rain_outlook_section.dart';
import 'package:flood_core/flood_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('why-at-risk card: top 3, one per kind, heaviest rain day first, the rest kept in order', () {
    const all = [
      RiskReason('river_level', 'River at 1.30 m'),
      RiskReason('forecast_next_3h', 'Open-Meteo: 2 mm in the next 3 hours'),
      RiskReason('forecast_day1', 'Open-Meteo: 12 mm for the next 24 hours'),
      RiskReason('met_day1', 'MET Malaysia: Ribut petir'),
      RiskReason('forecast_day3', 'Open-Meteo: 15 mm for 48-72 hours'),
      RiskReason('sources_disagree_day3', 'The two forecasts disagree'),
    ];
    final (main, rest) = mainReasons(all);
    expect(main.map((r) => r.factor), ['river_level', 'forecast_day3', 'forecast_next_3h']);
    expect(rest.map((r) => r.factor), ['forecast_day1', 'met_day1', 'sources_disagree_day3']);
  });

  test('an official warning and a raised outlook come before the river', () {
    final (main, _) = mainReasons(const [
      RiskReason('river_level', 'x'),
      RiskReason('outlook', 'x'),
      RiskReason('met_warning', 'x'),
    ]);
    expect(main.map((r) => r.factor), ['met_warning', 'outlook', 'river_level']);
  });
}
