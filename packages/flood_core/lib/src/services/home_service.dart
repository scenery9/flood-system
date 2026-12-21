import '../models/risk_level.dart';
import '../models/station_status.dart';
import '../risk/joint_risk.dart';
import '../util/geo.dart';
import 'followed_areas_service.dart';
import 'monitoring_service.dart';
import 'rain_outlook_source.dart';
import 'station_list_service.dart';
import 'warning_service.dart';

class HomeData {
  HomeData({required this.areaCards, required this.highRisk, required this.generatedAt, this.joint = const {}});

  /// Stale cards are included and greyed out by the UI
  final List<StationStatus> areaCards;

  /// Fresh stations at Alert or above, then stations raised by the rain outlook
  final List<StationStatus> highRisk;
  final DateTime generatedAt;

  final Map<String, JointAssessment> joint;

  bool isForecastOnly(String stationId) {
    final j = joint[stationId];
    return j != null && j.raised && !(j.measured?.isAtLeast(RiskLevel.alert) ?? false);
  }
}

class HomeService {
  HomeService({
    required this.monitoring,
    required this.followed,
    this.highRiskLimit = 5,
    this.jointRisk,
  });

  final MonitoringService monitoring;
  final FollowedAreasService followed;
  final int highRiskLimit;

  final JointRiskService? jointRisk;

  Future<HomeData> load({GeoPoint? userLocation}) async {
    final all = await monitoring.loadStatuses(userLocation: userLocation);
    final byId = {for (final s in all) s.station.id: s};
    final ids = await followed.list();
    final warnings = const WarningService().active(all)..sort(compareByRisk);
    final joint = jointRisk == null ? const <String, JointAssessment>{} : await jointRisk!.assessAll(all);
    final shown = {for (final w in warnings) w.station.id};
    final byOutlook = [
      for (final s in all)
        if (!shown.contains(s.station.id) &&
            (joint[s.station.id]?.raised ?? false) &&
            joint[s.station.id]!.outlook!.isAtLeast(RiskLevel.alert))
          s
    ]..sort((a, b) => joint[b.station.id]!.outlook!.index.compareTo(joint[a.station.id]!.outlook!.index));
    return HomeData(
      // A followed id no longer in the feed is skipped
      areaCards: [for (final id in ids) if (byId[id] != null) byId[id]!],
      highRisk: [...warnings, ...byOutlook].take(highRiskLimit).toList(),
      generatedAt: monitoring.now(),
      joint: joint,
    );
  }
}
