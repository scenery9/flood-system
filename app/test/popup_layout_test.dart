import 'package:flood_app/theme/app_theme.dart';
import 'package:flood_app/widgets/result_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

void main() {
  Future<void> show(WidgetTester t, String yes, String no, {double scale = 1, String title = 'Saved', Size size = const Size(360, 640)}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(highContrast: false, large: scale > 1),
      builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
      home: PopupFrame(
          title: title,
          primary: PopupAction(yes, () {}, key: const ValueKey('yes')),
          secondary: PopupAction(no, () {}, key: const ValueKey('no'))),
    ));
  }

  Rect at(WidgetTester t, String k) => t.getRect(find.byKey(ValueKey(k)));

  testWidgets('short buttons sit side by side, main one on the right, same width', (t) async {
    await show(t, 'OK', 'Undo');
    expect(at(t, 'no').right, lessThan(at(t, 'yes').left));
    expect(at(t, 'no').top, at(t, 'yes').top);
    expect(at(t, 'no').width, closeTo(at(t, 'yes').width, 0.1));
  });

  testWidgets('long buttons stack, main one on top, and stay at least 48 high', (t) async {
    await show(t, 'Change location now', 'Close');
    expect(at(t, 'yes').bottom, lessThan(at(t, 'no').top));
    expect(at(t, 'no').height, greaterThanOrEqualTo(48));
  });

  testWidgets('long text at twice the size on a small phone scrolls, with the buttons still on screen', (t) async {
    await show(t, 'Cuba lagi', 'Batal semula', scale: 2, title: 'Not saved. ' * 30, size: const Size(320, 568));
    expect(t.takeException(), isNull);
    expect(at(t, 'no').bottom, lessThan(568));
  });

  testWidgets('a held change is sent only by OK; Undo, X and back cancel it', (t) async {
    await TestApp().start(t);
    final page = t.element(find.byType(Scaffold).first);
    Future<(bool, int)> run(Future<void> Function() leave) async {
      var sent = 0;
      final done = holdAndShow(page, send: () async => sent++, done: 'You will leave the family.');
      await t.pumpAndSettle();
      await leave();
      await t.pumpAndSettle();
      final ok = find.byKey(const ValueKey('result-ok'));
      if (ok.evaluate().isNotEmpty) await t.tap(ok); // Undo first shows "Cancelled"
      await t.pumpAndSettle();
      return (await done, sent);
    }

    Future<void> tap(String k) => t.tap(find.byKey(ValueKey(k)));
    expect(await run(() => tap('result-ok')), (true, 1));
    expect(await run(() => tap('result-close')), (false, 0));
    expect(await run(() => t.binding.handlePopRoute()), (false, 0));
    expect(await run(() => tap('result-undo')), (false, 0));
  });

  testWidgets('X keeps a change that is already saved', (t) async {
    await TestApp().start(t);
    final page = t.element(find.byType(Scaffold).first);
    final kept = saveAndShow(page, action: () async {}, done: 'Saved.', undo: () async => fail('must not undo'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('result-close')));
    await t.pumpAndSettle();
    expect(await kept, isTrue);
  });
}
