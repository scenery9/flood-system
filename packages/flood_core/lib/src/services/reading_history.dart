import '../data/supabase_api.dart';
import 'forecast_service.dart';

/// Upstream stations the AI averages for "upstream" readings, from ml/stations_training.json (live) and ml/stations.json (practice). A test keeps them in step.
const Map<String, List<String>> upstreamStations = {
  'BKLG0002L': ['BPTL0004L', 'BPTL0061L'],
  'JHR-AWAT': ['JHR-BULOH'],
};

/// Which station's readings a forecast reason comes from, so its detail page can show them.
enum FactorSource {
  /// River readings at the forecast station
  river,

  /// Rain readings at the forecast station
  rain,
  upstreamRiver,
  upstreamRain,

  /// Rain gauges within 15 km, no single station
  nearbyRain,

  /// MET Malaysia or Open-Meteo forecast, not a reading
  weather,
}

FactorSource factorSource(String feature) {
  if (ForecastService.isWeatherForecastInput(feature)) return FactorSource.weather;
  if (feature.startsWith('near_rain')) return FactorSource.nearbyRain;
  final rainy = feature.contains('rain') || feature.contains('wet') || feature == 'api_7d';
  if (feature.startsWith('up_')) return rainy ? FactorSource.upstreamRain : FactorSource.upstreamRiver;
  // "rain_response" is how this river reacts to rain, so it is a river reading
  return rainy && feature != 'rain_response' ? FactorSource.rain : FactorSource.river;
}

/// Station ids whose past readings explain [source] for [stationId]; empty when no single station does
List<String> factorStations(FactorSource source, String stationId) => switch (source) {
      FactorSource.river || FactorSource.rain => [stationId],
      FactorSource.upstreamRiver || FactorSource.upstreamRain => upstreamStations[stationId] ?? const [],
      FactorSource.nearbyRain || FactorSource.weather => const [],
    };

class HistoryPoint {
  const HistoryPoint(this.time, this.value);
  final DateTime time;
  final double value;
}

/// Recent raw readings for a detail chart.
abstract class ReadingHistorySource {
  Future<List<HistoryPoint>> river(String stationId, {int hours = 3});

  /// Rolling 60-minute rain totals in mm
  Future<List<HistoryPoint>> rain(String stationId, {int hours = 3});
}

class LiveReadingHistory implements ReadingHistorySource {
  LiveReadingHistory(this.api, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;
  final SupabaseApi api;
  final DateTime Function() _clock;

  Future<List<HistoryPoint>> _load(String table, String column, String id, int hours) async {
    final since = _clock().toUtc().subtract(Duration(hours: hours));
    final rows = await api.select(table, {
      'select': 'observed_at,$column',
      'station_code': 'eq.$id',
      'observed_at': 'gte.${since.toIso8601String()}',
      'order': 'observed_at',
    });
    return pointsFromRows(rows, column);
  }

  /// Skips rows with a bad time or value
  static List<HistoryPoint> pointsFromRows(List<Map<String, dynamic>> rows, String column) => [
        for (final r in rows)
          if ((DateTime.tryParse('${r['observed_at'] ?? ''}'), r[column]) case (final DateTime t, final num v) when v.isFinite)
            HistoryPoint(t.toUtc(), v.toDouble()),
      ];

  @override
  Future<List<HistoryPoint>> river(String stationId, {int hours = 3}) => _load('jps_river_levels', 'level_m', stationId, hours);

  @override
  Future<List<HistoryPoint>> rain(String stationId, {int hours = 3}) => _load('jps_rainfall', 'hourly_mm', stationId, hours);
}
