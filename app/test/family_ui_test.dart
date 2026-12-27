// FU1-FU5: family centre recommendation and the Family page, against a stand-in server.
import 'package:flood_app/app/sample_data.dart';
import 'package:flood_app/widgets/app_map.dart';
import 'package:flood_core/flood_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Table;

import 'helpers.dart';

/// Sam (this phone, admin), Mei (has the app), Ah Ma (no phone, wheelchair), Ali (away).
class FakeFamilyServer {
  final calls = <(String, Map<String, Object?>)>[];
  Map<String, Object?>? checkIn;
  bool sharing = false;
  bool joined = false;

  /// False: this phone is not in the family yet (my_family answers null).
  bool inFamily = true;
  String me = 'm1';
  final members = <Map<String, Object?>>[
    {'id': 'm1', 'name': 'Sam', 'role': 'admin', 'age_category': 'adult', 'linked': true, 'is_me': true},
    {'id': 'm2', 'name': 'Mei', 'role': 'member', 'age_category': 'adult', 'linked': true},
    {'id': 'm3', 'name': 'Ah Ma', 'role': 'member', 'age_category': 'elderly', 'linked': false, 'mobility_aid': true},
    {'id': 'm4', 'name': 'Ali', 'role': 'member', 'age_category': 'adult', 'linked': false, 'is_outstation': true},
  ];

  Map<String, Object?> family() => {
        'id': 'g1', 'name': 'Tan family', 'key_version': 1, 'invite_code': me == 'm1' ? 'ABCDEFGHIJKL' : null, 'me': me,
        'members': [
          for (final m in members)
            {
              ...m,
              if (m['id'] == 'm1') 'sharing': sharing,
              if (m['id'] == 'm1' && sharing) 'sharing_expires_at': DateTime.now().add(const Duration(hours: 8)).toIso8601String(),
              if (m['id'] == 'm2') 'can_see_me': sharing,
            }
        ],
        'active_headcount': checkIn,
      };

  Future<Object?> rpc(String name, Map<String, Object?> args) async {
    calls.add((name, args));
    final p = (args['p'] as Map?)?.cast<String, Object?>() ?? const {};
    switch (name) {
      case 'add_family_member':
        members.add({'id': 'm${members.length + 1}', 'name': p['display_name'], 'role': 'member', 'age_category': p['age_category'], 'linked': false});
        return 'm${members.length}';
      case 'set_location_sharing':
        sharing = p['enabled'] == true;
        return family();
      case 'submit_family_headcount':
        final ids = (p['member_ids'] as List).cast<String>();
        checkIn = {
          'total': ids.length + (p['extra_people'] as int), 'status': 'on_the_way', 'centre_id': 'PPS-BULOH',
          'centre_name': 'SK Buloh Kasap', 'allocation_note': 'Assigned to SK Buloh Kasap (4.6 km). Dewan Kg. Awat: full (150 of 150 places taken)',
          'members': [for (final i in ids) {'id': i}], 'registered_by_me': true, 'extra_people': p['extra_people'],
        };
        return {'status': 'registered', 'headcount': checkIn};
      case 'preview_family_invite':
        return {'name': 'Tan family', 'key_version': 1, 'people': members.length, 'already_in': joined,
            'in_other_family': false,
            'unclaimed': [{'id': 'm3', 'name': 'Ah Ma', 'age_category': 'elderly'}]};
      case 'join_family_group':
        joined = inFamily = true;
        me = 'm3';
        members[2]['is_me'] = true;
        members[2]['linked'] = true;
        return family();
      case 'my_family':
        return inFamily ? family() : null;
      case 'set_family_headcount_status':
        checkIn = null;
        return null;
      default:
        return family();
    }
  }

  FamilyService service({FamilyKey? key}) => FamilyService(
      rpc: rpc,
      web: Uri.parse('https://example.github.io/join/'),
      readLocations: () async => const [],
      // [key]: the family key already on this phone.
      keyStore: InMemorySettingsStore(key == null ? {} : {'key': key.toBase64Url(), 'v': '${key.version}'}));

  List<String> get names => [for (final c in calls) c.$1];
  Map<String, Object?> last(String name) => (calls.lastWhere((c) => c.$1 == name).$2['p'] as Map).cast<String, Object?>();
}

Future<void> openFamily(WidgetTester tester) async {
  await openTab(tester, 'Centres');
  await tapIt(tester, find.byKey(const ValueKey('open-family')));
}

void main() {
  group('FU1 Centres: 3 nearest and safest centres for the whole group', () {
    Finder row(String id) => find.byKey(ValueKey('centre-$id'));
    Finder inRow(String id, Finder f) => find.descendant(of: row(id), matching: f);
    testWidgets('family of 4: the full nearest centre goes last; 3 centres listed', (tester) async {
      final app = TestApp(); // household of 4
      await app.start(tester);
      await openTab(tester, 'Centres');
      await reveal(tester, find.byKey(const ValueKey('centre-shortlist')));
      expect(find.text('Room for 4 people'), findsOneWidget);
    // Awat is full, and Buloh is nearer and safer than Seri Segamat whose river is up
      expect(inRow('PPS-BULOH', find.textContaining('Nearest and safest')), findsOneWidget);
      expect(find.textContaining('Less crowded, safer'), findsNothing);
      expect(row('PPS-SEGAMAT'), findsOneWidget);
      expect(row('PPS-AWAT'), findsOneWidget); // filler: full, listed after the two that fit
      expect(row('PPS-JEMENTAH'), findsNothing); // only 3 on the short list
      // Switching picks the other centre for the route and buttons below.
      await tapIt(tester, row('PPS-SEGAMAT'));
      expect(inRow('PPS-SEGAMAT', find.byIcon(Icons.radio_button_checked)), findsOneWidget);
      expect(inRow('PPS-BULOH', find.byIcon(Icons.radio_button_checked)), findsNothing);
    });

    testWidgets('nearest is busy: a second "less crowded, safer" pick to choose instead', (tester) async {
      final t = SampleData.centres() as MemoryTable<EvacuationPoint>;
      await t.put('PPS-BULOH', EvacuationPoint(id: 'PPS-BULOH', name: 'SK Buloh Kasap', location: GeoPoint(2.556, 102.770), capacity: 400, occupancy: 355));
      await t.put('PPS-SEGAMAT', EvacuationPoint(id: 'PPS-SEGAMAT', name: 'SMK Seri Segamat', location: GeoPoint(2.508, 102.818), capacity: 300, isOpen: false));
      await t.put('PPS-JEMENTAH', EvacuationPoint(id: 'PPS-JEMENTAH', name: 'Dewan Jementah', location: GeoPoint(2.450, 102.690), capacity: 250));
      final app = TestApp(centres: t);
      await app.start(tester);
      await openTab(tester, 'Centres');
      await reveal(tester, find.byKey(const ValueKey('centre-shortlist')));
      expect(inRow('PPS-BULOH', find.textContaining('Nearest')), findsOneWidget);
      expect(inRow('PPS-JEMENTAH', find.textContaining('Less crowded, safer')), findsOneWidget);
      await tapIt(tester, row('PPS-JEMENTAH'));
      expect(inRow('PPS-JEMENTAH', find.byIcon(Icons.radio_button_checked)), findsOneWidget);
    });

    testWidgets('a group too big for any open centre gets a clear message', (tester) async {
      final t = SampleData.centres() as MemoryTable<EvacuationPoint>;
      await t.put('PPS-BULOH', EvacuationPoint(id: 'PPS-BULOH', name: 'SK Buloh Kasap', location: GeoPoint(2.556, 102.770), capacity: 400, occupancy: 398));
      await t.put('PPS-SEGAMAT', EvacuationPoint(id: 'PPS-SEGAMAT', name: 'SMK Seri Segamat', location: GeoPoint(2.508, 102.818), capacity: 300, occupancy: 298));
      final app = TestApp(centres: t);
      await app.start(tester);
      await openTab(tester, 'Centres');
      await reveal(tester, find.byKey(const ValueKey('centre-shortlist')));
      expect(find.byKey(const ValueKey('fit-none')), findsOneWidget);
      expect(row('PPS-AWAT'), findsOneWidget, reason: 'the nearest centres are still listed');
      // Two people still fit.
      await tapIt(tester, find.byKey(const ValueKey('party-minus')));
      await tapIt(tester, find.byKey(const ValueKey('party-minus')));
      expect(find.text('Room for 2 people'), findsOneWidget);
      expect(find.byKey(const ValueKey('fit-none')), findsNothing);
      expect(inRow('PPS-BULOH', find.textContaining('Nearest and safest')), findsOneWidget);
    });

    testWidgets('See all lists every centre within 150 km; picking one highlights it on the map with places and km', (tester) async {
      final t = SampleData.centres() as MemoryTable<EvacuationPoint>;
      await t.put('PPS-FAR', EvacuationPoint(id: 'PPS-FAR', name: 'Dewan Jauh', location: GeoPoint(5.414, 100.329), capacity: 100));
      final app = TestApp(centres: t);
      await app.start(tester);
      await openTab(tester, 'Centres');
      // Default pick: the first on the short list, with its box on the map.
      expect(find.byKey(const ValueKey('callout-PPS-BULOH')), findsOneWidget);
      expect(find.text('Dewan Jementah'), findsNothing);
      await tapIt(tester, find.byKey(const ValueKey('centres-see-all')));
      expect(find.text('All relief centres'), findsOneWidget);
      expect(row('PPS-JEMENTAH'), findsOneWidget);
      expect(row('PPS-FAR'), findsNothing, reason: 'about 400 km away');
      await tapIt(tester, find.byKey(const ValueKey('open-only-true')));
      expect(row('PPS-JEMENTAH'), findsNothing);
      expect(row('PPS-AWAT'), findsNothing);
      await tapIt(tester, find.byKey(const ValueKey('open-only-true')));
      await tapIt(tester, row('PPS-JEMENTAH'));
      // Back on the Centres tab: Jementah joins the map, highlighted, with its box.
      await reveal(tester, find.text('Opens only if the district calls for it'));
      await reveal(tester, find.byType(AppMap));
      expect(tester.widget<AppMap>(find.byType(AppMap)).pins.singleWhere((p) => p.selected).id, 'PPS-JEMENTAH');
      expect(tester.widget<AppMap>(find.byType(AppMap)).pins.singleWhere((p) => p.selected).callout,
          ['Not open · 250 places', contains('km away')]);
    });
  });

  testWidgets('FU2 without the live server the Family page says it is off', (tester) async {
    final app = TestApp();
    await app.start(tester);
    await openFamily(tester);
    expect(find.byKey(const ValueKey('family-off')), findsOneWidget);
  });

  group('FU3 Family list like a ride app family page', () {
    testWidgets('members with roles, "you" beside the name, no-phone and away; admin can invite and add', (tester) async {
      final server = FakeFamilyServer();
      final app = TestApp(family: server.service(key: FamilyKey(List.filled(32, 7), 1)));
      await app.start(tester);
      await openFamily(tester);
      expect(find.text('Tan family'), findsOneWidget);
      expect(find.text('Sam (you)'), findsOneWidget);
      expect(find.byKey(const ValueKey('quick-invite')), findsOneWidget);
      expect(find.textContaining('Admin, adult'), findsOneWidget);
      expect(find.textContaining('no phone app, wheelchair'), findsOneWidget);
      expect(find.textContaining('away from home'), findsOneWidget);
      expect(find.textContaining('Member,'), findsNothing, reason: 'only the admin is labelled');
      // The Centres tab plans for the 3 at home (Ali is away).
      expect(app.controller.partySize, 3);

      await tapIt(tester, find.byKey(const ValueKey('add-member')));
      await tester.enterText(find.byKey(const ValueKey('field-name')), 'Baby Lin');
      await tester.tap(find.byKey(const ValueKey('age-baby')));
      await tester.pumpAndSettle();
      await tapIt(tester, find.byKey(const ValueKey('person-save')));
      await closeResult(tester);
      expect(server.last('add_family_member'), containsPair('age_category', 'baby'));
      expect(server.last('add_family_member').containsKey('phone_e164'), isFalse);
      expect(find.text('Baby Lin'), findsOneWidget);
    });
  });

  testWidgets('FU4 sharing: choose who sees it and for how long; the location goes up encrypted', (tester) async {
    final server = FakeFamilyServer();
    final app = TestApp(family: server.service(key: FamilyKey(List.filled(32, 7), 1)));
    await app.start(tester);
    await openFamily(tester);
    await tapIt(tester, find.byKey(const ValueKey('share-location'))); // the whole row works
    // Only Mei has the app, so only she can be picked.
    expect(find.byKey(const ValueKey('viewer-m2')), findsOneWidget);
    expect(find.byKey(const ValueKey('viewer-m3')), findsNothing);
    await tapIt(tester, find.byKey(const ValueKey('hours-1')));
    await tapIt(tester, find.byKey(const ValueKey('share-start')));
    await closeResult(tester);
    expect(server.last('set_location_sharing'), {'enabled': true, 'hours': 1, 'viewer_ids': ['m2']});
    expect(find.textContaining('seen by Mei'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(server.names, contains('put_family_location'));
    final sent = server.last('put_family_location');
    expect(sent.keys, unorderedEquals(['ciphertext', 'iv', 'key_version']));
    expect('$sent', isNot(contains('102.81')));
    // Off again (also stops the 5-minute timer).
    await tapIt(tester, find.byKey(const ValueKey('share-switch')));
    expect(server.last('set_location_sharing'), {'enabled': false});
    // Undo turns it back on for the same person
    await tapIt(tester, find.byKey(const ValueKey('result-undo')));
    expect(server.last('set_location_sharing'), containsPair('viewer_ids', ['m2']));
    expect(find.text('Changed back.'), findsOneWidget);
    await closeResult(tester);
    // Off for good, so the 5-minute timer stops
    await tapIt(tester, find.byKey(const ValueKey('share-switch')));
    await closeResult(tester);
    expect(server.last('set_location_sharing'), {'enabled': false});
  });

  testWidgets('FU4b a failed save stays in the sheet with what was typed; the result opens only after it closes', (tester) async {
    final server = FakeFamilyServer();
    final app = TestApp(family: server.service(key: FamilyKey(List.filled(32, 7), 1)));
    await app.start(tester);
    await openFamily(tester);
    await tapIt(tester, find.byKey(const ValueKey('add-member')));
    await tapIt(tester, find.byKey(const ValueKey('person-save'))); // no name typed
    expect(find.byKey(const ValueKey('sheet-problem')), findsOneWidget);
    expect(find.byKey(const ValueKey('result-title')), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('field-name')), 'Baby Lin');
    await tapIt(tester, find.byKey(const ValueKey('person-save')));
    expect(find.byKey(const ValueKey('field-name')), findsNothing);
    expect(find.byKey(const ValueKey('result-title')), findsOneWidget);
    await closeResult(tester);
  });

  testWidgets('FU5 one registration for everyone at home, one centre, with the reason', (tester) async {
    final server = FakeFamilyServer();
    final app = TestApp(family: server.service(key: FamilyKey(List.filled(32, 7), 1)));
    await app.start(tester);
    await openFamily(tester);
    await tapIt(tester, find.byKey(const ValueKey('family-find-centre')));
    // Ali is away: cannot be ticked.
    final ali = tester.widget<CheckboxListTile>(find.byKey(const ValueKey('coming-m4')));
    expect([ali.value, ali.onChanged], [false, null]);
    await tapIt(tester, find.byKey(const ValueKey('extra-plus')));
    await tapIt(tester, find.byKey(const ValueKey('family-register')));
    await closeResult(tester);
    final p = server.last('submit_family_headcount');
    expect(p['member_ids'], unorderedEquals(['m1', 'm2', 'm3']));
    expect(p['extra_people'], 1);
    expect(p.containsKey('centre_id'), isFalse); // best fit: the server chooses
    expect([p['lat'], p['lon']], [SampleData.userLocation.lat, SampleData.userLocation.lon]);
    expect(find.byKey(const ValueKey('family-centre-name')), findsOneWidget);
    expect(find.textContaining('4 people'), findsWidgets);
    expect(find.textContaining('Dewan Kg. Awat: full'), findsOneWidget);

    // Undo on the pop-up: nothing is sent
    await tapIt(tester, find.byKey(const ValueKey('family-menu')));
    await tapIt(tester, find.byKey(const ValueKey('family-cancel')));
    await tapIt(tester, find.byKey(const ValueKey('result-undo')));
    expect(find.text('Cancelled. Nothing was changed.'), findsOneWidget);
    await closeResult(tester);
    expect(server.names, isNot(contains('set_family_headcount_status')));
    // OK on the pop-up sends it
    await tapIt(tester, find.byKey(const ValueKey('family-menu')));
    await tapIt(tester, find.byKey(const ValueKey('family-cancel')));
    await closeResult(tester);
    expect(server.names.last, 'my_family');
    expect(server.names, contains('set_family_headcount_status'));
    expect(find.byKey(const ValueKey('family-find-centre')), findsOneWidget);
  });

  testWidgets('FU6 a tapped invite link: family shown, "I am Ah Ma", joined with the key from the link', (tester) async {
    final server = FakeFamilyServer()
      ..inFamily = false
      ..members[0].remove('is_me');
    final app = TestApp(family: server.service()); // a new phone: no family, no key
    await app.start(tester);
    final key = FamilyKey(List.filled(32, 9), 1);
    final link = '${FamilyInvite('ABCDEFGHIJKL', key).toUri(web: Uri.parse('https://example.github.io/join/'))}';
    expect(link, startsWith('https://example.github.io/join/#code='));
    await openFamily(tester);
    await tapIt(tester, find.byKey(const ValueKey('family-join')));
    await tester.enterText(find.byKey(const ValueKey('field-link')), 'not a link');
    await tapIt(tester, find.byKey(const ValueKey('person-save')));
    expect(find.text('Not a FloodReady family invite'), findsOneWidget); // checked on the phone, nothing sent
    expect(server.names, isNot(contains('preview_family_invite')));
    await tester.enterText(find.byKey(const ValueKey('field-link')), link);
    await tapIt(tester, find.byKey(const ValueKey('person-save')));
    expect(find.byKey(const ValueKey('join-family-name')), findsOneWidget);
    expect(server.calls.last.$2, {'p_code': 'ABCDEFGHIJKL'}); // only the code, never the key
    // Ah Ma is on the list without the app: picked by default, so no second Ah Ma.
    final ahMa = tester.widget<RadioListTile<String?>>(find.byKey(const ValueKey('join-as-m3')));
    expect(ahMa.value, ahMa.groupValue); // ignore: deprecated_member_use
    expect(find.byKey(const ValueKey('join-name')), findsNothing);
    await tapIt(tester, find.byKey(const ValueKey('join-confirm')));
    expect(server.last('join_family_group'), containsPair('member_id', 'm3'));
    expect(app.controller.family!.me.name, 'Ah Ma');
    expect(app.controller.deps.family!.key!.toBase64Url(), key.toBase64Url());
    expect(find.text('Tan family'), findsOneWidget); // the Family page
  });

  testWidgets('FU7 now (no invite website yet): the invite asks to paste the link; no QR code', (tester) async {
    final server = FakeFamilyServer();
    final app = TestApp(family: server.service(key: FamilyKey(List.filled(32, 7), 1)));
    await app.start(tester);
    await openFamily(tester);
    await tapIt(tester, find.byKey(const ValueKey('quick-invite')));
    expect(find.byKey(const ValueKey('invite-qr')), findsNothing);
    expect(find.byKey(const ValueKey('share-whatsapp')), findsOneWidget);
  });

  testWidgets('FU8 once the invite website is live: QR code and a tappable https link', (tester) async {
    final server = FakeFamilyServer();
    final app = TestApp(family: server.service(key: FamilyKey(List.filled(32, 7), 1)), inviteTapToJoin: true);
    await app.start(tester);
    await openFamily(tester);
    await tapIt(tester, find.byKey(const ValueKey('quick-invite')));
    expect(find.byKey(const ValueKey('invite-qr')), findsOneWidget);
    expect(find.byKey(const ValueKey('share-whatsapp')), findsOneWidget);
  });
}
