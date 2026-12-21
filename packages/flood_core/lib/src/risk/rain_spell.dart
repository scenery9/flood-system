import '../data/supabase_api.dart';
import '../models/rain_outlook.dart';

/// Long rain spells that mean "leave now" at Danger. Planning figures based on ETCCDI bands, no study gives exact cut-offs.
enum RainSpellKind {
  /// >= 1 mm in each of the last three days
  severalDays,

  /// >= 20 mm in 12 h with rain in 9 of them
  heavyHalfDay,

  /// >= 10 mm in 24 h with rain in 18 of them
  steadyDay,
}

class RainSpell {
  const RainSpell(this.kind, this.mm, this.wetHours);
  final RainSpellKind kind;

  final double mm;

  final int wetHours;
}

/// Hours with no reading count as dry.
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

bool moreRainExpected(RainOutlook? o) {
  if (o == null) return false;
  if (o.warning != MetWarningLevel.none) return true;
  if ((o.next3hMm ?? 0) >= rainDayMm) return true;
  final next = o.days.where((d) => d.day == 1).firstOrNull;
  return next != null && ((next.mm ?? 0) >= rainDayMm || (next.met?.index ?? 0) >= MetRainClass.somePlaces.index);
}

abstract class RainHistorySource {
  Future<Map<DateTime, double>> hourly(String stationId, {int hours = 72});
}

/// Each clock hour takes its latest jps_rainfall row.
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
