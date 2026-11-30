// Relief centre admin dashboard: opened by 5 taps in More. Uses the same
// relief centres as the public Centres tab (sample: Dewan Kg. Awat full
// 150/150, SK Buloh Kasap 120/400, SMK Seri Segamat 60/300, Dewan Jementah closed).
import 'package:flood_core/flood_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

void main() {
  Future<TestApp> openDashboard(WidgetTester tester, {int taps = 5}) async {
    final app = TestApp();
    await app.start(tester);
    await openTab(tester, 'More');
    final row = find.byKey(const ValueKey('more-staff'));
    await reveal(tester, row);
    for (var i = 0; i < taps; i++) {
      await tester.tap(row);
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
    return app;
  }

  testWidgets('SD1 four taps do nothing; five open; counts match the public list; tiles open details', (tester) async {
    await openDashboard(tester, taps: 4);
    expect(find.text('Relief centre admin'), findsNothing);
    expect(find.text('For relief centre staff only'), findsOneWidget);
    await waitForSnackBar(tester);
    await openDashboard(tester);
    expect(find.text('Relief centre admin'), findsOneWidget);
    expect(find.text('3 / 4'), findsOneWidget, reason: 'same 4 centres as the Centres tab, 3 open');
    expect(find.text('330 / 850'), findsOneWidget);
    // Needs attention is grouped.
    expect(find.text('Hall capacity'), findsOneWidget);
    expect(find.text('Dewan Kg. Awat is full'), findsOneWidget);
    await reveal(tester, find.text('Families with special needs coming'));
    expect(find.text('Families with special needs coming'), findsOneWidget);
    // Tiles open the details behind them.
    await tapIt(tester, find.byKey(const ValueKey('stat-full')));
    expect(find.text('1 of 4 relief centres'), findsOneWidget);
    await tapIt(tester, find.text('Overview').last);
    await tapIt(tester, find.byKey(const ValueKey('stat-people')));
    expect(find.text('By centre (open centres, most people first)'), findsOneWidget);
    await waitForSnackBar(tester);
  });

  testWidgets('SD2 a centre: arrivals, finding space, closing shows on the public side', (tester) async {
    final app = await openDashboard(tester);
    await tapIt(tester, find.text('Centres').last);
    await tapIt(tester, find.text('SK Buloh Kasap'));
    expect(find.text('120 of 400 people'), findsOneWidget);
    await tapIt(tester, find.text('Arrived'));
    expect(find.text('121 of 400 people'), findsOneWidget);
    await tapIt(tester, find.text('Find centres with space'));
    expect(find.text('SMK Seri Segamat'), findsOneWidget);
    expect(find.text('Dewan Kg. Awat'), findsNothing, reason: 'full');
    await tapIt(tester, find.byType(Switch));
    expect(find.text('Close SK Buloh Kasap?'), findsOneWidget);
    await tapIt(tester, find.text('Close centre'));
    expect(find.text('The public sees it as not open'), findsOneWidget);
    // Back to the app: the public list has the change.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    final buloh = app.controller.centres.firstWhere((c) => c.point.name == 'SK Buloh Kasap').point;
    expect((buloh.isOpen, buloh.occupancy), (false, 121));
    await waitForSnackBar(tester);
  });

  testWidgets('SD3 supplies: needs in packs, food plan, add stock with size and hold-to-repeat', (tester) async {
    await openDashboard(tester);
    await tapIt(tester, find.text('Supplies').last);
    expect(find.textContaining('Needed for 330 people'), findsOneWidget);
    expect(find.textContaining('need 2970 litre (1980 × 1.5 L bottle)'), findsOneWidget);
    // Rice: 0.35 kg x 330 x 3 days = 347 kg = 35 bags of 10 kg.
    expect(find.textContaining('need 347 kg (35 × 10 kg bag)'), findsOneWidget);
    await tapIt(tester, find.text('Meal packs'));
    expect(find.textContaining('need 347 kg'), findsNothing, reason: 'rice has no target when meal packs are delivered');

    await tapIt(tester, find.text('Add stock'));
    await tapIt(tester, find.byKey(const ValueKey('stock-type')));
    await tapIt(tester, find.text('Rice').last);
    expect(find.widgetWithText(TextField, 'Rice (10 kg bag)'), findsOneWidget, reason: 'name filled from the type and size');
    await tapIt(tester, find.byKey(const ValueKey('stock-size-rice')));
    await tapIt(tester, find.text('5 kg bag').last);
    expect(find.widgetWithText(TextField, 'Rice (5 kg bag)'), findsOneWidget, reason: 'name follows the size');
    await tapIt(tester, find.byKey(const ValueKey('stock-type')));
    await tapIt(tester, find.text('Blanket').last);
    expect(find.widgetWithText(TextField, 'Blanket'), findsOneWidget, reason: 'changing the type changes the name again');
    await tapIt(tester, find.byKey(const ValueKey('stock-type')));
    await tapIt(tester, find.text('Rice').last);
    await tapIt(tester, find.byKey(const ValueKey('qty-plus')));
    await tapIt(tester, find.byKey(const ValueKey('qty-plus')));
    expect(find.text('= 30 kg'), findsOneWidget, reason: '3 bags of 10 kg');
    // Hold + : keeps adding and speeds up.
    final hold = await tester.startGesture(tester.getCenter(find.byKey(const ValueKey('qty-plus'))));
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
    await hold.up();
    await tester.pumpAndSettle();
    final held = double.parse(tester.widget<TextField>(find.byKey(const ValueKey('qty-field'))).controller!.text);
    expect(held, greaterThan(20));
    // Item name is optional: cleared, it uses the supply name and size.
    await tester.enterText(find.byKey(const ValueKey('stock-name')), '');
    await tester.enterText(find.byKey(const ValueKey('qty-field')), '2');
    await tester.pump();
    await tapIt(tester, find.byKey(const ValueKey('stock-add')));
    await tapIt(tester, find.text('Rice').first);
    expect(find.text('Rice (10 kg bag)'), findsOneWidget);
    await waitForSnackBar(tester);
  });

  testWidgets('SD4 sanitary pads are counted in pads, with the pack size', (tester) async {
    await openDashboard(tester);
    await tapIt(tester, find.text('Supplies').last);
    await tapIt(tester, find.text('Sanitary pads'));
    // Practice families: 2 of 5 need pads at each of the 3 busy centres (6 of 15 registered);
    // the other 315 people count as half: 24 x (6 + 157.5) = 3924 pads = 164 packs.
    expect(tester.widget<Text>(find.byKey(const ValueKey('supply-have-need'))).data, contains('need 3924 pad (164 × pack of 24)'));
    expect(find.textContaining('per person who needs them'), findsWidgets);
    expect(ReliefSupplies.byId('sanitary_pads')!.packs.single.size, 24);
    await waitForSnackBar(tester);
  });
}
