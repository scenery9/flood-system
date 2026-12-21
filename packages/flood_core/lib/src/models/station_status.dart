import 'risk_level.dart';
import 'station.dart';
import 'station_reading.dart';

/// Why a station has no usable river level. [none] when it is fresh and known.
enum DataIssue {
  none,

  noReading,

  /// See [StationReading.problem]. The last good level is still shown if fresh.
  jpsProblem,

  /// Over 3 hours old
  stale,

  rainOnly,

  noRiverReading,

  /// JPS lines missing or out of order, so no risk level
  noThresholds,
}

/// JPS normally updates every 15 minutes.
enum Freshness {
  /// Under 45 minutes
  live,

  /// 45 minutes to 3 hours, still used
  delayed,

  /// Over 3 hours, not used for risk or alerts
  stale,
}

class StationStatus {
  StationStatus({
    required this.station,
    required this.reading,
    required this.level,
    required this.targetLevel,
    required this.percentToTarget,
    required this.isStale,
    required this.age,
    required this.rainIntensity,
    required this.distanceKm,
    required this.mainCause,
    this.dataIssue = DataIssue.none,
  });

  final DataIssue dataIssue;

  ReadingProblem? get problem => reading?.problem;

  final Station station;
  final StationReading? reading;

  final RiskLevel? level;

  /// Danger stays Danger
  final RiskLevel? targetLevel;

  /// 0-100 from normal towards [targetLevel]
  final double? percentToTarget;

  final bool isStale;

  final Duration? age;
  final RainIntensity? rainIntensity;

  final double? distanceKm;

  final String mainCause;

  double? get rainfall => reading?.rainfallMmPerHr;
  double? get riverLevel => reading?.riverLevelM;

  static const delayedAfter = Duration(minutes: 45);

  /// Uses the same cutoff as [isStale], so it agrees with paused alerts
  Freshness get freshness {
    if (age == null || isStale) return Freshness.stale;
    return age! >= delayedAfter ? Freshness.delayed : Freshness.live;
  }

  bool get isActionable => level != null && !isStale;

  /// How long the river has been at [level], only at Alert or above with a fresh reading
  Spell? get levelSpell => isActionable && level!.index >= RiskLevel.alert.index ? reading?.levelSpell : null;

  /// How long it has been raining, only while the latest rain reading is above 0
  Spell? get rainSpell => (rainfall ?? 0) > 0 ? reading?.rainSpell : null;

  /// Last rain in the past 24 hours, only while dry now
  DateTime? get lastRainAt => rainfall == 0 ? reading?.lastRainAt : null;
}
