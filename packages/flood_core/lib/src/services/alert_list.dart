import 'dart:convert';

import '../models/risk_level.dart';
import 'alert_guide.dart';

/// The user's own order and removed alerts for the "Now" list on the Alerts page.
class AlertListPrefs {
  const AlertListPrefs({this.order = const [], this.hidden = const {}});

  /// Station ids, top first
  final List<String> order;

  /// Station id to the level it was at when removed
  final Map<String, RiskLevel> hidden;

  static const orderKey = 'alertOrder', hiddenKey = 'alertHidden';

  /// Damaged saved values fall back to no order and nothing removed
  factory AlertListPrefs.fromFlags(Map<String, String> flags) {
    List<String> order = const [];
    final hidden = <String, RiskLevel>{};
    try {
      order = [for (final id in jsonDecode(flags[orderKey] ?? '[]') as List) id as String];
    } catch (_) {}
    try {
      (jsonDecode(flags[hiddenKey] ?? '{}') as Map).forEach((id, name) {
        final level = RiskLevel.values.where((l) => l.name == name).firstOrNull;
        if (level != null) hidden[id as String] = level;
      });
    } catch (_) {}
    return AlertListPrefs(order: order, hidden: hidden);
  }

  Map<String, String> toFlags() => {
        orderKey: jsonEncode(order),
        hiddenKey: jsonEncode({for (final e in hidden.entries) e.key: e.value.name}),
      };

  bool hides(ActiveAlert a) {
    final at = hidden[a.status.station.id];
    return at != null && a.level.index <= at.index;
  }

  /// Keeps only alerts still on the list, so one that clears and comes back shows again
  AlertListPrefs prune(List<ActiveAlert> now) {
    final live = {for (final a in now) a.status.station.id: a};
    return AlertListPrefs(
      order: [for (final id in order) if (live.containsKey(id)) id],
      hidden: {
        for (final e in hidden.entries)
          if (live[e.key] != null && hides(live[e.key]!)) e.key: e.value,
      },
    );
  }

  bool sameAs(AlertListPrefs o) => jsonEncode(toFlags()) == jsonEncode(o.toFlags());
}

/// New alerts first (worst first), then the user's order. A removed alert shows again when it gets worse.
List<ActiveAlert> arrangeAlerts(List<ActiveAlert> now, AlertListPrefs prefs) {
  final shown = [for (final a in now) if (!prefs.hides(a)) a];
  final rank = {for (var i = 0; i < prefs.order.length; i++) prefs.order[i]: i};
  return [
    for (final a in shown) if (!rank.containsKey(a.status.station.id)) a,
    ...[for (final a in shown) if (rank.containsKey(a.status.station.id)) a]
      ..sort((a, b) => rank[a.status.station.id]!.compareTo(rank[b.status.station.id]!)),
  ];
}
