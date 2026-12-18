import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutternaut/src/bridge/engine/main_thread_runner.dart';
import 'package:flutternaut/src/bridge/engine/tree_walker.dart';
import 'package:flutternaut/src/bridge/handlers/health_handler.dart';
import 'package:flutternaut/src/bridge/handlers/query_handler.dart';
import 'package:flutternaut/src/bridge/router.dart';

import 'route_harness.dart';

// Bridge protocol 1.12.0: `POST /placement` (where a widget is and what a
// person sees of it — also under an overlay) and `GET /screen?covered=1`
// (the opt-in list of what an overlay covers).

/// A home page with a keyed section, a button and — far below the fold — a
/// footer.
class _Home extends StatelessWidget {
  const _Home();

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SingleChildScrollView(
          child: Column(children: [
            Container(
              key: const ValueKey('communities'),
              height: 120,
              color: Colors.amber,
              alignment: Alignment.center,
              child: const Text('Communities'),
            ),
            ElevatedButton(onPressed: () {}, child: const Text('Join')),
            const SizedBox(height: 2000),
            const Text('Footer', key: ValueKey('footer')),
          ]),
        ),
      );
}

/// A tour layer the way coach-mark packages build one: an overlay entry
/// with a scrim over the whole screen, a keyed highlight ring and a card.
OverlayEntry _tour({required Rect ring}) => OverlayEntry(
      builder: (_) => Stack(children: [
        const Positioned.fill(
          child: ColoredBox(key: ValueKey('scrim'), color: Color(0xAA000000)),
        ),
        Positioned.fromRect(
          rect: ring,
          child: IgnorePointer(
            child: DecoratedBox(
              key: const ValueKey('tour_ring'),
              decoration: BoxDecoration(
                border: Border.all(color: Colors.white, width: 3),
              ),
            ),
          ),
        ),
        const Positioned(
          left: 40,
          top: 300,
          child: Material(child: Text('Meet your communities')),
        ),
      ]),
    );

void main() {
  late BridgeRouter router;
  final nav = GlobalKey<NavigatorState>();

  setUp(() {
    final walker = TreeWalker();
    final runner = MainThreadRunner();
    router = BridgeRouter(log: (_) {});
    QueryHandler(walker: walker, runner: runner).register(router);
    HealthHandler(
      walker: walker,
      runner: runner,
      boundPort: () => 8500,
      app: null,
      environment: (_) => null,
    ).register(router);
  });

  Future<void> pumpHome(WidgetTester tester) => tester.pumpWidget(
        MaterialApp(navigatorKey: nav, home: const _Home()),
      );

  Future<List<Map<String, dynamic>>> place(
    WidgetTester tester,
    List<Map<String, dynamic>> locators,
  ) async {
    final (status, envelope) =
        await postRoute(tester, router, '/placement', {'locators': locators});
    expect(status, 200, reason: '$envelope');
    final data = envelope['data'] as Map<String, dynamic>;
    return (data['placements'] as List).cast<Map<String, dynamic>>();
  }

  Future<Map<String, dynamic>> placeOne(
    WidgetTester tester,
    Map<String, dynamic> locator,
  ) async =>
      (await place(tester, [locator])).single;

  Future<Map<String, dynamic>> screen(
    WidgetTester tester, {
    String query = '',
  }) async {
    final (status, envelope) = await getRoute(tester, router, '/screen$query');
    expect(status, 200, reason: '$envelope');
    return envelope['data'] as Map<String, dynamic>;
  }

  Future<void> showTour(WidgetTester tester) async {
    final section = tester.getRect(find.byKey(const ValueKey('communities')));
    nav.currentState!.overlay!.insert(_tour(ring: section.inflate(4)));
    await tester.pump();
  }

  Future<void> showDialogOverHome(WidgetTester tester) async {
    unawaited(showDialog<void>(
      context: nav.currentContext!,
      builder: (_) => const AlertDialog(title: Text('Welcome')),
    ));
    await tester.pumpAndSettle();
  }

  group('/placement', () {
    testWidgets('a visible widget: its whole rect, nothing in front',
        (tester) async {
      await pumpHome(tester);
      final section = await placeOne(tester, {'key': 'communities'});
      expect(section['found'], isTrue);
      expect(section['state'], 'visible');
      expect(section['rect'], {'x': 0.0, 'y': 0.0, 'w': 800.0, 'h': 120.0});
      expect(section['visible_rect'], section['rect']);
      expect(section.containsKey('covered_by'), isFalse);
      expect(section.containsKey('reason'), isFalse);

      final byText =
          await placeOne(tester, {'text': 'commun', 'match': 'contains'});
      expect(byText['state'], 'visible');
      expect(byText['found'], isTrue);
    });

    testWidgets(
        'under a tour scrim: the section and the button are covered, with '
        'their rects, and the ring sits around the section — both read in '
        'one frame', (tester) async {
      await pumpHome(tester);
      await showTour(tester);

      final answers = await place(tester, [
        {'key': 'communities'},
        {'key': 'tour_ring'},
      ]);
      final section = answers[0];
      final ring = answers[1];
      expect(section['found'], isTrue);
      expect(section['state'], 'covered');
      expect(section['covered_by'], isA<String>());
      expect(section['reason'], contains('is covered by'));
      expect(section['rect'], {'x': 0.0, 'y': 0.0, 'w': 800.0, 'h': 120.0});
      // The ring is drawn over the scrim inside an IgnorePointer: no hit
      // test reaches it, so it is judged by paint order — a person sees it.
      expect(ring['found'], isTrue);
      expect(ring['state'], 'visible');
      expect(ring.containsKey('covered_by'), isFalse);
      expect(ring['rect'], {'x': -4.0, 'y': -4.0, 'w': 808.0, 'h': 128.0});
      // Clipped to the screen.
      expect(
          ring['visible_rect'], {'x': 0.0, 'y': 0.0, 'w': 800.0, 'h': 124.0});

      final join = await placeOne(tester, {'text': 'Join'});
      expect(join['state'], 'covered');
      final card = await placeOne(tester, {'text': 'Meet your communities'});
      expect(card['state'], 'visible');
    });

    testWidgets(
        'a pointer-transparent widget painted UNDER the scrim stays covered',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        navigatorKey: nav,
        home: const Scaffold(
          body: IgnorePointer(
            child: Text('Frozen page', key: ValueKey('frozen')),
          ),
        ),
      ));
      nav.currentState!.overlay!.insert(OverlayEntry(
        builder: (_) => const Positioned.fill(
          child: ColoredBox(color: Color(0xAA000000)),
        ),
      ));
      await tester.pump();
      final frozen = await placeOne(tester, {'key': 'frozen'});
      expect(frozen['state'], 'covered');
    });

    testWidgets('under a dialog: covered by the dialog route', (tester) async {
      await pumpHome(tester);
      await showDialogOverHome(tester);

      final section = await placeOne(tester, {'key': 'communities'});
      expect(section['found'], isTrue);
      expect(section['state'], 'covered');
      expect(section['covered_by'], 'DialogRoute');
      expect(section['rect'], {'x': 0.0, 'y': 0.0, 'w': 800.0, 'h': 120.0});
      final title = await placeOne(tester, {'text': 'Welcome'});
      expect(title['state'], 'visible');
    });

    testWidgets('under an opaque page: a hidden page, never "covered"',
        (tester) async {
      await pumpHome(tester);
      unawaited(nav.currentState!.push(MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Details')),
      )));
      await tester.pumpAndSettle();

      final section = await placeOne(tester, {'key': 'communities'});
      expect(section['state'], 'hidden_page');
      expect(section.containsKey('covered_by'), isFalse);
    });

    testWidgets('off screen, and unknown', (tester) async {
      await pumpHome(tester);
      final footer = await placeOne(tester, {'key': 'footer'});
      expect(footer['found'], isTrue);
      expect(footer['state'], 'off_screen');
      expect(footer['rect'], isNotNull);
      expect(footer.containsKey('visible_rect'), isFalse);

      final missing = await placeOne(tester, {'key': 'nope'});
      expect(missing['found'], isFalse);
      expect(missing['state'], 'not_shown');
      expect(missing['reason'], 'no widget matches key "nope"');
      expect(missing.containsKey('rect'), isFalse);
    });

    testWidgets(
        'several matches: a visible one answers before a covered one; two '
        'visible, or two covered, are ambiguous', (tester) async {
      await tester.pumpWidget(MaterialApp(
        navigatorKey: nav,
        home: const Scaffold(
          body: Column(children: [
            Text('Save'),
            SizedBox(height: 40),
            Text('Save'),
            SizedBox(height: 40),
            Text('Only'),
          ]),
        ),
      ));
      final twoVisible = await placeOne(tester, {'text': 'Save'});
      expect(twoVisible['found'], isFalse);
      expect(twoVisible['reason'], contains('2 visible widgets match'));

      await showDialogOverHome(tester);
      final twoCovered = await placeOne(tester, {'text': 'Save'});
      expect(twoCovered['found'], isFalse);
      expect(twoCovered['reason'],
          '2 covered widgets match text "Save"; give the one you mean a key');
      expect((await placeOne(tester, {'text': 'Only'}))['state'], 'covered');

      // A dialog that repeats a label of the page under it: the visible
      // one answers.
      nav.currentState!.pop();
      await tester.pumpAndSettle();
      unawaited(showDialog<void>(
        context: nav.currentContext!,
        builder: (_) => const AlertDialog(title: Text('Only')),
      ));
      await tester.pumpAndSettle();
      final only = await placeOne(tester, {'text': 'Only'});
      expect(only['found'], isTrue);
      expect(only['state'], 'visible');
    });

    testWidgets('bad requests are refused with 400', (tester) async {
      await pumpHome(tester);
      Future<String> refused(Map<String, dynamic> body) async {
        final (status, envelope) =
            await postRoute(tester, router, '/placement', body);
        expect(status, 400, reason: '$envelope');
        return envelope['error'] as String;
      }

      expect(await refused({}), contains('one or two locators'));
      expect(await refused({'locators': <Object>[]}),
          contains('one or two locators'));
      expect(
        await refused({
          'locators': [
            {'key': 'a'},
            {'key': 'b'},
            {'key': 'c'},
          ],
        }),
        contains('one or two locators'),
      );
      expect(
        await refused({
          'locators': [
            {'text': 'Join', 'nth': 0},
          ],
        }),
        contains('takes no "nth"'),
      );
      expect(
        await refused({
          'locators': [
            {'text': 'Join', 'match': 'fuzzy'},
          ],
        }),
        contains('match must be'),
      );
      expect(
        await refused({
          'locators': [
            {'match': 'exact'},
          ],
        }),
        contains('needs a "key", "text" or "semantics"'),
      );
      expect(
        await refused({
          'locators': [
            {'key': 5, 'text': 'Join'},
          ],
        }),
        contains('"key" must be a non-empty string'),
      );
      expect(
        await refused({
          'locators': [
            {'key': '', 'text': 'Join'},
          ],
        }),
        contains('"key" must be a non-empty string'),
      );
      expect(
          await refused({
            'locators': ['communities']
          }),
          contains('must be an object'));
    });
  });

  group('/screen?covered=1', () {
    testWidgets(
        'the default screen is byte-identical with and without the opt-in, '
        'and never lists what the tour covers', (tester) async {
      await pumpHome(tester);
      await showTour(tester);

      final plain = await screen(tester);
      final off = await screen(tester, query: '?covered=0');
      final withCovered = await screen(tester, query: '?covered=1');
      expect(plain.containsKey('covered'), isFalse);
      expect(jsonEncode(off), jsonEncode(plain));
      expect(
        jsonEncode(Map.of(withCovered)..remove('covered')),
        jsonEncode(plain),
        reason: 'the opt-in adds one key and changes nothing else',
      );
      final dump = jsonEncode(plain['elements']);
      expect(dump, isNot(contains('"key":"communities"')));
      expect(dump, isNot(contains('"text":"Join"')));
      expect(dump, contains('Meet your communities'));
    });

    testWidgets(
        'the covered list names what is under the tour, flat, with '
        'no nth, no refs and no children', (tester) async {
      await pumpHome(tester);
      await showTour(tester);

      final covered =
          ((await screen(tester, query: '?covered=1'))['covered'] as List)
              .cast<Map<String, dynamic>>();
      final section = covered.singleWhere((n) => n['key'] == 'communities');
      expect(section['type'], 'Container');
      expect(section['rect'], {'x': 0.0, 'y': 0.0, 'w': 800.0, 'h': 120.0});
      expect(section['covered_by'], isA<String>());
      final join = covered.singleWhere((n) => n['text'] == 'Join');
      expect(join['type'], 'ElevatedButton');
      // One entry per control: the button's inner Text is not a second one.
      expect(covered.where((n) => n['text'] == 'Join'), hasLength(1));
      expect(covered.where((n) => n['text'] == 'Communities'), hasLength(1));
      for (final node in covered) {
        expect(
          node.keys.toSet().difference(
              {'type', 'key', 'text', 'semantics', 'rect', 'covered_by'}),
          isEmpty,
          reason: '$node',
        );
      }
      // Not under the overlay: the footer is off screen, the tour's card
      // is visible. The scrim itself is visible too.
      expect(covered.any((n) => n['key'] == 'footer'), isFalse);
      expect(covered.any((n) => n['key'] == 'scrim'), isFalse);
      expect(covered.any((n) => n['text'] == 'Meet your communities'), isFalse);
      // The ring is painted over the scrim: visible, not covered.
      expect(covered.any((n) => n['key'] == 'tour_ring'), isFalse);
      // The Scaffold's own layout slots are not widgets anyone names.
      expect(covered.any((n) => n['type'] == 'LayoutId'), isFalse);
      expect(covered.any((n) => '${n['key']}'.startsWith('_ScaffoldSlot')),
          isFalse);
    });

    testWidgets(
        'under a dialog the page is listed; under an opaque page it '
        'is not; with nothing covered the list is empty', (tester) async {
      await pumpHome(tester);
      expect((await screen(tester, query: '?covered=1'))['covered'], isEmpty);

      await showDialogOverHome(tester);
      final underDialog =
          ((await screen(tester, query: '?covered=true'))['covered'] as List)
              .cast<Map<String, dynamic>>();
      expect(
        underDialog.singleWhere((n) => n['key'] == 'communities')['covered_by'],
        'DialogRoute',
      );
      expect(underDialog.any((n) => n['text'] == 'Welcome'), isFalse);

      nav.currentState!.pop();
      await tester.pumpAndSettle();
      unawaited(nav.currentState!.push(MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Details')),
      )));
      await tester.pumpAndSettle();
      expect((await screen(tester, query: '?covered=1'))['covered'], isEmpty);
    });

    testWidgets('a value that is not a flag is refused', (tester) async {
      await pumpHome(tester);
      final (status, envelope) =
          await getRoute(tester, router, '/screen?covered=yes');
      expect(status, 400);
      expect(envelope['error'], contains('must be 1 or 0'));
    });
  });
}
