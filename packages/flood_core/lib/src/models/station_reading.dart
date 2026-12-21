/// Same values as supabase/reading_problems.sql.
enum ReadingProblem {
  /// -9999
  offline,

  /// -8888
  estimated,

  noValue,

  /// Over a day old
  oldTime,

  /// Time in the future
  badTime,

  /// 0.00 m far from the reading before
  glitch;

  static ReadingProblem? parse(Object? v) => switch ('${v ?? ''}'.trim()) {
        'offline' => offline,
        'estimated' => estimated,
        'no_value' => noValue,
        'old_time' => oldTime,
        'bad_time' => badTime,
        'glitch' => glitch,
        _ => null,
      };
}

/// How long a river has been at its level, or how long it has been raining (supabase/durations.sql).
class Spell {
  const Spell({required this.since, this.atLeast = false, this.mm});
  final DateTime since;

  /// Readings are missing inside the spell, or it started before the stored data
  final bool atLeast;

  /// Rain so far, for a rain spell
  final double? mm;
}

class StationReading {
  StationReading({
    required this.stationId,
    required this.time,
    this.rainfallMmPerHr,
    this.riverLevelM,
    DateTime? rainfallTime,
    this.problem,
    this.problemAt,
    this.levelSpell,
    this.rainSpell,
    this.lastRainAt,
  }) : rainfallTime = rainfallTime ?? time;

  /// Fault codes become null and are kept as [problem]. Levels below 0 are real at tide gates.
  factory StationReading.fromRaw({
    required String stationId,
    required DateTime time,
    double? rainfall,
    double? riverLevel,
    DateTime? rainfallTime,
    ReadingProblem? problem,
    DateTime? problemAt,
    Spell? levelSpell,
    Spell? rainSpell,
    DateTime? lastRainAt,
  }) {
    bool bad(double? v) => v == null || v.isNaN || v.isInfinite || v <= -8888;
    final fault = riverLevel == null || riverLevel.isNaN || riverLevel.isInfinite
        ? null
        : riverLevel <= -9000
            ? ReadingProblem.offline
            : riverLevel <= -8888
                ? ReadingProblem.estimated
                : null;
    return StationReading(
      stationId: stationId,
      time: time,
      rainfallMmPerHr: (bad(rainfall) || rainfall! < 0) ? null : rainfall,
      riverLevelM: bad(riverLevel) ? null : riverLevel,
      rainfallTime: rainfallTime,
      problem: problem ?? fault,
      problemAt: problem != null ? problemAt : (fault != null ? time : null),
      levelSpell: levelSpell,
      rainSpell: rainSpell,
      lastRainAt: lastRainAt,
    );
  }

  final String stationId;

  /// River time, or rain time for a rain-only station
  final DateTime time;

  /// JPS logs rain separately, so this can differ from [time]
  final DateTime rainfallTime;
  final double? rainfallMmPerHr;
  final double? riverLevelM;

  /// Only when newer than [riverLevelM]
  final ReadingProblem? problem;

  final DateTime? problemAt;

  /// Only at Alert or above
  final Spell? levelSpell;

  /// Only while raining
  final Spell? rainSpell;

  /// Only when dry now and it rained in the last 24 hours
  final DateTime? lastRainAt;
}
