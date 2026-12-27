// Relief centre admin dashboard, opened by 5 taps in More.
import 'package:flood_core/flood_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

void main() {
  // The large number on the centre page
  Finder count(int n) => find.text('$n of 400 places', findRichText: true);

  Future<void> toTop(WidgetTester tester) async {
    await tester.drag(find.byType(ListView).last, const Offset(0, 3000));
    await tester.pumpAndSettle();
  }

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
    expect(find.textContaining('of 850 places', findRichText: true), findsOneWidget);
    expect(find.text('Act now'), findsOneWidget);
    expect(find.text('Dewan Kg. Awat is full'), findsOneWidget);
    await reveal(tester, find.text('Coming up'));
    expect(find.text('Coming up'), findsOneWidget);
    // Tiles open the details behind them.
    await tapIt(tester, find.byKey(const ValueKey('stat-full')));
    expect(find.text('1 of 4 relief centres'), findsOneWidget);
    await tapIt(tester, find.text('Overview').last);
    await tapIt(tester, find.byKey(const ValueKey('stat-people')));
    expect(find.text('Open centres, most people first'), findsOneWidget);
    await waitForSnackBar(tester);
  });

  testWidgets('SD2 a centre: arrivals, finding space, closing shows on the public side', (tester) async {
    final app = await openDashboard(tester);
    await tapIt(tester, find.text('Centres').last);
    await tapIt(tester, find.text('SK Buloh Kasap'));
    // 120 checked in, and a practice family of 3 on the way
    expect(count(120), findsOneWidget);
    expect(find.text('3 more on the way'), findsOneWidget);
    await tapIt(tester, find.text('Arrived').first);
    expect(count(121), findsOneWidget);
    await tapIt(tester, find.byKey(const ValueKey('send-family')));
    await tapIt(tester, find.text('Find centres with space'));
    expect(find.text('SMK Seri Segamat'), findsOneWidget);
    expect(find.text('Dewan Kg. Awat'), findsNothing, reason: 'full');
    await tapIt(tester, find.byType(Switch));
    expect(find.text('Close SK Buloh Kasap?'), findsOneWidget);
    await tapIt(tester, find.text('Close centre'));
    expect(find.text('SK Buloh Kasap is closed now.'), findsOneWidget);
    await closeResult(tester);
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

  testWidgets('SD2b families on the way: check in (all or some), not coming, check out', (tester) async {
    final app = await openDashboard(tester);
    // Overview links straight to the centre's arrivals.
    await reveal(tester, find.text('Families to check in at SK Buloh Kasap'));
    expect(find.text('1 on the way, 1 late, places given back'), findsOneWidget);
    await tapIt(tester, find.text('1 on the way, 1 late, places given back'));
    expect(find.text('Families coming and checked in'), findsOneWidget);
    expect(find.textContaining('3 people, places held'), findsOneWidget);
    expect(find.text('2 people, late, places given back'), findsOneWidget);

    // All 3 arrive: held places become checked-in people, total unchanged.
    await tapIt(tester, find.byKey(const ValueKey('arrival-in-practice-coming')));
    expect(find.text('Practice family (on the way) checked in: 3 people'), findsOneWidget);
    await closeResult(tester);
    expect(find.text('Checked in, 3 here'), findsOneWidget);
    await toTop(tester);
    expect(count(123), findsOneWidget);
    await waitForSnackBar(tester);

    // The late family: only 1 of 2 actually came (the small edit button).
    await tapIt(tester, find.byKey(const ValueKey('arrival-some-in-practice-late')));
    await tester.enterText(find.byType(TextField), '1');
    await tapIt(tester, find.text('Save'));
    await closeResult(tester);
    await toTop(tester);
    expect(count(124), findsOneWidget);
    await waitForSnackBar(tester);

    // 2 of the 3 leave, then the last one.
    await tapIt(tester, find.byKey(const ValueKey('arrival-some-out-practice-coming')));
    await tester.enterText(find.byType(TextField), '2');
    await tapIt(tester, find.text('Save'));
    await closeResult(tester);
    await toTop(tester);
    expect(count(122), findsOneWidget);
    await reveal(tester, find.text('Families coming and checked in'));
    expect(find.text('Checked in, 1 here'), findsNWidgets(2));
    await waitForSnackBar(tester);
    // Undo on the pop-up puts the family and the count back
    await tapIt(tester, find.byKey(const ValueKey('arrival-out-practice-coming')));
    await tapIt(tester, find.byKey(const ValueKey('result-undo')));
    expect(find.text('Changed back.'), findsOneWidget);
    await closeResult(tester);
    await toTop(tester);
    expect(count(122), findsOneWidget);
    await tapIt(tester, find.byKey(const ValueKey('arrival-out-practice-coming')));
    await closeResult(tester);
    await toTop(tester);
    expect(count(121), findsOneWidget);
    expect(find.byKey(const ValueKey('arrival-practice-coming')), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    final buloh = app.controller.centres.firstWhere((c) => c.point.name == 'SK Buloh Kasap').point;
    expect(buloh.occupancy, 121, reason: 'sample mode: the public list has the checked-in count');
    await waitForSnackBar(tester);
  });

  testWidgets('SD3 supplies: needs in packs, food plan, add stock with size and hold-to-repeat', (tester) async {
    await openDashboard(tester);
    await tapIt(tester, find.text('Supplies').last);
    // 330 checked in + 5 registered and not here yet (3 on the way, 2 late).
    expect(find.textContaining('Needed for 335 people'), findsOneWidget);
    expect(find.textContaining('330 checked in now, 5 registered and not here yet'), findsOneWidget);
    expect(find.textContaining('need 3015 litre (2010 × 1.5 L bottle)'), findsOneWidget);
    // 0.35 kg x 335 x 3 days = 352 kg = 36 bags of 10 kg
    expect(find.textContaining('need 352 kg (36 × 10 kg bag)', skipOffstage: false), findsOneWidget);
    await tapIt(tester, find.text('Meal packs'));
    expect(find.textContaining('need 352 kg', skipOffstage: false), findsNothing, reason: 'rice has no target when meal packs are delivered');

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
    await closeResult(tester);
    await tapIt(tester, find.text('Rice').first);
    expect(find.text('Rice (10 kg bag)'), findsOneWidget);
    await waitForSnackBar(tester);
  });

  testWidgets('SD4 sanitary pads are counted in pads, with the pack size', (tester) async {
    await openDashboard(tester);
    await tapIt(tester, find.text('Supplies').last);
    await tapIt(tester, find.text('Sanitary pads'));
    // 20 registered, 315 count as half, so 24 x (6 + 157.5) = 3924 pads
    expect(tester.widget<Text>(find.byKey(const ValueKey('supply-have-need'))).data, contains('need 3924 pad (164 × pack of 24)'));
    expect(find.textContaining('per person who needs them'), findsWidgets);
    expect(ReliefSupplies.byId('sanitary_pads')!.packs.single.size, 24);
    await waitForSnackBar(tester);
  });
  testWidgets('SD5 supply page: type an amount in place, save, Undo; no sheet stacked under the pop-up', (tester) async {
    await openDashboard(tester);
    await tapIt(tester, find.text('Supplies').last);
    await tapIt(tester, find.text('Blanket'));
    final line = find.byWidgetPredicate((w) => w.key is ValueKey<String> && RegExp(r'^stock-stock').hasMatch((w.key! as ValueKey<String>).value));
    String words() => tester.widgetList<Text>(find.descendant(of: line.first, matching: find.byType(Text))).last.data!;
    final before = words();
    await tapIt(tester, line.first);
    // Nothing to save until an amount is typed
    expect(tester.widget<FilledButton>(find.byKey(const ValueKey('stock-save'))).onPressed, isNull);
    await tester.enterText(find.byKey(const ValueKey('qty-field')), '5');
    await tester.pump();
    await tapIt(tester, find.byKey(const ValueKey('stock-save')));
    expect(find.byType(BottomSheet), findsNothing);
    await tapIt(tester, find.byKey(const ValueKey('result-undo')));
    await closeResult(tester);
    expect(words(), before);
    await tapIt(tester, find.byKey(const ValueKey('stock-save')));
    await closeResult(tester);
    expect(words(), isNot(before));
    await waitForSnackBar(tester);
  });
}
