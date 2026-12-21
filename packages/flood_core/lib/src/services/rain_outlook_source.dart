import '../data/supabase_api.dart';
import '../models/rain_outlook.dart';
import '../models/station_status.dart';
import '../risk/joint_risk.dart';

abstract class RainOutlookSource {
  Future<Map<String, RainOutlook>> load();
}

class LiveRainOutlookSource implements RainOutlookSource {
  LiveRainOutlookSource(this.api);
  final SupabaseApi api;

  @override
  Future<Map<String, RainOutlook>> load() async {
    final rows = await api.select('weather_outlook', {'select': '*'});
    return {
      for (final r in rows)
        if ('${r['station_code'] ?? ''}'.isNotEmpty)
          '${r['station_code']}': RainOutlook.fromJson('${r['station_code']}', r),
    };
  }
}

class FixedRainOutlookSource implements RainOutlookSource {
  FixedRainOutlookSource(this.outlooks);
  final Map<String, RainOutlook> outlooks;

  @override
  Future<Map<String, RainOutlook>> load() async => outlooks;
}

/// Never throws. Without an outlook every station keeps its measured level.
class JointRiskService {
  JointRiskService(this.source, {this.calculator = const JointRiskCalculator()});
  final RainOutlookSource source;
  final JointRiskCalculator calculator;

  Future<Map<String, JointAssessment>> assessAll(List<StationStatus> statuses) async {
    Map<String, RainOutlook> outlooks;
    try {
      outlooks = await source.load();
    } catch (_) {
      outlooks = const {};
    }
    return {for (final s in statuses) s.station.id: calculator.assess(s, outlooks[s.station.id])};
  }
}
