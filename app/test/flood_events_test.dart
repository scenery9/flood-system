// TP110: Home's "Ongoing floods" tile lists JKR floods; ongoing and settled
// are shown apart; a flood opens with its status and nearby rivers.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

void main() {
  testWidgets('TP110 Ongoing floods: ongoing and settled apart, detail shows the rivers', (tester) async {
    await TestApp().start(tester);
    expect(find.byKey(const ValueKey('feature-areas')), findsNothing, reason: 'My areas tile replaced');
    await reveal(tester, find.byKey(const ValueKey('feature-floods')));
    await tapIt(tester, find.byKey(const ValueKey('feature-floods')));

    // Ongoing first: only the ongoing practice flood.
    expect(find.text('Ongoing (1)'), findsOneWidget);
    expect(find.byKey(const ValueKey('flood-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('flood-2')), findsNothing);
    expect(find.text('River peak: Danger'), findsOneWidget);

    // Settled: only the settled one, with why.
    await tapIt(tester, find.text('Settled (1)'));
    expect(find.byKey(const ValueKey('flood-1')), findsNothing);
    expect(find.byKey(const ValueKey('flood-2')), findsOneWidget);
    expect(find.textContaining('Rivers nearby stayed at Alert or lower for 8 days'), findsOneWidget);

    // Detail of the ongoing one.
    await tapIt(tester, find.text('Ongoing (1)'));
    await tapIt(tester, find.byKey(const ValueKey('flood-1')));
    expect(find.text('Ongoing'), findsOneWidget);
    expect(find.text('Settles by'), findsOneWidget);
    expect(find.text('Sungai Langat (sample) · 1.3 km'), findsOneWidget);
    expect(find.text('Highest 4.40 m'), findsOneWidget);
  });
}
