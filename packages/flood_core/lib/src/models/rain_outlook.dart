/// 3-day rain outlook per station from Open-Meteo and MET Malaysia. Day 1 is the next 24 h.
library;

/// ETCCDI daily rain thresholds R1mm, R10mm and R20mm.
const double rainDayMm = 1.0;
const double heavyDayMm = 10.0;
const double veryHeavyDayMm = 20.0;

enum DailyRainBand {
  dry('Dry', 'Kering'),
  rainDay('Rain', 'Hujan'),
  heavy('Heavy rain', 'Hujan lebat'),
  veryHeavy('Very heavy rain', 'Hujan sangat lebat');

  const DailyRainBand(this.labelEn, this.labelBm);
  final String labelEn;
  final String labelBm;

  static DailyRainBand? fromMm(double? mm) {
    if (mm == null) return null;
    if (mm >= veryHeavyDayMm) return veryHeavy;
    if (mm >= heavyDayMm) return heavy;
    if (mm >= rainDayMm) return rainDay;
    return dry;
  }
}

enum MetRainClass {
  none('no rain', 'tiada hujan'),
  somePlaces('rain in some places', 'hujan di beberapa tempat'),
  rain('rain', 'hujan'),
  mostPlaces('rain in most places', 'hujan di kebanyakan tempat'),
  widespread('widespread rain', 'hujan menyeluruh');

  const MetRainClass(this.labelEn, this.labelBm);
  final String labelEn;
  final String labelBm;

  static MetRainClass? fromNumber(num? n) =>
      n == null || n < 0 || n > 4 ? null : MetRainClass.values[n.round()];
}

/// Thunderstorm warnings count as 1.
enum MetWarningLevel {
  none('None', 'Tiada'),
  waspada('Alert (Waspada)', 'Waspada'),
  buruk('Warning (Buruk)', 'Buruk'),
  bahaya('Danger (Bahaya)', 'Bahaya');

  const MetWarningLevel(this.labelEn, this.labelBm);
  final String labelEn;
  final String labelBm;

  static MetWarningLevel fromNumber(num? n) =>
      n == null || n < 0 ? none : MetWarningLevel.values[n.round().clamp(0, 3)];
}

class DayRain {
  const DayRain({
    required this.day,
    this.mm,
    this.chancePct,
    this.openMeteoChancePct,
    this.met,
    this.metText,
    this.metThunder,
  });

  final int day;

  /// 8-model mean
  final double? mm;

  final double? chancePct;

  final double? openMeteoChancePct;
  final MetRainClass? met;

  final String? metText;
  final bool? metThunder;

  DailyRainBand? get band => DailyRainBand.fromMm(mm);

  /// Null when one source is missing
  bool? get sourcesAgree => mm == null || met == null ? null : (mm! >= rainDayMm) == (met!.index >= 1);

  String get windowEn => switch (day) {
        1 => 'the next 24 hours',
        2 => '24-48 hours from now',
        _ => '48-72 hours from now',
      };
}

class RainOutlook {
  RainOutlook({
    required this.stationId,
    required this.days,
    this.madeAt,
    this.next3hMm,
    this.next3hChancePct,
    this.rainDays3d,
    this.total3dMm,
    this.warning = MetWarningLevel.none,
    this.warningTitle,
    this.warningValidTo,
  });

  final String stationId;
  final DateTime? madeAt;
  final double? next3hMm;
  final double? next3hChancePct;

  final List<DayRain> days;

  final int? rainDays3d;
  final double? total3dMm;
  final MetWarningLevel warning;
  final String? warningTitle;
  final DateTime? warningValidTo;

  bool get hasOpenMeteo => days.any((d) => d.mm != null);
  bool get hasMet => days.any((d) => d.met != null) || warning != MetWarningLevel.none;

  static double? _d(Object? v) => v is num && v.isFinite ? v.toDouble() : null;
  static DateTime? _t(Object? v) => v is String ? DateTime.tryParse(v)?.toUtc() : null;

  /// forecast.json uses the same names but has no MET text or times
  factory RainOutlook.fromJson(String stationId, Map j) {
    return RainOutlook(
      stationId: stationId,
      madeAt: _t(j['om_issued_at']) ?? _t(j['updated_at']),
      next3hMm: _d(j['next_3h_mm']),
      next3hChancePct: _d(j['next_3h_prob']),
      days: [
        for (final d in const [1, 2, 3])
          DayRain(
            day: d,
            mm: _d(j['day${d}_mm']),
            chancePct: _d(j['day${d}_prob']),
            openMeteoChancePct: _d(j['day${d}_om_prob']),
            met: MetRainClass.fromNumber(_d(j['day${d}_met_class'])),
            metText: j['day${d}_met_text'] as String?,
            metThunder: _d(j['day${d}_met_thunder']) == null ? null : _d(j['day${d}_met_thunder'])! >= 1,
          ),
      ],
      rainDays3d: _d(j['rain_days_3d'])?.round(),
      total3dMm: _d(j['total_3d_mm']),
      warning: MetWarningLevel.fromNumber(_d(j['warning_level'])),
      warningTitle: j['warning_title'] as String?,
      warningValidTo: _t(j['warning_valid_to']),
    );
  }
}
