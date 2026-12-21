// TP117: "Why the AI says this". Help icon pop-up, and each reading opens a page with its last 3 hours and levels.
import 'package:flood_core/flood_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

class FakeHistory implements ReadingHistorySource {
  final asked = <String>[];
  final t0 = DateTime.now().toUtc().subtract(const Duration(hours: 3));

  @override
  Future<List<HistoryPoint>> river(String id, {int hours = 3}) async {
    asked.add('river $id');
    return [for (var i = 0; i < 13; i++) HistoryPoint(t0.add(Duration(minutes: 15 * i)), 20.10 - 0.01 * i)];
  }

  @override
  Future<List<HistoryPoint>> rain(String id, {int hours = 3}) async {
    asked.add('rain $id');
    return [for (var i = 0; i < 13; i++) HistoryPoint(t0.add(Duration(minutes: 15 * i)), 12.0 + i)];
  }
}

Future<FakeHistory> openWhy(WidgetTester tester) async {
  final h = FakeHistory();
  await TestApp(readingHistory: h).start(tester);
  await tapIt(tester, find.text('Why does the AI say this?').first);
  return h;
}

void main() {
  group('TP117 Why the AI says this', () {
    testWidgets('help icon beside the heading opens the explanation in a pop-up that closes', (tester) async {
      await openWhy(tester);
      expect(find.textContaining('The AI learned from past rainfall'), findsNothing, reason: 'moved into the pop-up');
      await tapIt(tester, find.byKey(const ValueKey('why-help')));
      expect(find.byKey(const ValueKey('why-help-text')), findsOneWidget);
      expect(find.textContaining('not real predictions yet'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('why-help-close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('why-help-text')), findsNothing);
    });

    testWidgets('a river reading shows its 3-hour trend and the JPS levels', (tester) async {
      final h = await openWhy(tester);
      await tapIt(tester, find.text('River rose 0.07 m in the last hour'));
      expect(find.byKey(const ValueKey('reason-why')), findsOneWidget);
      await reveal(tester, find.byKey(const ValueKey('history-chart-JHR-AWAT')));
      expect(h.asked, ['river JHR-AWAT']);
      expect(find.byKey(const ValueKey('history-summary-JHR-AWAT')), findsOneWidget);
      expect(find.text('Fell 0.12 m to 19.98 m'), findsOneWidget);
      for (final l in ['danger', 'warning', 'alert', 'normal']) {
        await reveal(tester, find.byKey(ValueKey('jps-$l-JHR-AWAT')));
      }
    });

    testWidgets('an upstream reading shows the upstream station; rain shows MET rain levels', (tester) async {
      final h = await openWhy(tester);
      await tapIt(tester, find.textContaining('Upstream river rose'));
      await reveal(tester, find.byKey(const ValueKey('history-chart-JHR-BULOH')));
      expect(h.asked, ['river JHR-BULOH']);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tapIt(tester, find.text('42 mm of rain in the last 3 hours'));
      await reveal(tester, find.byKey(const ValueKey('rain-class-heavy')));
      expect(h.asked.last, 'rain JHR-AWAT');
    });

    testWidgets('2x text on a small phone: the reason page fits', (tester) async {
      final h = FakeHistory();
      final app = TestApp(readingHistory: h);
      await app.start(tester);
      tester.view.physicalSize = const Size(1080, 1920);
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await app.controller.updateSettings(app.controller.settings.copyWith(textSize: TextSize.large));
      await tester.pumpAndSettle();
      await tapIt(tester, find.text('Why does the AI say this?').first);
      await tapIt(tester, find.text('River rose 0.07 m in the last hour'));
      for (final k in ['reason-why', 'history-chart-JHR-AWAT', 'jps-normal-JHR-AWAT']) {
        await reveal(tester, find.byKey(ValueKey(k)));
      }
    });
  });
}
