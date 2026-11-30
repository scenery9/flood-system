import '../data/supabase_api.dart';
import '../models/rain_outlook.dart';

/// A long rain spell at a river's rain gauge. At Danger, any of these plus
/// more rain on the way means "leave now" instead of waiting 30 minutes.
///
/// Planning thresholds from the ETCCDI daily rain bands already used by the
/// app (rain day >= 1 mm, heavy >= 10 mm, very heavy >= 20 mm a day;
/// docs/references.md [etccdi]). No 2023-2026 study gives exact day or hour
/// cut-offs for leaving, so these are the agreed planning figures.
enum RainSpellKind {
  /// At least 1 mm in each of the last three 24-hour periods.
  severalDays,

  /// At least 20 mm in the last 12 hours, with rain in at least 9 of them.
  heavyHalfDay,

  /// At least 10 mm in the last 24 hours, with rain in at least 18 of them.
  steadyDay,
}

class RainSpell {
  const RainSpell(this.kind, this.mm, this.wetHours);
  final RainSpellKind kind;

  /// Rain in the spell's window (3 days, 12 hours or 24 hours), mm.
  final double mm;

  /// Hours with rain in that window.
  final int wetHours;
}

/// The worst spell in [hourly] (rain per clock hour, keyed by the hour's
/// start, UTC) up to [now]; null when none. Hours with no reading count as dry.
RainSpell? detectRainSpell(Map<DateTime, double> hourly, DateTime now) {
  ({double mm, int wet}) window(int fromH, int toH) {
    var mm = 0.0, wet = 0;
    for (final e in hourly.entries) {
      final ago = now.difference(e.key).inMinutes / 60;
      if (ago > fromH && ago <= toH) {
        mm += e.value;
        if (e.value > 0) wet++;
      }
    }
    return (mm: mm, wet: wet);
  }

  final h12 = window(0, 12);
  if (h12.mm >= veryHeavyDayMm && h12.wet >= 9) return RainSpell(RainSpellKind.heavyHalfDay, h12.mm, h12.wet);
  final h24 = window(0, 24);
  if (h24.mm >= heavyDayMm && h24.wet >= 18) return RainSpell(RainSpellKind.steadyDay, h24.mm, h24.wet);
  final days = [window(0, 24), window(24, 48), window(48, 72)];
  if (days.every((d) => d.mm >= rainDayMm)) {
    return RainSpell(RainSpellKind.severalDays, days.fold(0.0, (a, d) => a + d.mm), days.fold(0, (a, d) => a + d.wet));
  }
  return null;
}

/// True when more rain is on the way: a MET Malaysia warning, MET rain
/// tomorrow, at least 1 mm forecast for the next day, or rain in the next 3 hours.
bool moreRainExpected(RainOutlook? o) {
  if (o == null) return false;
  if (o.warning != MetWarningLevel.none) return true;
  if ((o.next3hMm ?? 0) >= rainDayMm) return true;
  final next = o.days.where((d) => d.day == 1).firstOrNull;
  return next != null && ((next.mm ?? 0) >= rainDayMm || (next.met?.index ?? 0) >= MetRainClass.somePlaces.index);
}

/// Where the last few days of rain come from.
abstract class RainHistorySource {
  /// Rain per clock hour for [stationId] over the last [hours] hours.
  Future<Map<DateTime, double>> hourly(String stationId, {int hours = 72});
}

/// `jps_rainfall` in Supabase (readable by everyone): one row about every 15
/// minutes with the rolling 60-minute total; each clock hour takes its latest row.
class LiveRainHistorySource implements RainHistorySource {
  LiveRainHistorySource(this.api, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;
  final SupabaseApi api;
  final DateTime Function() _clock;

  @override
  Future<Map<DateTime, double>> hourly(String stationId, {int hours = 72}) async {
    final since = _clock().toUtc().subtract(Duration(hours: hours));
    final rows = await api.select('jps_rainfall', {
      'select': 'observed_at,hourly_mm',
      'station_code': 'eq.$stationId',
      'observed_at': 'gte.${since.toIso8601String()}',
      'order': 'observed_at',
    });
    return hourlyFromRows(rows);
  }

  /// Latest reading in each clock hour; rows without a time or amount are skipped.
  static Map<DateTime, double> hourlyFromRows(List<Map<String, dynamic>> rows) {
    final out = <DateTime, double>{};
    for (final r in rows) {
      final t = DateTime.tryParse('${r['observed_at'] ?? ''}')?.toUtc();
      final mm = r['hourly_mm'];
      if (t == null || mm is! num || !mm.isFinite || mm < 0) continue;
      out[DateTime.utc(t.year, t.month, t.day, t.hour)] = mm.toDouble(); // rows come in time order
    }
    return out;
  }
}
