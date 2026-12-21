// The "since" time on the station page includes the date, e.g. "27 Nov 00:00".
import 'package:flood_app/widgets/common.dart';
import 'package:flood_core/flood_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

void main() {
  testWidgets('dayClock gives day, short month and 24-hour time in each language', (tester) async {
    final app = TestApp();
    await app.start(tester);
    final t = DateTime(2026, 11, 27, 0, 0);
    String at() => dayClock(tester.element(find.byType(Scaffold).first), t);
    expect(at(), '27 Nov 00:00');
    await app.controller.updateSettings(app.controller.settings.copyWith(language: AppLanguage.ms));
    await tester.pumpAndSettle();
    expect(dayClock(tester.element(find.byType(Scaffold).first), DateTime(2026, 8, 3, 14, 5)), '3 Ogo 14:05');
    await app.controller.updateSettings(app.controller.settings.copyWith(language: AppLanguage.zh));
    await tester.pumpAndSettle();
    expect(at(), '11月27日 00:00');
  });
}
