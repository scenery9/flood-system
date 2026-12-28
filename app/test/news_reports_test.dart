import 'dart:async';

import 'package:flood_app/app/app_controller.dart';
import 'package:flood_app/screens/home/flood_events_screen.dart';
import 'package:flood_app/theme/app_theme.dart';
import 'package:flood_core/flood_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

class FakeNews implements NewsReportSource {
  FakeNews(this.reply);
  Future<NewsList> Function() reply;
  @override
  Future<NewsList> latest() => reply();
}

NewsReport report(int n, {String? title}) => NewsReport(
    url: Uri.parse('https://www.kosmo.com.my/$n'),
    title: title ?? 'Banjir di Meru $n',
    site: 'Kosmo!',
    publishedAt: DateTime.now().subtract(Duration(hours: n)),
    place: 'Meru');

NewsList list(int n, {Duration ago = const Duration(hours: 1)}) =>
    (items: [for (var i = 1; i <= n; i++) report(i)], checked: DateTime.now().subtract(ago));

void main() {
  Future<TestApp> open(WidgetTester t, NewsReportSource? news, {Size size = const Size(390, 1400), double scale = 1, String? language}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final app = TestApp(newsReports: news, liveData: true, settings: {'language': ?language});
    await app.controller.init();
    await t.pumpWidget(AppScope(
      controller: app.controller,
      child: MaterialApp(
        theme: buildTheme(highContrast: false, large: scale > 1),
        builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
        home: const FloodEventsScreen(),
      ),
    ));
    return app;
  }

  final notConfirmed = find.byKey(const ValueKey('news-not-confirmed'));

  testWidgets('a headline shows its place, site and age, and the whole row opens the article', (t) async {
    final app = await open(t, FakeNews(() async => list(1)));
    await t.pumpAndSettle();
    expect(find.text('Banjir di Meru 1'), findsOneWidget);
    expect(find.text('Near Meru, Kosmo!, 1 h ago'), findsOneWidget);
    expect(notConfirmed, findsOneWidget);
    await t.tap(find.byKey(const ValueKey('news-https://www.kosmo.com.my/1')));
    await t.pumpAndSettle();
    expect(app.opener.opened.last, Uri.parse('https://www.kosmo.com.my/1'));
  });

  testWidgets('a long list starts short and opens in place', (t) async {
    await open(t, FakeNews(() async => list(6)));
    await t.pumpAndSettle();
    expect(find.text('Banjir di Meru 5'), findsNothing);
    await t.tap(find.text('Show all (6)'));
    await t.pumpAndSettle();
    expect(find.text('Banjir di Meru 6'), findsOneWidget);
    expect(find.byKey(const ValueKey('news-show-all')), findsNothing);
  });

  testWidgets('no news is only claimed after a recent check', (t) async {
    await open(t, FakeNews(() async => list(0)));
    await t.pumpAndSettle();
    expect(find.textContaining('No news of floods near a river station'), findsOneWidget);
    await open(t, FakeNews(() async => list(0, ago: const Duration(days: 2))));
    await t.pumpWidget(const SizedBox());
    await open(t, FakeNews(() async => list(0, ago: const Duration(days: 2))));
    await t.pumpAndSettle();
    expect(find.textContaining('No news of floods'), findsNothing);
    expect(find.text('News has not been checked in the last day.'), findsOneWidget);
  });

  testWidgets('news that cannot be loaded leaves the JKR floods in place', (t) async {
    await open(t, FakeNews(() async => throw Exception('no internet')));
    await t.pumpAndSettle();
    expect(find.textContaining('Could not load news reports'), findsOneWidget);
    expect(find.byKey(const ValueKey('flood-1')), findsOneWidget);
  });

  testWidgets('while loading it never says there is no news', (t) async {
    final wait = Completer<NewsList>();
    await open(t, FakeNews(() => wait.future));
    await t.pump(const Duration(milliseconds: 300));
    expect(notConfirmed, findsOneWidget);
    expect(find.textContaining('No news of floods'), findsNothing);
    wait.complete(list(1));
    await t.pumpAndSettle();
    expect(find.text('Banjir di Meru 1'), findsOneWidget);
  });

  testWidgets('no news section without Supabase or under Settled', (t) async {
    await open(t, null);
    await t.pumpAndSettle();
    expect(find.text('News reports'), findsNothing);
    await t.pumpWidget(const SizedBox());
    await open(t, FakeNews(() async => list(1)));
    await t.pumpAndSettle();
    await t.tap(find.textContaining('Settled ('));
    await t.pumpAndSettle();
    expect(find.text('News reports'), findsNothing);
  });

  testWidgets('it fits a small phone at twice the text size', (t) async {
    final long = report(1, title: 'Flash floods leave vehicles stranded and traffic snarled in many parts of Klang and Shah Alam this evening');
    await open(t, FakeNews(() async => (items: [long, ...list(5).items], checked: DateTime.now())), size: const Size(320, 2600), scale: 2);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });
}
