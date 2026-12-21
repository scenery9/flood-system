// Collapsible cards: key line always shows, details open on the arrow or a long press.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:flood_app/app/app_controller.dart';
import 'package:flood_app/theme/app_theme.dart';
import 'package:flood_app/widgets/common.dart';
import 'helpers.dart';

Widget _wrap(TestApp app, Widget child) => MaterialApp(
      theme: buildTheme(highContrast: false),
      home: AppScope(controller: app.controller, child: Scaffold(body: child)),
    );

void main() {
  Widget card() => const Expandable(header: Text('Key line'), details: Text('More detail'));

  testWidgets('starts closed, the arrow opens it and a long press closes it', (tester) async {
    final app = TestApp();
    await app.start(tester);
    await tester.pumpWidget(_wrap(app, card()));
    expect(find.text('Key line'), findsOneWidget);
    expect(find.text('More detail'), findsNothing);
    expect(tester.getSemantics(find.byKey(const ValueKey('expand-toggle'))), isSemantics(hasExpandedState: true, isExpanded: false));

    await tester.tap(find.byKey(const ValueKey('expand-toggle')));
    await tester.pumpAndSettle();
    expect(find.text('More detail'), findsOneWidget);
    expect(find.byTooltip('Hide details'), findsOneWidget);

    await tester.longPress(find.text('Key line'));
    await tester.pumpAndSettle();
    expect(find.text('More detail'), findsNothing);
  });

  testWidgets('reduce motion opens it at once', (tester) async {
    final app = TestApp();
    await app.start(tester);
    await tester.pumpWidget(_wrap(app, MediaQuery(data: const MediaQueryData(disableAnimations: true), child: card())));
    await tester.tap(find.byKey(const ValueKey('expand-toggle')));
    await tester.pump();
    expect(find.text('More detail'), findsOneWidget);
  });
}
