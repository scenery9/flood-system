import 'dart:convert';
import 'dart:io';

import 'package:altcha_lib/algorithms.dart' show adaptiveDeriveKey;
import 'package:altcha_lib/altcha_lib.dart' show createChallenge;
import 'package:flood_core/flood_core.dart';
import 'package:flood_core/src/services/robot_check.dart';
import 'package:test/test.dart';

const config = SupabaseConfig(url: 'https://demo.supabase.co', publishableKey: 'sb_publishable_test');

void main() {
  final keys = jsonDecode(File('test/fixtures/signed/keys.json').readAsStringSync()) as Map;
  final trusted = {'test-2026-1': keys['test_public_key'] as String};
  final text = File('test/fixtures/signed/warning_card.txt').readAsStringSync().trim();
  final measured = DateTime.utc(2026, 12, 28, 2);

  group('Warning card made by ml/flood_ml/sign.py', () {
    Future<WarningCardProblem> refused(String t, {DateTime? now, Map<String, String>? keys}) async {
      try {
        await WarningCard.open(t, now: now ?? measured, trustedKeys: keys ?? trusted);
      } on WarningCardException catch (e) {
        return e.problem;
      }
      fail('the card was accepted');
    }

    test('a real card opens, with no internet used', () async {
      final c = await WarningCard.open(text, now: measured.add(const Duration(hours: 2)), trustedKeys: trusted);
      expect((c.stationName, c.levelM, c.level, c.nextLevelM, c.next), ('TAMAN SRI MUDA', 4.51, RiskLevel.alert, 5.03, RiskLevel.danger));
      expect(c.measuredAt, measured);
      expect(c.worst, RiskLevel.danger);
    });

    test('a changed card is refused', () async {
      final body = utf8.decode(base64Url.decode(base64Url.normalize(text.split('.')[0])));
      final fake = base64Url.encode(utf8.encode(body.replaceFirst('"r":1', '"r":3'))).replaceAll('=', '');
      expect(await refused('$fake.${text.split('.')[1]}'), WarningCardProblem.notReal);
    });

    test('another key, a missing signature or rubbish is refused', () async {
      expect(await refused(text, keys: {'test-2026-1': keys['attacker_public_key'] as String}), WarningCardProblem.notReal);
      expect(await refused(text, keys: {'other': keys['test_public_key'] as String}), WarningCardProblem.notReal);
      for (final t in ['', 'x', text.split('.')[0], '$text.x', '....']) {
        expect(await refused(t), WarningCardProblem.notReal, reason: t);
      }
    });

    test('a forecast.json signature cannot be used for a card', () async {
      final sig = (jsonDecode(File('test/fixtures/signed/forecast.json.sig').readAsStringSync()) as Map)['signature'] as String;
      final body = base64Url.encode(File('test/fixtures/signed/forecast.json').readAsBytesSync());
      expect(await refused('$body.${base64Url.encode(base64.decode(sig))}'), WarningCardProblem.notReal);
    });

    test('older than 3 hours, or from the future, is refused', () async {
      expect(await refused(text, now: measured.add(const Duration(hours: 3, seconds: 1))), WarningCardProblem.tooOld);
      expect(await refused(text, now: measured.subtract(const Duration(hours: 1))), WarningCardProblem.wrongTime);
    });

    test('the link carries the card after #, and other links are ignored', () {
      final web = Uri.parse('https://scenery9.github.io/join/');
      final link = Uri(scheme: 'https', host: web.host, path: '/warning/', fragment: 'c=$text');
      expect(WarningCard.inLink(link), text);
      expect(WarningCard.inLink(Uri.parse('floodready://warning/#c=$text')), text);
      expect(WarningCard.inLink(Uri.parse('https://scenery9.github.io/join/#code=abc')), isNull);
    });

    test('practice forecasts never carry a card to share', () async {
      String file({required bool practice}) => jsonEncode({
            'schema': 2, 'generated_at': '2026-12-28T02:10:00Z', 'horizon_hours': 3, 'is_practice_data': practice,
            'stations': [
              {'station_id': 'S', 'based_on': '2026-12-28T02:00:00Z', 'current_level_m': 4.5, 'predicted_level_m': 5.0,
               'low_m': 4.9, 'high_m': 5.1, 'factors': <Object>[], 'card': text}
            ]
          });
      final s = const RiskCalculator().assess(Station(id: 'S', name: 'S', state: 'Selangor', district: 'KLANG'), null, now: measured);
      for (final practice in [true, false]) {
        final f = await ForecastService(source: _Text(file(practice: practice)), clock: () => measured.add(const Duration(minutes: 15))).load([s]);
        expect(f.forecasts['S']!.card, practice ? isNull : text);
      }
    });
  });

  group('Hidden robot check', () {
    test('solves an ALTCHA puzzle and sends the answer with the headcount', () async {
      final sent = <(String, Map<String, Object?>)>[];
      final puzzle = await createChallenge(algorithm: 'SHA-256', cost: 50, counter: 60, deriveKey: adaptiveDeriveKey);
      final service = FamilyService(
          rpc: (name, args) async {
            sent.add((name, args));
            return name == 'robot_puzzle' ? jsonDecode(jsonEncode(puzzle.toJson())) : {'status': 'registered', 'headcount': null};
          },
          readLocations: () async => [],
          keyStore: InMemorySettingsStore());
      await service.register(memberIds: ['a']);
      final robot = (sent.last.$2['p'] as Map)['robot'] as Map;
      expect(sent.last.$1, 'submit_family_headcount');
      expect(robot['nonce'], puzzle.parameters.nonce);
      expect(robot['answer'], startsWith(puzzle.parameters.keyPrefix));
    });

    test('a server without the check still works, other problems are not hidden', () async {
      expect(await solveRobotCheck((_, __) async => throw SupabaseException('no function', status: 404)), isNull);
      expect(solveRobotCheck((_, __) async => throw SupabaseException('Could not reach the server')), throwsA(isA<SupabaseException>()));
    });
  });

  test('a crowded centre is read from both check-in replies', () {
    final at = DateTime.now().toIso8601String();
    final row = {'total': 4, 'babies': 0, 'elderly': 0, 'reduced_mobility': 0, 'status': 'on_the_way', 'updated_at': at, 'expires_at': at};
    expect(MyHeadcount.fromJson({...row, 'crowded': true})!.crowded, isTrue);
    expect(MyHeadcount.fromJson(row)!.crowded, isFalse);
    expect(FamilyCheckIn.fromJson({...row, 'crowded': true})!.crowded, isTrue);
  });

  group('Staff passkeys', () {
    late List<(String, Map<String, String>, Map<String, dynamic>)> calls;
    late LiveStaff staff;
    late bool active;
    setUp(() {
      calls = [];
      active = true;
      staff = LiveStaff(config, (method, uri, {headers = const {}, body}) async {
        calls.add((uri.path, headers, body == null ? {} : jsonDecode(body) as Map<String, dynamic>));
        const session = '{"access_token":"tok","refresh_token":"r","expires_in":3600,"user":{"id":"u1"}}';
        return switch (uri.path) {
          '/auth/v1/token' || '/auth/v1/passkeys/authentication/verify' => const HttpReply(200, session),
          '/auth/v1/passkeys/authentication/options' => const HttpReply(200, '{"challenge_id":"c1","options":{"challenge":"abc","rpId":"x"}}'),
          '/auth/v1/passkeys/registration/options' =>
            const HttpReply(200, '{"challenge_id":"c2","options":{"challenge":"abc","user":{"id":"u1","name":"","displayName":""}}}'),
          '/auth/v1/passkeys/registration/verify' => const HttpReply(200, '{"id":"p1","created_at":"2026-12-28T00:00:00Z"}'),
          '/rest/v1/staff_profiles' => HttpReply(200, jsonEncode([
              {'id': 'u1', 'full_name': 'Aina', 'username': 'aina', 'role': 'coordinator', 'assigned_district': 'KLANG', 'assigned_resource_point_id': null, 'active': active}
            ])),
          _ => const HttpReply(200, '[]'),
        };
      });
    });

    test('signs in with the phone answer, and needs no password', () async {
      final s = await staff.signInWithPasskey((o) async => {'id': 'cred', 'for': o['challenge']});
      expect(s.account.username, 'aina');
      final verify = calls.firstWhere((c) => c.$1.endsWith('authentication/verify')).$3;
      expect(verify, {'challenge_id': 'c1', 'credential': {'id': 'cred', 'for': 'abc'}});
      expect(calls.any((c) => c.$1 == '/auth/v1/token'), isFalse);
    });

    test('a switched-off account cannot use its passkey', () async {
      active = false;
      await expectLater(staff.signInWithPasskey((o) async => {}), throwsA(isA<PermissionDeniedException>()));
      expect(staff.session, isNull);
    });

    test('adding one uses the signed-in session and names the account', () async {
      await staff.signIn('aina', 'Passw0rd!');
      Map<String, dynamic>? shown;
      await staff.addPasskey((o) async {
        shown = o;
        return {'id': 'cred'};
      });
      expect((shown!['user'] as Map)['name'], 'aina');
      expect(calls.last.$1, '/auth/v1/passkeys/registration/verify');
      expect(calls.last.$2['Authorization'], 'Bearer tok');
    });
  });
}

class _Text implements ForecastSource {
  _Text(this.body);
  final String body;
  @override
  Future<String> fetch() async => body;
}
