// TP116: the user's own order and removed alerts on the Alerts page.
import 'package:flood_core/flood_core.dart';
import 'package:test/test.dart';

import 'helpers.dart';

ActiveAlert al(String id, RiskLevel level) =>
    ActiveAlert(status: assess(st(id), rd(id, river: 13)), level: level, why: AlertWhy.nearby);

List<String> ids(List<ActiveAlert> l) => [for (final a in l) a.status.station.id];

void main() {
  group('TP116 Alerts list order and removal', () {
    final now = [al('A', RiskLevel.danger), al('B', RiskLevel.warning), al('C', RiskLevel.alert)];

    test('no saved order keeps worst first', () {
      expect(ids(arrangeAlerts(now, const AlertListPrefs())), ['A', 'B', 'C']);
    });

    test('saved order is used, and a new alert goes on top', () {
      expect(ids(arrangeAlerts(now, const AlertListPrefs(order: ['C', 'A']))), ['B', 'C', 'A']);
    });

    test('a removed alert stays hidden at the same level and comes back when worse', () {
      const p = AlertListPrefs(hidden: {'B': RiskLevel.warning});
      expect(ids(arrangeAlerts(now, p)), ['A', 'C']);
      expect(ids(arrangeAlerts([al('B', RiskLevel.danger)], p)), ['B']);
      expect(ids(arrangeAlerts([al('B', RiskLevel.alert)], p)), isEmpty, reason: 'falling does not bring it back');
    });

    test('alerts that clear are forgotten, so they show again next time', () {
      const p = AlertListPrefs(order: ['A', 'Z'], hidden: {'C': RiskLevel.alert, 'Y': RiskLevel.danger});
      final kept = p.prune(now);
      expect(kept.order, ['A']);
      expect(kept.hidden.keys, ['C']);
    });

    test('saved values round-trip, and damaged ones fall back to nothing', () {
      const p = AlertListPrefs(order: ['C', 'A'], hidden: {'B': RiskLevel.warning});
      final back = AlertListPrefs.fromFlags(p.toFlags());
      expect(back.order, ['C', 'A']);
      expect(back.hidden, {'B': RiskLevel.warning});
      final bad = AlertListPrefs.fromFlags({AlertListPrefs.orderKey: '{x', AlertListPrefs.hiddenKey: '[1]'});
      expect(bad.order, isEmpty);
      expect(bad.hidden, isEmpty);
    });
  });
}
