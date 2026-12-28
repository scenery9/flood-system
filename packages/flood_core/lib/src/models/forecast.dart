import 'rain_outlook.dart';
import 'risk_level.dart';

/// One input the model used, and how much it moved the forecast (SHAP value).
class ForecastFactor {
  ForecastFactor({required this.feature, required this.value, required this.impactM});
  final String feature;
  final double? value;

  /// Metres added to (+) or taken off (-) the predicted change in river level.
  final double impactM;
}

/// The chance of reaching one JPS level, or that the river is already there.
class LevelChance {
  const LevelChance({required this.already, this.chance});
  final bool already;

  /// 0-1; null when [already] or when there were too few past crossings to learn from.
  final double? chance;
}

/// Chance of reaching [headlineLevel] within [horizonHours]. [factors] are TreeSHAP log-odds, positive raises it.
class FloodChance {
  FloodChance({
    required this.horizonHours,
    this.headlineLevel = RiskLevel.warning,
    this.already = false,
    this.chance,
    this.levels = const {},
    this.factors = const [],
    this.inputsNow = const {},
    this.capped = false,
  });
  final int horizonHours;
  final RiskLevel headlineLevel;

  final bool already;

  /// 0-1 for [headlineLevel]; null when [already] or not known.
  final double? chance;
  final Map<RiskLevel, LevelChance> levels;

  /// impactM holds the log-odds impact here
  final List<ForecastFactor> factors;
  final Map<String, double> inputsNow;

  /// Lowered to the Alert chance, so the factors add up to a little more
  final bool capped;

  bool get alreadyAtAlert => levels[RiskLevel.alert]?.already ?? (headlineLevel == RiskLevel.alert && already);
}

/// How the chance model did on the day it was calibrated on (not trained on).
class ChanceCheck {
  ChanceCheck({required this.day, required this.events, required this.reliable, this.brier, this.brierClimatology});
  final String day;
  final int events;

  /// False when too few rivers reached Alert that day to trust the stated chances.
  final bool reliable;
  final double? brier;
  final double? brierClimatology;
}

/// The next-hour forecast (t+1) from the separate 1-hour model (`next_1h` in forecast.json).
class NextHourForecast {
  NextHourForecast(
      {required this.validAt, required this.predictedLevelM, required this.lowM, required this.highM, this.rangeCoverage});

  final DateTime validAt;
  final double predictedLevelM;
  final double lowM;
  final double highM;

  /// Share of test hours inside [lowM]..[highM], null when unconfirmed
  final double? rangeCoverage;
}

class RawStationForecast {
  RawStationForecast({
    required this.stationId,
    required this.basedOn,
    required this.currentLevelM,
    required this.predictedLevelM,
    required this.lowM,
    required this.highM,
    required this.factors,
    this.rainOutlook,
    this.floodChance,
    this.floodChance3h,
    this.nextHour,
    this.rangeCoverage,
    this.card,
  });
  final String stationId;

  /// Signed warning card, only at Alert or above
  final String? card;
  final DateTime basedOn;
  final double currentLevelM;
  final double predictedLevelM;
  final double lowM;
  final double highM;
  final List<ForecastFactor> factors;

  /// Null in schema 1 or when no outlook was logged
  final RainOutlook? rainOutlook;
  final FloodChance? floodChance;

  final FloodChance? floodChance3h;

  final NextHourForecast? nextHour;

  /// Share of test hours inside [lowM]..[highM], null when unconfirmed
  final double? rangeCoverage;
}

class ForecastFile {
  ForecastFile({
    required this.generatedAt,
    required this.horizonHours,
    required this.modelName,
    required this.isPracticeData,
    required this.stations,
    this.covered,
    this.leftOut = const {},
    this.weatherForecastUsed = false,
    this.chanceCheck,
    this.chanceCheck3h,
  });
  final DateTime generatedAt;
  final int horizonHours;
  final String modelName;

  /// Every station the AI is asked about, with or without a forecast now
  final Set<String>? covered;

  /// Reason code per station left out of the AI's list
  final Map<String, String> leftOut;

  /// True while the model is trained on generated practice data, not real readings.
  final bool isPracticeData;
  final Map<String, RawStationForecast> stations;

  final bool weatherForecastUsed;
  final ChanceCheck? chanceCheck;
  final ChanceCheck? chanceCheck3h;
}

enum Trend { rising, steady, falling }

class StationForecast {
  StationForecast({
    required this.stationId,
    required this.horizonHours,
    required this.validAt,
    required this.predictedLevelM,
    required this.lowM,
    required this.highM,
    required this.changeM,
    required this.trend,
    required this.predictedRisk,
    required this.worstCaseRisk,
    required this.summary,
    required this.reasons,
    required this.isPracticeData,
    this.currentRisk,
    this.factors = const [],
    this.rainOutlook,
    this.floodChance,
    this.chanceCheck,
    this.floodChance3h,
    this.chanceCheck3h,
    this.nextHour,
    this.rangeCoverage,
    this.otherImpactM = 0,
    this.card,
  });
  final String stationId;

  /// Signed warning card to share, only at Alert or above and never for practice forecasts
  final String? card;
  final int horizonHours;

  final DateTime validAt;

  /// Metres from every input not in [factors], so the shown reasons plus this equal [changeM]
  final double otherImpactM;
  final double predictedLevelM;
  final double lowM;
  final double highM;
  final double changeM;
  final Trend trend;

  final RiskLevel? predictedRisk;

  /// Risk level if the river reaches the top of the likely range.
  final RiskLevel? worstCaseRisk;

  final String summary;

  final List<String> reasons;
  final bool isPracticeData;

  final RiskLevel? currentRisk;

  /// Inputs behind [reasons], same order, so the app can translate them
  final List<ForecastFactor> factors;

  final RainOutlook? rainOutlook;

  final FloodChance? floodChance;
  final ChanceCheck? chanceCheck;

  final FloodChance? floodChance3h;
  final ChanceCheck? chanceCheck3h;

  final NextHourForecast? nextHour;

  /// Share of test hours inside [lowM]..[highM], null when unconfirmed
  final double? rangeCoverage;

  static const String disclaimer = 'This is a computer prediction, not an official warning.';
}
