import '../models/forecast.dart';
import '../models/risk_level.dart';

enum ChanceBand {
  low, // under 10%
  moderate, // 10-30%
  high, // 30-60%
  veryHigh; // 60% or more

  static ChanceBand fromChance(double p) {
    if (p < 0.10) return low;
    if (p < 0.30) return moderate;
    if (p < 0.60) return high;
    return veryHigh;
  }
}

/// What a group of model inputs says, as one plain reason.
enum FloodReasonKind {
  /// Unbroken rain for [FloodReason.hours] hours, [FloodReason.mm] over [FloodReason.windowHours]
  continuousRain,

  recentRain,

  wetGround,

  riverHeight,

  riverTrend,

  upstream,

  /// [FloodReason.percent] is the share of weather models expecting rain
  forecastRain,

  /// 1 Waspada, 2 Buruk, 3 Bahaya
  metWarning,

  /// Rain at gauges within 15 km, [FloodReason.mm] the wettest gauge's last hour
  nearbyRain,

  /// How fast this river rises after heavy rain, [FloodReason.fraction] of the way to Danger in 3 hours
  riverResponse,
}

/// [weight] is the summed model impact in log-odds.
class FloodReason {
  const FloodReason(this.kind,
      {required this.supports,
      required this.weight,
      this.hours,
      this.mm,
      this.windowHours,
      this.intensity,
      this.fraction,
      this.level,
      this.metres,
      this.percent,
      this.next3hMm,
      this.metLevel,
      this.tidal = false});
  final FloodReasonKind kind;

  final bool supports;
  final double weight;
  final int? hours;
  final double? mm;
  final int? windowHours;
  final RainIntensity? intensity;
  final double? fraction;
  final RiskLevel? level;
  final double? metres;
  final double? percent;
  final double? next3hMm;
  final int? metLevel;

  /// The river follows the tide, so a fall here usually comes before a rise
  final bool tidal;
}

class FloodExplanation {
  const FloodExplanation(
      {required this.chance, required this.supporting, required this.against, this.band, this.otherWeight = 0});
  final FloodChance chance;

  /// Log-odds from every input not in [supporting] or [against]
  final double otherWeight;

  final ChanceBand? band;

  final List<FloodReason> supporting;

  final List<FloodReason> against;
}

/// Groups TreeSHAP inputs into a few plain reasons. A group's weight is the sum of its inputs' impacts.
class FloodExplainer {
  static const maxSupporting = 3;
  static const maxAgainst = 1;

  static const minWeight = 0.05;

  static const continuousHours = 3;

  /// Same tide strength cut-off as the model (TIDAL_MIN in ml/flood_ml/features.py)
  static const tidalMin = 0.3;

  static const _groups = <FloodReasonKind, List<String>>{
    FloodReasonKind.recentRain: [
      'rain_sum_1h', 'rain_sum_3h', 'rain_sum_6h', 'rain_sum_24h', 'wet_hours_24h', 'consecutive_wet_hours'
    ],
    FloodReasonKind.wetGround: ['rain_sum_72h', 'api_7d', 'wet_days_3d'],
    FloodReasonKind.riverHeight: ['fill_to_target', 'gap_to_target_m', 'level_above_normal'],
    FloodReasonKind.nearbyRain: ['near_rain_mean_3h', 'near_rain_max_1h', 'near_rain_max_3h'],
    FloodReasonKind.riverResponse: ['rain_response', 'flashiness'],
    FloodReasonKind.riverTrend: [
      'level_change_1h', 'level_change_2h', 'level_change_3h', 'same_time_12h_ago', 'same_time_25h_ago'
    ],
  };

  static FloodReasonKind? _groupOf(String feature) {
    if (feature.startsWith('up_')) return FloodReasonKind.upstream;
    if (feature.startsWith('fc_') || feature.startsWith('met_')) return FloodReasonKind.forecastRain;
    if (feature.startsWith('level_change_')) return FloodReasonKind.riverTrend;
    for (final e in _groups.entries) {
      if (e.value.contains(feature)) return e.key;
    }
    return null;
  }

  static FloodExplanation explain(FloodChance fc) {
    final weights = <FloodReasonKind, double>{};
    final values = <String, double>{...fc.inputsNow};
    for (final f in fc.factors) {
      if (f.value != null) values[f.feature] = f.value!;
      final g = _groupOf(f.feature);
      if (g != null) weights[g] = (weights[g] ?? 0) + f.impactM;
    }
    final reasons = <FloodReason>[
      for (final e in weights.entries)
        if (e.value.abs() >= minWeight) _reason(e.key, e.value, values, fc.headlineLevel),
    ];
    final up = reasons.where((r) => r.supports).toList()..sort((a, b) => b.weight.compareTo(a.weight));
    final down = reasons.where((r) => !r.supports).toList()..sort((a, b) => a.weight.compareTo(b.weight));
    final p = fc.chance;
    final supporting = up.take(maxSupporting).toList(), against = down.take(maxAgainst).toList();
    final total = fc.factors.fold(0.0, (a, f) => a + f.impactM);
    final shown = [...supporting, ...against].fold(0.0, (a, r) => a + r.weight);
    return FloodExplanation(
      chance: fc,
      band: fc.already || p == null ? null : ChanceBand.fromChance(p),
      supporting: supporting,
      against: against,
      otherWeight: total - shown,
    );
  }

  static FloodReason _reason(FloodReasonKind kind, double w, Map<String, double> v, RiskLevel level) {
    final s = w > 0;
    switch (kind) {
      case FloodReasonKind.recentRain:
        final run = (v['consecutive_wet_hours'] ?? 0).round();
        if (s && run >= continuousHours) {
        // The window that best covers the run
          final window = run <= 3 ? 3 : (run <= 6 ? 6 : 24);
          final mm = v['rain_sum_${window}h'];
          return FloodReason(FloodReasonKind.continuousRain,
              supports: s,
              weight: w,
              hours: run,
              mm: mm,
              windowHours: window,
              intensity: mm == null ? null : RainIntensity.fromMm(mm / (run < window ? run : window)));
        }
        return FloodReason(kind,
            supports: s, weight: w, mm: v['rain_sum_24h'], hours: v['wet_hours_24h']?.round(), windowHours: 24);
      case FloodReasonKind.wetGround:
        return FloodReason(kind, supports: s, weight: w, mm: v['rain_sum_72h'], windowHours: 72);
      case FloodReasonKind.riverHeight:
        return FloodReason(kind, supports: s, weight: w, fraction: v['fill_to_target'], level: level);
      case FloodReasonKind.riverTrend:
        return FloodReason(kind,
            supports: s,
            weight: w,
            metres: v['level_change_3h'] ?? v['level_change_1h'],
            tidal: (v['tide_strength'] ?? 0) >= tidalMin);
      case FloodReasonKind.upstream:
        return FloodReason(kind,
            supports: s, weight: w, metres: v['up_level_change_3h'], mm: v['up_rain_sum_6h']);
      case FloodReasonKind.forecastRain:
      case FloodReasonKind.metWarning:
        final met = (v['met_warning_level'] ?? 0).round();
        return FloodReason(s && met >= 1 ? FloodReasonKind.metWarning : FloodReasonKind.forecastRain,
            supports: s,
            weight: w,
            mm: v['fc_rain_day1_mm'],
            percent: v['fc_rain_prob_day1'],
            next3hMm: v['fc_rain_next_3h'],
            metLevel: met);
      case FloodReasonKind.nearbyRain:
        return FloodReason(kind, supports: s, weight: w, mm: v['near_rain_max_1h'], next3hMm: v['near_rain_max_3h']);
      case FloodReasonKind.riverResponse:
        return FloodReason(kind, supports: s, weight: w, fraction: v['rain_response'] ?? v['flashiness'],
            hours: v['rain_response'] == null ? 1 : 3);
      case FloodReasonKind.continuousRain:
        return FloodReason(kind, supports: s, weight: w);
    }
  }
}
