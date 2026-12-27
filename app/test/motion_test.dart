// Small movements finish, follow the reduce-motion setting, and the river trend uses measured readings only.
import 'package:flood_core/flood_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Table;

import 'package:flood_app/app/app_controller.dart';
import 'package:flood_app/app/sample_data.dart';
import 'package:flood_app/screens/centres/route_screen.dart';
import 'package:flood_app/theme/app_theme.dart';
import 'package:flood_app/widgets/common.dart';
import 'helpers.dart';

Widget _wrap(Widget child, {bool still = false}) => MaterialApp(
      theme: buildTheme(highContrast: false),
      home: MediaQuery(data: MediaQueryData(disableAnimations: still), child: Scaffold(body: child)),
    );

class _FallingForecast implements ForecastSource {
  @override
  Future<String> fetch() async => (await SampleForecastSource().fetch())
      .replaceFirst(RegExp(r'"predicted_level_m":8\.35,"low_m":8\.15'), '"predicted_level_m":7.60,"low_m":7.50');
}

void main() {
  testWidgets('Centres river arrow follows the measured rise, not a predicted fall', (tester) async {
    final app = TestApp(forecastSource: _FallingForecast());
    await app.start(tester);
    expect(app.controller.forecastFor('JHR-SEGKECIL')!.trend, Trend.falling);
    await openTab(tester, 'Centres');
    await tapIt(tester, find.text('River'));
    expect(find.text('8.00\u00A0m\u00A0↑'), findsOneWidget);
  });

  testWidgets('Home and Station show a measured rise, and nothing for a small change', (tester) async {
    final app = TestApp();
    await app.start(tester);
    final c = app.controller;
    // Practice data: rose 0.07 m in the last hour
    expect(c.riverChangeFor(c.statusOf('JHR-AWAT')!), 0.07);
    final tile = find.descendant(of: find.byKey(const ValueKey('area-card-JHR-AWAT')), matching: find.text('rising'));
    expect(tile, findsOneWidget);
    await tapIt(tester, tile);
    expect(find.byKey(const ValueKey('station-trend')), findsOneWidget);
    for (final s in c.statuses) {
      final v = c.riverChangeFor(s);
      if (v != null) expect(v.abs(), greaterThanOrEqualTo(0.05), reason: s.station.id);
    }
  });

  testWidgets('with live data a practice forecast gives no trend', (tester) async {
    final app = TestApp(liveData: true);
    await app.start(tester);
    expect(app.controller.riverChangeFor(app.controller.statusOf('JHR-AWAT')!), isNull);
    expect(find.byType(RiverTrend), findsNothing);
  });

  testWidgets('a pressed card shrinks slightly and goes back', (tester) async {
    await tester.pumpWidget(_wrap(AppCard(onTap: () {}, child: const Text('Card'))));
    double scale() => tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale;
    final g = await tester.startGesture(tester.getCenter(find.text('Card')));
    await tester.pump(const Duration(milliseconds: 150));
    expect(scale(), 0.995);
    await g.up();
    await tester.pumpAndSettle();
    expect(scale(), 1);
  });

  testWidgets('loading shapes fade to content once, or swap at once with reduced motion', (tester) async {
    Widget page(bool loading) => LoadingFade(loading: loading, child: loading ? const Text('Loading') : const Text('Ready'));
    await tester.pumpWidget(_wrap(page(true)));
    await tester.pumpWidget(_wrap(page(false)));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Loading'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('Loading'), findsNothing);

    await tester.pumpWidget(_wrap(page(true), still: true));
    await tester.pumpAndSettle();
    await tester.pumpWidget(_wrap(page(false), still: true));
    await tester.pump();
    await tester.pump();
    expect(find.text('Loading'), findsNothing);
  });

  testWidgets('a chart fades in once and tab switches follow reduced motion', (tester) async {
    double opacity() => tester.widget<Opacity>(find.descendant(of: find.byType(FadeInOnce), matching: find.byType(Opacity))).opacity;
    await tester.pumpWidget(_wrap(const FadeInOnce(child: Text('Chart'))));
    expect(opacity(), 0);
    await tester.pumpAndSettle();
    expect(opacity(), 1);
    await tester.pumpWidget(_wrap(const FadeInOnce(child: Text('New chart'))));
    expect(opacity(), 1, reason: 'no second fade when the data changes');

    final app = TestApp();
    await app.start(tester);
    for (final still in [false, true]) {
      await tester.pumpWidget(AppScope(
          controller: app.controller,
          child: _wrap(PillSegments<int>(values: const [1, 2], selected: 1, label: (v) => '$v', onChanged: (_) {}), still: still)));
      expect(tester.widget<AnimatedContainer>(find.byType(AnimatedContainer).first).duration,
          still ? Duration.zero : const Duration(milliseconds: 200));
    }
  });

  testWidgets('route steps still show in order at large text', (tester) async {
    final app = TestApp(settings: {'textSize': 'large'});
    await app.start(tester);
    final centre = app.controller.centres.first.point;
    tester.state<NavigatorState>(find.byType(Navigator).first).push(MaterialPageRoute<void>(builder: (_) => RouteScreen(centre: centre)));
    await tester.pumpAndSettle();
    await reveal(tester, find.byKey(const ValueKey('step-0')));
    expect(tester.getTopLeft(find.byKey(const ValueKey('step-0'))).dy, lessThan(tester.getTopLeft(find.byKey(const ValueKey('step-1'))).dy));
    expect(tester.takeException(), isNull);
  });
}
