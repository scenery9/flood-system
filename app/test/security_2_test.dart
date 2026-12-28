// Encrypted phone storage, staff lock and fingerprint, shared warnings, crowded note and "Delete my data"
import 'dart:convert';

// ignore: depend_on_referenced_packages
import 'package:cryptography/cryptography.dart';
import 'package:flood_app/screens/centres/headcount_screen.dart';
import 'package:flood_app/screens/home/warning_card_screen.dart';
import 'package:flood_app/screens/staff/staff_lock_screen.dart';
import 'package:flood_app/security/phone_settings_store.dart';
import 'package:flood_app/security/staff_passkeys.dart';
import 'package:flood_core/flood_core.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Table;
import 'package:qr_flutter/qr_flutter.dart';

import 'helpers.dart';
import 'live_updates_test.dart' show FakeSupabase;

/// Memory copy of the phone's encrypted store that can be broken on purpose
class FakeSecure implements FlutterSecureStorage {
  final data = <String, String>{};
  bool broken = false;
  bool forgets = false;

  @override
  dynamic noSuchMethod(Invocation i) {
    if (broken) return Future<String?>.error(StateError('key store'));
    final key = i.namedArguments[#key] as String;
    if (i.memberName == #write) {
      if (!forgets) data[key] = i.namedArguments[#value] as String;
      return Future<void>.value();
    }
    return Future<String?>.value(data[key]);
  }
}

class FakePasskeys implements StaffPasskeys {
  int made = 0;
  bool cancel = false;
  @override
  Future<bool> available() async => true;
  @override
  Future<Map<String, dynamic>> create(Map<String, dynamic> options) async {
    if (cancel) throw PasskeyCancelled();
    made++;
    return {'id': 'cred'};
  }

  @override
  Future<Map<String, dynamic>> use(Map<String, dynamic> options) async => {'id': 'cred'};
}

Future<(String, Map<String, String>)> signCard(DateTime measured, {String station = 'JHR-AWAT', String name = 'Kg. Awat', int now = 3, int next = 3}) async {
  final pair = await Ed25519().newKeyPairFromSeed(List.filled(32, 7));
  final body = utf8.encode(jsonEncode({
    'k': 'test', 's': station, 'n': name, 't': measured.millisecondsSinceEpoch ~/ 1000, 'm': 9.12, 'r': now, 'p': 9.4, 'f': next,
  }));
  final sig = await Ed25519().sign([...utf8.encode(warningCardPrefix), ...body], keyPair: pair);
  String b64(List<int> b) => base64Url.encode(b).replaceAll('=', '');
  return ('${b64(body)}.${b64(sig.bytes)}', {'test': base64.encode((await pair.extractPublicKey()).bytes)});
}

void main() {
  group('Encrypted phone storage', () {
    test('old plain values move over once and nothing is lost', () async {
      final plain = InMemorySettingsStore({'key': 'secret', 'v': '1'}), secure = FakeSecure();
      final s = SecureSettingsStore('family_key', secure: secure, plain: plain);
      expect(await s.load(), {'key': 'secret', 'v': '1'});
      expect(await plain.load(), isEmpty);
      expect(await s.load(), {'key': 'secret', 'v': '1'});
      await s.save({});
      expect(await s.load(), isEmpty);
    });

    for (final (name, setUpFault) in [
      ('a broken key store', (FakeSecure f) => f.broken = true),
      ('a store that does not keep the value', (FakeSecure f) => f.forgets = true),
    ]) {
      test('$name keeps the old copy, and a later start moves it', () async {
        final plain = InMemorySettingsStore({'key': 'secret'}), secure = FakeSecure();
        setUpFault(secure);
        final s = SecureSettingsStore('family_key', secure: secure, plain: plain);
        expect(await s.load(), {'key': 'secret'});
        expect(await plain.load(), {'key': 'secret'});
        await s.save({'key': 'newer'});
        secure
          ..broken = false
          ..forgets = false;
        expect(await s.load(), {'key': 'newer'});
        expect(await plain.load(), isEmpty);
      });
    }

    test('a broken key store with nothing old never stops the app', () async {
      expect(await SecureSettingsStore('k', secure: FakeSecure()..broken = true, plain: InMemorySettingsStore()).load(), isEmpty);
    });
  });

  group('Staff lock and fingerprint', () {
    Future<TestApp> signIn(WidgetTester tester, FakeSupabase server, {FakePhoneLock? phone, FakePasskeys? keys}) async {
      final t = TestApp(
          liveData: true, phone: phone, passkeys: keys, centreChanges: server.changes,
          staff: LiveStaff(FakeSupabase.config, (method, uri, {headers = const {}, body}) async {
            if (uri.path.contains('passkeys')) {
              return HttpReply(200, uri.path.endsWith('options')
                  ? '{"challenge_id":"c","options":{"challenge":"abc"}}'
                  : '{"access_token":"t","refresh_token":"r","expires_in":3600,"user":{"id":"u1"}}');
            }
            return server.send(method, uri, headers: headers, body: body);
          }));
      await t.start(tester);
      await openStaff(tester);
      await tester.enterText(find.byKey(const ValueKey('staff-username')), 'admin1');
      await tester.enterText(find.byKey(const ValueKey('staff-password')), 'Admin1@123');
      await tapIt(tester, find.byKey(const ValueKey('staff-sign-in')));
      expect(find.byKey(const ValueKey('staff-sign-out')), findsOneWidget);
      return t;
    }

    testWidgets('15 minutes without a touch locks every staff page, and the fingerprint opens it', (tester) async {
      final phone = FakePhoneLock(pass: false);
      await signIn(tester, FakeSupabase(), phone: phone);
      await tester.pump(const Duration(minutes: 14));
      await tester.tap(find.text('Relief centre admin')); // a touch starts the time again
      await tester.pump(const Duration(minutes: 14));
      expect(find.byType(StaffLockScreen), findsNothing);
      await tester.pump(const Duration(minutes: 1));
      await tester.pumpAndSettle();
      expect(find.byType(StaffLockScreen), findsOneWidget);
      await tapIt(tester, find.byKey(const ValueKey('staff-unlock')));
      expect(find.byType(StaffLockScreen), findsOneWidget, reason: 'the fingerprint did not match');
      phone.pass = true;
      await tapIt(tester, find.byKey(const ValueKey('staff-unlock')));
      expect(find.byType(StaffLockScreen), findsNothing);
      expect(find.byKey(const ValueKey('staff-sign-out')), findsOneWidget);
    });

    testWidgets('the lock page fits a small phone with large text', (tester) async {
      final t = await signIn(tester, FakeSupabase());
      tester.view.physicalSize = const Size(360, 640) * tester.view.devicePixelRatio;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      Navigator.of(tester.element(find.byType(Scaffold).first)).popUntil((r) => r.isFirst);
      Navigator.of(tester.element(find.byType(Scaffold).first))
          .push(MaterialPageRoute<void>(builder: (_) => StaffLockScreen(phone: t.phone)));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('staff-lock-sign-out')));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a phone with no screen lock signs out instead', (tester) async {
      final t = await signIn(tester, FakeSupabase(), phone: FakePhoneLock(state: PhoneLock.notSetUp));
      await tester.pump(LiveStaff.idleLimit);
      await tester.pumpAndSettle();
      await tapIt(tester, find.byKey(const ValueKey('staff-unlock')));
      expect(find.byKey(const ValueKey('staff-password')), findsOneWidget);
      expect(t.controller.deps.staff!.session, isNull);
    });

    testWidgets('leaving the page does not skip the lock', (tester) async {
      final t = await signIn(tester, FakeSupabase());
      await tester.pageBack();
      await tester.pumpAndSettle();
      t.controller.deps.staff!.lastUsed = DateTime.now().subtract(const Duration(minutes: 16));
      await openStaff(tester);
      expect(find.byType(StaffLockScreen), findsOneWidget);
    });

    testWidgets('fingerprint is offered after a password sign-in, then used next time', (tester) async {
      final keys = FakePasskeys()..cancel = true;
      await signIn(tester, FakeSupabase(), keys: keys);
      final add = find.byKey(const ValueKey('staff-add-fingerprint'));
      await tapIt(tester, add);
      expect(find.text('Use fingerprint next time'), findsOneWidget, reason: 'cancelled, so it can be tried again');
      keys.cancel = false;
      await tapIt(tester, add);
      expect(find.text('Fingerprint is ready'), findsOneWidget);
      expect(keys.made, 1);
      await tapIt(tester, find.byKey(const ValueKey('staff-sign-out')));
      await tapIt(tester, find.byKey(const ValueKey('staff-fingerprint')));
      expect(find.byKey(const ValueKey('staff-sign-out')), findsOneWidget);
      expect(add, findsNothing);
    });
  });

  group('Shared warnings', () {
    Future<void> show(WidgetTester tester, String card, Map<String, String> keys) async {
      final t = TestApp(cardKeys: keys, inviteTapToJoin: true);
      await t.start(tester);
      Navigator.of(tester.element(find.byType(Scaffold).first)).push(MaterialPageRoute<void>(builder: (_) => WarningCardScreen(card: card)));
      await tester.pumpAndSettle();
    }

    testWidgets('a real one shows the level as icon and word, and can be passed on as a QR code', (tester) async {
      final (card, keys) = (await tester.runAsync(() => signCard(DateTime.now().subtract(const Duration(minutes: 20)), now: 2)))!;
      await show(tester, card, keys);
      expect(find.byKey(const ValueKey('warning-real')), findsOneWidget);
      expect(find.text('Kg. Awat'), findsOneWidget);
      expect(find.text('Danger'), findsOneWidget);
      expect(find.byIcon(Icons.dangerous), findsOneWidget);
      await tapIt(tester, find.byKey(const ValueKey('warning-pass-on')));
      expect(find.byType(QrImageView), findsOneWidget);
      expect(QrCode.fromData(data: 'https://scenery9.github.io/warning/#c=$card', errorCorrectLevel: QrErrorCorrectLevel.L).moduleCount,
          lessThanOrEqualTo(69), reason: 'small enough to scan at 240 px');
    });

    testWidgets('a fake and an old one are refused with the reason', (tester) async {
      final (card, keys) = (await tester.runAsync(() => signCard(DateTime.now().subtract(const Duration(hours: 4)))))!;
      await show(tester, card, keys);
      expect(find.text('This warning is out of date'), findsOneWidget);
      expect(find.byKey(const ValueKey('warning-pass-on')), findsNothing);
      await show(tester, card, trustedForecastKeys);
      expect(find.text('Not a real FloodReady warning'), findsOneWidget);
      expect(find.byKey(const ValueKey('warning-pass-on')), findsNothing);
    });

    testWidgets('without internet, Home still offers the saved warnings that are not too old', (tester) async {
      final (fresh, keys) = (await tester.runAsync(() => signCard(DateTime.now().subtract(const Duration(minutes: 30)))))!;
      final (old, _) = (await tester.runAsync(() => signCard(DateTime.now().subtract(const Duration(hours: 5)), station: 'OLD')))!;
      final t = TestApp(cardKeys: keys, cards: {'JHR-AWAT': fresh, 'OLD': old}, repository: _Offline());
      await t.start(tester);
      expect(find.byKey(const ValueKey('saved-warning-OLD')), findsNothing);
      await tapIt(tester, find.byKey(const ValueKey('saved-warning-JHR-AWAT')));
      expect(find.byKey(const ValueKey('warning-real')), findsOneWidget);
      expect(find.byKey(const ValueKey('warning-pass-on')), findsNothing, reason: 'the website is not online');
    });
  });

  testWidgets('a crowded centre tells the family when the place is confirmed', (tester) async {
    final t = TestApp();
    await t.start(tester);
    final centre = t.controller.centres.first.point;
    final now = DateTime.now();
    t.controller.headcount = MyHeadcount(
        total: 4, babies: 0, elderly: 0, reducedMobility: 0, needs: {}, status: HeadcountStatus.onTheWay, updatedAt: now,
        expiresAt: now.add(const Duration(hours: 6)), centreId: centre.id, centreName: centre.name, crowded: true);
    Navigator.of(tester.element(find.byType(Scaffold).first)).push(MaterialPageRoute<void>(builder: (_) => HeadcountScreen(centre: centre)));
    await tester.pumpAndSettle();
    await tapIt(tester, find.text('Not now')); // household lock question
    expect(find.textContaining('Your place is confirmed when staff check you in'), findsOneWidget);
    expect(find.textContaining('Your places are held'), findsNothing);
  });

  group('Delete my data', () {
    testWidgets('nothing happens until OK, then server and phone are both cleared', (tester) async {
      var calls = 0;
      final t = TestApp(deleteAccount: () async => calls++);
      await t.start(tester);
      await t.contactStore.save({'phone': '0123456789'});
      await openTab(tester, 'More');
      await tapIt(tester, find.byKey(const ValueKey('delete-my-data')));
      expect(calls, 0);
      await tester.tap(find.byKey(const ValueKey('result-undo')));
      await tester.pumpAndSettle();
      await closeResult(tester);
      expect(calls, 0);
      expect(t.controller.profile, isNotNull);

      await tapIt(tester, find.byKey(const ValueKey('delete-my-data')));
      await closeResult(tester);
      expect(calls, 1);
      expect(find.text('Your data is deleted.'), findsOneWidget);
      expect(t.controller.profile, isNull);
      for (final s in [t.profileStore, t.contactStore, t.progressStore, t.reportsStore]) {
        expect(await s.load(), isEmpty);
      }
      expect(await t.followedStore.load(), isEmpty);
      await closeResult(tester);
    });

    testWidgets('when the server refuses, the phone keeps everything', (tester) async {
      final t = TestApp(deleteAccount: () async => throw SupabaseException('Ask the staff to check you out first', status: 400));
      await t.start(tester);
      await openTab(tester, 'More');
      await tapIt(tester, find.byKey(const ValueKey('delete-my-data')));
      await closeResult(tester);
      expect(find.text('Ask the staff to check you out first'), findsOneWidget);
      expect(t.controller.profile, isNotNull);
      await closeResult(tester);
    });
  });
}

Future<void> openStaff(WidgetTester tester) async {
  await openTab(tester, 'More');
  await reveal(tester, find.byKey(const ValueKey('more-staff')));
  for (var i = 0; i < 5; i++) {
    await tester.tap(find.byKey(const ValueKey('more-staff')));
    await tester.pump(const Duration(milliseconds: 50));
  }
  await tester.pumpAndSettle();
}

class _Offline implements StationRepository {
  @override
  Future<List<Station>> getStations() async => throw StateError('no internet');
  @override
  Future<Map<String, StationReading>> getLatestReadings() async => throw StateError('no internet');
}
