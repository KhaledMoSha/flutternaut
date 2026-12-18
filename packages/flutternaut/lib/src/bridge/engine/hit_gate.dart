part of 'gesture_dispatcher.dart';

/// The hit-test gate every tap-like gesture passes before a pointer goes
/// down: the target must be reachable by a tap right now, no route
/// transition may be running (bridge protocol 1.11.0), and the control the
/// tap lands on must not be disabled (1.12.0). A refusal dispatches
/// nothing; the engine re-tries the step for its timeout, so a refusal
/// naming a passing state (a transition, a splash, a scroll, a button that
/// enables once a form is valid) resolves on its own.
extension GestureDispatcherHitGate on GestureDispatcher {
  /// Confirms the matched [element] is tappable, returning the point to tap,
  /// or throwing [ActionFailure] saying why not ([TreeWalkerTap.tapReach],
  /// then [TreeWalkerDisabled.disabledTapRefusal]). [gate] says what the
  /// disabled check needs to know about the step ([_GateStep]).
  Offset _confirmHittable(
    Element element,
    String desc, {
    _GateStep gate = (bySemantics: false, longPress: false),
  }) {
    switch (_reachOf(element, gate)) {
      case TapReachable(:final point):
        return point;
      case TapRefused(:final refusal, :final blocker, :final center):
        final at = center == null ? '' : ' at ${_fmtOffset(center)}';
        throw ActionFailure(switch (refusal) {
          TapRefusal.notLaidOut =>
            '$desc exists but has no on-screen geometry (not laid out).',
          TapRefusal.offScreen => '$desc is present$at but not on screen: '
              'it is $blocker.',
          TapRefusal.nothingHit =>
            '$desc is present$at but no widget receives pointers there.',
          TapRefusal.transitioning => '$desc is present$at but $blocker — '
              'a tap waits for it to end.',
          TapRefusal.covered => '$desc is present$at but a tap there would '
              'reach $blocker instead — it is occluded or off-screen.',
          TapRefusal.hiddenRoute => '$desc $blocker.',
          TapRefusal.inputBlocked => '$desc is visible$at but takes no taps '
              'right now: $blocker swallows the pointer before it gets '
              'there.',
          TapRefusal.disabled => '$desc is present$at but its control '
              '$blocker is disabled — a tap would do nothing. A tap waits '
              'for it to be enabled; to check that it stays disabled, use '
              'expect_disabled.',
        });
    }
  }

  /// Where a tap reaches [element], with one more refusal than
  /// [TreeWalkerTap.tapReach] knows: a reachable point on a disabled
  /// control ([TapRefusal.disabled], the blocker naming the control).
  TapReach _reachOf(Element element, _GateStep gate) {
    final reach = walker.tapReach(element);
    if (reach is! TapReachable) return reach;
    final disabled = walker.disabledTapRefusal(
      element,
      reach.point,
      labelOf: gate.bySemantics ? walker.semanticsOf : walker.textRunLabel,
      longPress: gate.longPress,
    );
    if (disabled == null) return reach;
    return TapRefused(
      TapRefusal.disabled,
      blocker: disabled,
      center: reach.point,
    );
  }

  /// Refuses a coordinate tap at [at] while a route transition runs (see
  /// [TreeWalkerRoutes.transitionRefusal]): the page under the point is
  /// still moving.
  void _refuseWhileTransitioning(Offset at) {
    final transition = walker.transitionRefusal();
    if (transition == null) return;
    throw ActionFailure(
      'Point ${_fmtOffset(at)} was not tapped: $transition — a tap waits '
      'for it to end.',
    );
  }

  /// Resolves the point to act on for a `near` locator: the [nth]
  /// unlabeled interactive element (left-to-right) in the row of the
  /// unique on-screen [anchorText]. Every failure is loud and explains
  /// itself; the resolved control passes the same hit-test gate as any
  /// ordinary tap target.
  Future<Offset> resolveNearActable(
    String anchorText,
    int nth, {
    bool longPress = false,
  }) async {
    final anchors = walker.findOnScreenElementsByText(anchorText);
    if (anchors.isEmpty) {
      throw ActionFailure(
        'No on-screen text "$anchorText" to anchor near.',
      );
    }
    if (anchors.length > 1) {
      throw ActionFailure(
        'Anchor text "$anchorText" is ambiguous: ${anchors.length} on-screen '
        'matches — ${_describeCandidates(anchors)}. A near anchor must be '
        'unique on screen.',
      );
    }

    final candidates = walker.unlabeledInteractiveNear(anchors.single);
    if (candidates.isEmpty) {
      throw ActionFailure(
        'No unlabeled interactive control shares the row of "$anchorText".',
      );
    }
    if (nth < 0 || nth >= candidates.length) {
      throw ActionFailure(
        'nth $nth is out of range: ${candidates.length} unlabeled control(s) '
        'share the row of "$anchorText".',
      );
    }

    final element = candidates[nth];
    await _ensureVisible(element);
    return _confirmHittable(
      element,
      'control near "$anchorText" (nth $nth)',
      gate: (bySemantics: false, longPress: longPress),
    );
  }

  /// Resolves the editable field for a `type`/`clear` target and confirms
  /// it is on-screen, tappable and enabled, returning the point to tap to
  /// focus it and its [EditableTextState]. Throws [ActionFailure] when the
  /// locator resolves to no editable field, the field is occluded /
  /// off-screen, or its `TextField` / `CupertinoTextField` is disabled
  /// (bridge protocol 1.12.0 — the value was written into a disabled field
  /// before, which no person can do).
  ///
  /// Unlike [GestureDispatcher.tap], the gate is applied to the *field*,
  /// since a label locator (e.g. `InputDecoration.labelText`) is not itself
  /// the interactive target — it merely identifies the field to type into.
  ///
  /// A field that already holds keyboard focus skips the gate and the
  /// focus tap (the returned point is null): the app focused it, so it
  /// accepts keystrokes wherever its pixels are — this is how a hidden
  /// OTP input, focused by tapping its visible digit box, is typed into.
  Future<(Offset?, EditableTextState)> _resolveActableField({
    String? key,
    String? text,
  }) async {
    final desc = _describeLocator(key: key, text: text);
    final element = key != null
        ? walker.findEditableElementByKey(key)
        : (text != null ? walker.findEditableElementByText(text) : null);
    if (element == null) {
      throw ActionFailure('No editable text field found for $desc.');
    }
    final state = walker.editableStateOf(element);
    if (state == null) {
      throw ActionFailure(
        '$desc resolved to a widget that is not an editable text field.',
      );
    }
    if (state.widget.focusNode.hasFocus) return (null, state);

    final disabled = walker.disabledFieldRefusal(element);
    if (disabled != null) {
      throw ActionFailure(
        '$desc names the field $disabled, which is disabled — nothing can '
        'be typed into it. The step waits for it to be enabled; to check '
        'that it stays disabled, use expect_disabled.',
      );
    }
    await _ensureVisible(element);
    return (_confirmHittable(element, desc), state);
  }

  /// Taps [point] to focus a field before driving its text value.
  Future<void> _focusField(Offset point) async {
    final session = _beginPointer(point);
    await _pumpFrames();
    await session.end(point);
    await _pumpFrames(count: 3);
  }
}

/// What the disabled gate needs to know about the step a target is
/// resolved for: whether its locator was a `semantics` one (the control is
/// then found through its accessibility label, not its visible text), and
/// whether the gesture is a long press (a tooltip, a drag handle take that,
/// not a tap).
typedef _GateStep = ({bool bySemantics, bool longPress});
