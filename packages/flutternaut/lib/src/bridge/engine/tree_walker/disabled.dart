part of '../tree_walker.dart';

/// How far above a pointer listener the gesture detector that built it sits
/// (`RawGestureDetector > _GestureSemantics > Listener`).
const int _listenerOwnerHops = 2;

/// Widget type names of a tooltip, which listens for pointers to show its
/// bubble.
const Set<String> _tooltipTypes = {'Tooltip', 'RawTooltip'};

/// How far above its pointer listener a tooltip widget sits.
const int _tooltipHops = 8;

/// How far above its pointer listener a [Navigator] sits.
const int _navigatorHops = 5;

/// A tap on a disabled control does nothing (bridge protocol 1.12.0): the
/// rule that refuses it, shared by every tap-like gesture and by typing.
extension TreeWalkerDisabled on TreeWalker {
  /// The control that makes a tap on [element] at the global [point]
  /// pointless because it is disabled, described for a message
  /// (`FilledButton "Log in"`), or null when the tap may go ahead.
  ///
  /// [element] passed the hit-test gate ([TreeWalkerTap.tapReach]); this
  /// asks the one remaining question — would anything react? A pointer goes
  /// to every listener on its hit path, so a refusal needs all of these to
  /// hold, and a control a finger would get a reaction from is never
  /// refused:
  ///
  ///  1. The control that owns [element] ([stateOwner], the rule behind the
  ///     `/screen` dump's `enabled` and the state assertions) says it is
  ///     disabled, and it is a control that says so itself: a Material or
  ///     Cupertino control ([_ownState]) or a custom `*Button`. A widget
  ///     that is part of no control has no state, and a bare `InkWell` /
  ///     `GestureDetector` with no callbacks is as often a wrapper as a
  ///     switched-off control: both are tapped as before.
  ///  2. Nothing inside that control takes the pointer at [point]
  ///     ([_reactsInside]): no gesture detector with a recognizer, no raw
  ///     `Listener` with a down or up callback, no tooltip the gesture
  ///     opens — a custom button that fires on `onTapUp`, a `Listener`-based
  ///     control, an enabled `GestureDetector` in a disabled `ListTile`'s
  ///     title. A declared control's own detector is not counted (a disabled
  ///     `CupertinoButton` keeps a recognizer registered and does nothing).
  ///  3. Nothing around it takes the pointer either ([_reactsAround],
  ///     [_handlerWraps]): no tap handler and no raw `Listener` among its
  ///     ancestors on the hit path — a card or row with its own `onTap`
  ///     around a disabled button, the picker idiom `InkWell(onTap) >
  ///     TextField(enabled: false)`, a drag handle around a disabled tile.
  ///     One kind of ancestor does not count: a **page wrapper**, showing at
  ///     least half the screen's height (a keyboard-dismissing
  ///     `GestureDetector` around a form, an app-wide inactivity listener,
  ///     the Navigator) — it reacts to every tap on the page, which is not
  ///     the tap a step on a disabled button means.
  ///
  /// [labelOf] ties the label run that finds the owner: visible text, or
  /// the accessibility label for a `semantics` locator. [longPress] says
  /// the gesture is a long press (a default tooltip opens on that, not on a
  /// tap). Read-only.
  String? disabledTapRefusal(
    Element element,
    Offset point, {
    required String? Function(Element) labelOf,
    bool longPress = false,
  }) {
    final owner = stateOwner(element, labelOf: labelOf, descend: true);
    if (owner == null || _elementState(owner) != false) return null;
    final declared = _ownState(owner.widget) != null;
    if (!declared && !_isNamedButton(owner.widget)) return null;
    final ownerRo = owner.renderObject;
    if (ownerRo == null || !ownerRo.attached) return null;
    final root = _rootRenderObject(ownerRo);
    if (root is! RenderView) return null;

    final hit = _hitTest(root, point);
    final probe = _PointerProbe(owner, ownerRo, declared, longPress);
    if (_reactsInside(probe, hit) || _reactsAround(probe, hit)) return null;
    final top = _frontmost(hit);
    if (top != null && _handlerWraps(top, ownerRo) != null) return null;
    return describeControl(owner);
  }

  /// The disabled field that makes typing into [editable] (an
  /// [EditableText] element) pointless, described for a message
  /// (`TextField "Name"`), or null when the field takes input. Disabled is
  /// what Flutter itself goes by: `TextField.enabled`, else its
  /// `InputDecoration.enabled`; `CupertinoTextField.enabled`. A `readOnly`
  /// field is not disabled, and a bare [EditableText] has no enabled state.
  String? disabledFieldRefusal(Element editable) {
    final wrapper = _fieldWrapperOf(editable);
    if (wrapper == null) return null;
    final w = wrapper.widget;
    final enabled = switch (w) {
      TextField() => w.enabled ?? w.decoration?.enabled ?? true,
      CupertinoTextField() => w.enabled,
      _ => true,
    };
    return enabled ? null : describeControl(wrapper);
  }

  /// Whether a pointer listener inside the probed control is on the hit
  /// path [hit] and reacts to the pointer ([_takesPointer]) — other than
  /// the detector a declared control builds for itself ([_isOwnDetector]).
  bool _reactsInside(_PointerProbe probe, HitTestResult hit) {
    for (final entry in hit.path) {
      final target = entry.target;
      if (target is! RenderPointerListener ||
          !_isRenderAncestorOrSelf(probe.ownerRo, target)) {
        continue;
      }
      final element = _elementOwning(target);
      // A listener whose widget cannot be found is assumed to react: an
      // unproven "nothing happens" never refuses a tap.
      if (element == null) return true;
      if (!_takesPointer(target, element, probe)) continue;
      if (probe.declared && _isOwnDetector(element, probe.owner)) continue;
      return true;
    }
    return false;
  }

  /// Whether an ancestor of the probed control on the hit path [hit] reacts
  /// to the pointer: a tap handler ([_isTapHandler] — a card or row with
  /// `onTap` or `onLongPress`) or a raw `Listener` with a down or up
  /// callback (a drag handle). The Navigator's own listener and a page
  /// wrapper ([_isPageWrapper]) do not count.
  bool _reactsAround(_PointerProbe probe, HitTestResult hit) {
    final screen = _screenSize;
    for (final entry in hit.path) {
      final target = entry.target;
      if (target is! RenderPointerListener ||
          identical(target, probe.ownerRo) ||
          !_isRenderAncestorOrSelf(target, probe.ownerRo)) {
        continue;
      }
      final element = _elementOwning(target);
      if (element == null) return true;
      final reacts = _detectorOf(element) != null
          ? _isTapHandler(target)
          : _takesPointer(target, element, probe) &&
              !_hasAncestorWidget<Navigator>(element, _navigatorHops);
      if (reacts && !_isPageWrapper(element, screen)) return true;
    }
    return false;
  }

  /// Whether [element] shows at least half the [screen]'s height — the
  /// `near` locator's page-wrapper rule ([_isNearContainer]). With the
  /// screen size unknown nothing is a page wrapper.
  bool _isPageWrapper(Element element, Size? screen) {
    if (screen == null) return false;
    final visible = _visibleRect(element, screen);
    return visible != null && visible.height >= screen.height / 2;
  }

  /// Whether the pointer listener [listener] (owned by [element]) does
  /// something with the probed gesture: it belongs to a gesture detector
  /// holding at least one recognizer (any kind — a disabled `InkWell` or
  /// `GestureDetector` registers none), it is a tooltip's listener and the
  /// gesture opens the tooltip ([_tooltipOpens]), or it is any other raw
  /// `Listener` with a down or up callback.
  bool _takesPointer(
    RenderPointerListener listener,
    Element element,
    _PointerProbe probe,
  ) {
    final detector = _detectorOf(element);
    if (detector != null) {
      return (detector.widget as RawGestureDetector).gestures.isNotEmpty;
    }
    final tooltip = _tooltipOf(element);
    if (tooltip != null) return _tooltipOpens(tooltip, probe.longPress);
    return listener.onPointerDown != null || listener.onPointerUp != null;
  }

  /// The `RawGestureDetector` element that built the pointer listener
  /// [listener], or null for a raw `Listener`.
  Element? _detectorOf(Element listener) {
    Element? detector;
    var hops = 0;
    listener.visitAncestorElements((ancestor) {
      if (ancestor.widget is RawGestureDetector) {
        detector = ancestor;
        return false;
      }
      return ++hops < _listenerOwnerHops;
    });
    return detector;
  }

  /// Whether the pointer listener [listener] is the detector the declared
  /// control [owner] builds for itself: a gesture detector with no other
  /// detector or listener between it and [owner]. A detector nested deeper
  /// (an enabled `GestureDetector` in a tile's title) is the app's own.
  bool _isOwnDetector(Element listener, Element owner) {
    final detector = _detectorOf(listener);
    if (detector == null) return false;
    var own = false;
    detector.visitAncestorElements((ancestor) {
      if (identical(ancestor, owner)) {
        own = true;
        return false;
      }
      final widget = ancestor.widget;
      return widget is! RawGestureDetector && widget is! Listener;
    });
    return own;
  }

  /// The tooltip widget whose own listener [listener] (the element of a raw
  /// `Listener`) is — nothing but single-child framework wrappers lie
  /// between the two — or null when it is some other listener.
  Widget? _tooltipOf(Element listener) {
    Widget? tooltip;
    var hops = 0;
    listener.visitAncestorElements((ancestor) {
      final widget = ancestor.widget;
      if (_tooltipTypes.contains(widget.runtimeType.toString())) {
        tooltip = widget;
        return false;
      }
      // Another listener or detector in between: this one is the app's.
      if (widget is Listener || widget is RawGestureDetector) return false;
      return ++hops < _tooltipHops;
    });
    return tooltip;
  }

  /// Whether the gesture opens [tooltip]: a tap when its `triggerMode` is
  /// tap, a long press when it is long press (the default, also taken when
  /// the widget leaves it to the theme). The field is read dynamically: the
  /// widget that carries it differs between Flutter versions.
  bool _tooltipOpens(Widget tooltip, bool longPress) {
    final Object? mode = (tooltip as dynamic).triggerMode;
    if (mode == TooltipTriggerMode.manual) return false;
    if (mode == TooltipTriggerMode.tap) return !longPress;
    return longPress;
  }
}

/// What [TreeWalkerDisabled.disabledTapRefusal] asks about: the disabled
/// control, its render object, whether it declares its own state (a
/// Material or Cupertino control) and whether the gesture is a long press.
class _PointerProbe {
  const _PointerProbe(this.owner, this.ownerRo, this.declared, this.longPress);

  final Element owner;
  final RenderObject ownerRo;
  final bool declared;
  final bool longPress;
}
