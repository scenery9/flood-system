import 'package:flood_app/app/app_controller.dart';
import 'package:flood_app/screens/home/flood_events_screen.dart';
import 'package:flood_app/theme/app_theme.dart';
import 'package:flood_core/flood_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

class FakeFloods implements FloodEventSource {
  FakeFloods({this.ago, this.list = const [], this.fail = false});
  Duration? ago;
  final List<FloodEvent> list;
  final bool fail;
  @override
  Future<List<FloodEvent>> events() async => list;
  @override
  Future<DateTime?> lastChecked() async {
    if (fail) throw Exception('no internet');
    return ago == null ? null : DateTime.now().subtract(ago!);
  }
}

void main() {
  Future<void> open(WidgetTester t, FakeFloods floods, {Size size = const Size(390, 844), double scale = 1}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final app = TestApp(floodEvents: floods, liveData: true);
    await t.pumpWidget(AppScope(
      controller: app.controller,
      child: MaterialApp(
        theme: buildTheme(highContrast: false, large: scale > 1),
        builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
        home: const FloodEventsScreen(),
      ),
    ));
    await t.pumpAndSettle();
  }

  final none = find.text('No floods reported by JKR right now.');
  final banner = find.byKey(const ValueKey('amber-banner'));
  final flood = FloodEvent(id: 7, occurredAt: DateTime.now().subtract(const Duration(days: 3)), road: 'JALAN 2 RTB');

  testWidgets('a recent check shows its time and no warning', (t) async {
    await open(t, FakeFloods(ago: const Duration(hours: 15)));
    expect(find.textContaining('Last checked'), findsOneWidget);
    expect(banner, findsNothing);
    expect(none, findsOneWidget);
    expect(find.text('Ongoing (0)'), findsOneWidget);
  });

  testWidgets('after a day without a check it warns and never says there are no floods', (t) async {
    await open(t, FakeFloods(ago: const Duration(hours: 25)));
    expect(find.descendant(of: banner, matching: find.byIcon(Icons.warning_amber_rounded)), findsOneWidget);
    expect(find.textContaining('may be out of date. Last checked'), findsOneWidget);
    expect(none, findsNothing);
    expect(find.text('Ongoing'), findsOneWidget);
  });

  testWidgets('known floods stay listed under the warning', (t) async {
    await open(t, FakeFloods(ago: const Duration(days: 3), list: [flood]));
    expect(banner, findsOneWidget);
    expect(find.byKey(const ValueKey('flood-7')), findsOneWidget);
  });

  testWidgets('a database where the JKR logger never ran says so', (t) async {
    await open(t, FakeFloods());
    expect(find.textContaining('have not been checked yet'), findsOneWidget);
    expect(none, findsNothing);
  });

  testWidgets('a failed check time shows the load error, not an empty list', (t) async {
    await open(t, FakeFloods(ago: Duration.zero, fail: true));
    expect(find.textContaining('Could not load flood reports'), findsOneWidget);
    expect(none, findsNothing);
  });

  testWidgets('pulling down reads the check time again', (t) async {
    final floods = FakeFloods(ago: const Duration(days: 3));
    await open(t, floods);
    floods.ago = Duration.zero;
    await t.drag(find.byType(ListView), const Offset(0, 600));
    await t.pumpAndSettle();
    expect(banner, findsNothing);
    expect(none, findsOneWidget);
  });

  testWidgets('the warning fits a small phone at twice the text size', (t) async {
    await open(t, FakeFloods(ago: const Duration(days: 3)), size: const Size(320, 568), scale: 2);
    expect(t.takeException(), isNull);
  });
}
