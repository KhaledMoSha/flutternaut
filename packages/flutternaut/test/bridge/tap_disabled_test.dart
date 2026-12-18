import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutternaut/src/bridge/engine/gesture_dispatcher.dart';
import 'package:flutternaut/src/bridge/engine/tree_walker.dart';
import 'package:flutternaut/src/bridge/models/action_failure.dart';

// Bridge protocol 1.12.0: a tap on a disabled control does nothing, so it is
// refused (and the engine re-tries it) instead of being reported done. The
// second half of this file is the other side of the rule: controls whose
// declared state reads "disabled" but which react to a tap are still tapped.

/// Runs a dispatcher call to completion under fake time (see the same
/// helper in gesture_dispatcher_test.dart).
Future<T> _pumpAndAwait<T>(
  WidgetTester tester,
  Future<T> Function() work,
) async {
  final completer = Completer<T>();
  work().then(completer.complete, onError: completer.completeError);
  completer.future.ignore();
  for (var i = 0; i < 200 && !completer.isCompleted; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  if (!completer.isCompleted) fail('the dispatcher call never completed');
  return completer.future;
}

/// What a dispatcher call failed with, or null when it went through.
Future<Object?> _failureOf<T>(
  WidgetTester tester,
  Future<T> Function() work,
) async {
  try {
    await _pumpAndAwait(tester, work);
    return null;
  } on ActionFailure catch (failure) {
    return failure;
  }
}

Matcher _refusedAsDisabled(String control) => (isA<ActionFailure>().having(
      (e) => e.message,
      'message',
      allOf(
        contains('its control $control is disabled'),
        contains('a tap would do nothing'),
        contains('A tap waits for it to be enabled'),
        contains('expect_disabled'),
      ),
    ));

Matcher _fieldRefused(String field) => (isA<ActionFailure>().having(
      (e) => e.message,
      'message',
      allOf(
        contains('names the field $field'),
        contains('which is disabled'),
        contains('nothing can be typed into it'),
        contains('expect_disabled'),
      ),
    ));

/// A custom button that fires on `onTapUp` only — its declared state
/// (`onTap`) reads disabled, yet it reacts to a tap.
class TapUpButton extends StatelessWidget {
  const TapUpButton({super.key, required this.onFired});

  final VoidCallback onFired;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTapUp: (_) => onFired(),
        child: const Padding(
          padding: EdgeInsets.all(12),
          child: Text('Fire'),
        ),
      );
}

/// A custom button that disables itself the usual way: no `onTap`.
class PrimaryCButton extends StatelessWidget {
  const PrimaryCButton({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text(label),
        ),
      );
}

/// A custom button built on a raw [Listener].
class RawListenerButton extends StatelessWidget {
  const RawListenerButton({super.key, required this.onFired});

  final VoidCallback onFired;

  @override
  Widget build(BuildContext context) => Listener(
        onPointerUp: (_) => onFired(),
        behavior: HitTestBehavior.opaque,
        child: const Padding(
          padding: EdgeInsets.all(12),
          child: Text('Raw'),
        ),
      );
}

void main() {
  final walker = TreeWalker();
  late GestureDispatcher dispatcher;
  setUp(() => dispatcher = GestureDispatcher(walker));

  Future<void> pumpPage(WidgetTester tester, Widget body) =>
      tester.pumpWidget(MaterialApp(home: Scaffold(body: body)));

  group('refused: the control is disabled and nothing takes the tap', () {
    testWidgets('a disabled button, by key, by its label and by semantics',
        (tester) async {
      await pumpPage(
        tester,
        Column(children: [
          const ElevatedButton(
            key: ValueKey('pay'),
            onPressed: null,
            child: Text('Pay'),
          ),
          const IconButton(
            tooltip: 'Close',
            onPressed: null,
            icon: Icon(Icons.close),
          ),
          Semantics(
            label: 'Send report',
            child: const FilledButton(onPressed: null, child: Text('Send')),
          ),
        ]),
      );

      const pay = 'ElevatedButton key "pay" "Pay"';
      expect(await _failureOf(tester, () => dispatcher.tap(key: 'pay')),
          _refusedAsDisabled(pay));
      expect(await _failureOf(tester, () => dispatcher.tap(text: 'Pay')),
          _refusedAsDisabled(pay));
      expect(
        await _failureOf(
            tester, () => dispatcher.tapByTextMatch('pa', TextMatch.contains)),
        _refusedAsDisabled(pay),
      );
      expect(
        await _failureOf(tester, () => dispatcher.tap(semantics: 'Close')),
        _refusedAsDisabled('IconButton (semantics "Close")'),
      );
      expect(
        await _failureOf(tester, () => dispatcher.tap(text: 'Send')),
        _refusedAsDisabled('FilledButton "Send"'),
      );
    });

    testWidgets('long press, double tap and a near tap are refused too',
        (tester) async {
      await pumpPage(
        tester,
        const Column(children: [
          OutlinedButton(onPressed: null, child: Text('Hold')),
          Row(children: [
            Text('Wishlist'),
            IconButton(onPressed: null, icon: Icon(Icons.favorite)),
          ]),
        ]),
      );

      const hold = 'OutlinedButton "Hold"';
      expect(await _failureOf(tester, () => dispatcher.longPress(text: 'Hold')),
          _refusedAsDisabled(hold));
      expect(await _failureOf(tester, () => dispatcher.multiTap(text: 'Hold')),
          _refusedAsDisabled(hold));
      expect(
        await _failureOf(tester, () => dispatcher.tapNear('Wishlist', 0)),
        _refusedAsDisabled('IconButton'),
      );
      expect(
        await _failureOf(tester, () => dispatcher.longPressNear('Wishlist', 0)),
        _refusedAsDisabled('IconButton'),
      );
    });

    testWidgets(
        'a custom *Button that drops its onTap, a disabled ListTile and a '
        'disabled Cupertino button', (tester) async {
      await pumpPage(
        tester,
        const Column(children: [
          PrimaryCButton(label: 'Submit', onTap: null),
          ListTile(enabled: false, title: Text('Row'), onTap: _noop),
          CupertinoButton(onPressed: null, child: Text('Cup')),
        ]),
      );

      expect(await _failureOf(tester, () => dispatcher.tap(text: 'Submit')),
          _refusedAsDisabled('PrimaryCButton "Submit"'));
      expect(await _failureOf(tester, () => dispatcher.tap(text: 'Row')),
          _refusedAsDisabled('ListTile "Row"'));
      expect(await _failureOf(tester, () => dispatcher.tap(text: 'Cup')),
          _refusedAsDisabled('CupertinoButton "Cup"'));
    });

    testWidgets(
        'a default (long-press) tooltip around a disabled button does not '
        'react to a tap', (tester) async {
      await pumpPage(
        tester,
        const Center(
          child: Tooltip(
            message: 'Fill the form first',
            child: ElevatedButton(onPressed: null, child: Text('Pay')),
          ),
        ),
      );
      expect(await _failureOf(tester, () => dispatcher.tap(text: 'Pay')),
          _refusedAsDisabled('ElevatedButton "Pay"'));
    });

    testWidgets(
        'the refusal agrees with the screen readout: every node the '
        'dump marks enabled:false is refused', (tester) async {
      await pumpPage(
        tester,
        const Column(children: [
          ElevatedButton(onPressed: null, child: Text('Pay')),
          TextButton(onPressed: _noop, child: Text('Skip')),
        ]),
      );
      final pay = tester.element(find.text('Pay'));
      final skip = tester.element(find.text('Skip'));
      expect(walker.dumpState(pay), isFalse);
      expect(walker.dumpState(skip), isTrue);
      expect(await _failureOf(tester, () => dispatcher.tap(text: 'Pay')),
          _refusedAsDisabled('ElevatedButton "Pay"'));
      expect(await _pumpAndAwait(tester, () => dispatcher.tap(text: 'Skip')),
          contains('Skip'));
    });

    testWidgets(
        'a page-wide tap handler around the page does not make a '
        'disabled button on it tappable', (tester) async {
      var dismissed = 0;
      await tester.pumpWidget(MaterialApp(
        home: GestureDetector(
          onTap: () => dismissed++,
          child: const Scaffold(
            body: Center(
              child: ElevatedButton(onPressed: null, child: Text('Pay')),
            ),
          ),
        ),
      ));
      expect(await _failureOf(tester, () => dispatcher.tap(text: 'Pay')),
          _refusedAsDisabled('ElevatedButton "Pay"'));
      expect(dismissed, 0);
    });
  });

  testWidgets(
      'a tap refused while the button is disabled lands once a '
      'rebuild enables it — nothing was dispatched in between', (tester) async {
    var paid = 0;
    final ready = ValueNotifier(false);
    addTearDown(ready.dispose);
    await pumpPage(
      tester,
      ValueListenableBuilder<bool>(
        valueListenable: ready,
        builder: (_, isReady, __) => ElevatedButton(
          onPressed: isReady ? () => paid++ : null,
          child: const Text('Pay'),
        ),
      ),
    );

    expect(await _failureOf(tester, () => dispatcher.tap(text: 'Pay')),
        _refusedAsDisabled('ElevatedButton "Pay"'));
    expect(paid, 0);

    ready.value = true;
    await tester.pump();
    final reached =
        await _pumpAndAwait(tester, () => dispatcher.tap(text: 'Pay'));
    expect(reached, contains('Pay'));
    expect(paid, 1);
  });

  group('typing into a disabled field', () {
    testWidgets(
        'type and clear are refused, by key and by label; the value '
        'is not written', (tester) async {
      final name = TextEditingController(text: 'old');
      final city = TextEditingController(text: 'Cairo');
      addTearDown(name.dispose);
      addTearDown(city.dispose);
      await pumpPage(
        tester,
        Column(children: [
          TextField(
            key: const ValueKey('name'),
            controller: name,
            enabled: false,
            decoration: const InputDecoration(labelText: 'Name'),
          ),
          CupertinoTextField(
            key: const ValueKey('city'),
            controller: city,
            enabled: false,
            placeholder: 'City',
          ),
        ]),
      );

      expect(
        await _failureOf(tester,
            () => dispatcher.typeText(key: 'name', input: 'new', clear: true)),
        _fieldRefused('TextField key "name"'),
      );
      expect(
        await _failureOf(
            tester, () => dispatcher.typeText(text: 'Name', input: 'new')),
        _fieldRefused('TextField key "name"'),
      );
      expect(
        await _failureOf(tester, () => dispatcher.clearText(key: 'name')),
        _fieldRefused('TextField key "name"'),
      );
      expect(
        await _failureOf(tester, () => dispatcher.clearText(key: 'city')),
        _fieldRefused('CupertinoTextField key "city"'),
      );
      expect(name.text, 'old');
      expect(city.text, 'Cairo');
    });

    testWidgets(
        'a field disabled through its InputDecoration is refused too',
        (tester) async {
      final note = TextEditingController(text: 'old');
      addTearDown(note.dispose);
      await pumpPage(
        tester,
        TextField(
          key: const ValueKey('note'),
          controller: note,
          decoration: const InputDecoration(enabled: false),
        ),
      );
      expect(
        await _failureOf(tester,
            () => dispatcher.typeText(key: 'note', input: 'x', clear: true)),
        _fieldRefused('TextField key "note"'),
      );
      expect(note.text, 'old');
    });

    testWidgets('a read-only field and an enabled one are still typed into',
        (tester) async {
      final plain = TextEditingController();
      final readOnly = TextEditingController();
      addTearDown(plain.dispose);
      addTearDown(readOnly.dispose);
      await pumpPage(
        tester,
        Column(children: [
          TextField(key: const ValueKey('plain'), controller: plain),
          TextField(
            key: const ValueKey('ro'),
            controller: readOnly,
            readOnly: true,
          ),
        ]),
      );
      await _pumpAndAwait(
          tester, () => dispatcher.typeText(key: 'plain', input: 'hi'));
      await _pumpAndAwait(
          tester, () => dispatcher.typeText(key: 'ro', input: 'kept'));
      expect(plain.text, 'hi');
      // The gate does not judge readOnly: the write goes through the input
      // pipeline exactly as before this protocol.
      expect(readOnly.text, 'kept');
    });
  });

  group('still tapped: the declared state says disabled, but a tap works', () {
    testWidgets('a custom *Button that fires on onTapUp only', (tester) async {
      var fired = 0;
      await pumpPage(tester, TapUpButton(onFired: () => fired++));
      // Premise: the declared state reads disabled.
      expect(walker.dumpState(tester.element(find.text('Fire'))), isFalse);
      await _pumpAndAwait(tester, () => dispatcher.tap(text: 'Fire'));
      expect(fired, 1);
    });

    testWidgets('a *Button built on a raw Listener', (tester) async {
      var fired = 0;
      await pumpPage(tester, RawListenerButton(onFired: () => fired++));
      await _pumpAndAwait(tester, () => dispatcher.tap(text: 'Raw'));
      expect(fired, 1);
    });

    testWidgets(
        'the picker idiom: a tap handler around an absorbed, '
        'disabled field', (tester) async {
      var opened = 0;
      await pumpPage(
        tester,
        GestureDetector(
          onTap: () => opened++,
          child: const AbsorbPointer(
            child: TextField(
              enabled: false,
              decoration: InputDecoration(labelText: 'Birthday'),
            ),
          ),
        ),
      );
      await _pumpAndAwait(tester, () => dispatcher.tap(text: 'Birthday'));
      expect(opened, 1);
    });

    testWidgets('an InkWell(onTap) around a bare inner GestureDetector',
        (tester) async {
      var tapped = 0;
      await pumpPage(
        tester,
        InkWell(
          onTap: () => tapped++,
          child: GestureDetector(
            child: const Padding(
              padding: EdgeInsets.all(12),
              child: Text('Card'),
            ),
          ),
        ),
      );
      await _pumpAndAwait(tester, () => dispatcher.tap(text: 'Card'));
      expect(tapped, 1);
    });

    testWidgets('a detector with only onPanDown (no tap callback)',
        (tester) async {
      var down = 0;
      await pumpPage(
        tester,
        GestureDetector(
          onPanDown: (_) => down++,
          child: const Padding(
            padding: EdgeInsets.all(12),
            child: Text('Drag me'),
          ),
        ),
      );
      await _pumpAndAwait(tester, () => dispatcher.tap(text: 'Drag me'));
      expect(down, 1);
    });

    testWidgets('a label that belongs to no control, and a static ListTile',
        (tester) async {
      await pumpPage(
        tester,
        const Column(children: [
          Text('Total'),
          ListTile(title: Text('About')),
        ]),
      );
      // Neither is a control: no state, so nothing to refuse.
      for (final label in ['Total', 'About']) {
        expect(
          await _failureOf(tester, () => dispatcher.tap(text: label)),
          isNull,
        );
      }
    });

    testWidgets(
        'a disabled button inside a tappable card or row: the tap is the '
        "parent's, whatever is painted between", (tester) async {
      var row = 0;
      var card = 0;
      await pumpPage(
        tester,
        Column(children: [
          InkWell(
            onTap: () => row++,
            child: Container(
              decoration: BoxDecoration(border: Border.all()),
              child: const Row(children: [
                Text('Plan'),
                ElevatedButton(
                  key: ValueKey('b'),
                  onPressed: null,
                  child: Text('Buy'),
                ),
              ]),
            ),
          ),
          GestureDetector(
            onTap: () => card++,
            child: const Card(
              child: Padding(
                padding: EdgeInsets.all(8),
                child: OutlinedButton(onPressed: null, child: Text('Select')),
              ),
            ),
          ),
        ]),
      );
      await _pumpAndAwait(tester, () => dispatcher.tap(key: 'b'));
      expect(row, 1);
      await _pumpAndAwait(tester, () => dispatcher.tap(text: 'Select'));
      expect(card, 1);
    });

    testWidgets(
        'a picker row: InkWell(onTap) around a decorated, disabled field',
        (tester) async {
      var opened = 0;
      await pumpPage(
        tester,
        InkWell(
          onTap: () => opened++,
          child: Container(
            decoration: BoxDecoration(border: Border.all()),
            child: const TextField(
              key: ValueKey('f'),
              enabled: false,
              decoration: InputDecoration(labelText: 'Country'),
            ),
          ),
        ),
      );
      await _pumpAndAwait(tester, () => dispatcher.tap(key: 'f'));
      expect(opened, 1);
    });

    testWidgets(
        'a raw Listener (a drag handle) around a disabled tile takes a long '
        'press', (tester) async {
      var down = 0;
      await pumpPage(
        tester,
        Listener(
          onPointerDown: (_) => down++,
          child: const ListTile(enabled: false, title: Text('Item 1')),
        ),
      );
      await _pumpAndAwait(tester, () => dispatcher.longPress(text: 'Item 1'));
      expect(down, 1);
    });

    testWidgets(
        'an enabled tap surface inside a disabled ListTile is the one tapped',
        (tester) async {
      var learned = 0;
      await pumpPage(
        tester,
        ListTile(
          enabled: false,
          title: GestureDetector(
            onTap: () => learned++,
            child: const Text('Learn more'),
          ),
        ),
      );
      await _pumpAndAwait(tester, () => dispatcher.tap(text: 'Learn more'));
      expect(learned, 1);
    });

    testWidgets(
        'a tooltip that opens on tap reacts to a tap; a default one reacts '
        'to a long press', (tester) async {
      await pumpPage(
        tester,
        const Center(
          child: Tooltip(
            message: 'Why it is off',
            triggerMode: TooltipTriggerMode.tap,
            child: ElevatedButton(onPressed: null, child: Text('Pay')),
          ),
        ),
      );
      expect(
          await _failureOf(tester, () => dispatcher.tap(text: 'Pay')), isNull);
      expect(find.text('Why it is off'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await pumpPage(
        tester,
        const Center(
          child: Tooltip(
            message: 'Hold for help',
            child: ElevatedButton(onPressed: null, child: Text('Send')),
          ),
        ),
      );
      expect(await _failureOf(tester, () => dispatcher.longPress(text: 'Send')),
          isNull);
    });

    testWidgets(
        'a label under a callback-less page wrapper is a plain label, not a '
        'disabled control', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: GestureDetector(
          child: const Scaffold(
            body: InkWell(child: Center(child: Text('Welcome'))),
          ),
        ),
      ));
      final failure = await _failureOf(
          tester, () => dispatcher.tap(text: 'Welcome'));
      if (failure != null) {
        expect((failure as ActionFailure).message,
            isNot(contains('is disabled')));
      }
      await pumpPage(
        tester,
        Column(children: [
          const InkWell(
            onTap: null,
            child: Padding(padding: EdgeInsets.all(12), child: Text('Ink')),
          ),
          GestureDetector(
            child: const Padding(
              padding: EdgeInsets.all(12),
              child: Text('Bare'),
            ),
          ),
        ]),
      );
      for (final label in ['Ink', 'Bare']) {
        final refusal =
            await _failureOf(tester, () => dispatcher.tap(text: label));
        if (refusal != null) {
          expect((refusal as ActionFailure).message,
              isNot(contains('is disabled')));
        }
      }
    });

    testWidgets('a coordinate tap is not gated by the control state',
        (tester) async {
      await pumpPage(
        tester,
        const Center(
          child: ElevatedButton(onPressed: null, child: Text('Pay')),
        ),
      );
      final at = tester.getCenter(find.text('Pay'));
      final reached = await _pumpAndAwait(tester, () => dispatcher.tapAt(at));
      expect(reached, contains('Pay'));
    });
  });
}

void _noop() {}
