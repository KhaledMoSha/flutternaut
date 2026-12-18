part of '../tree_walker.dart';

/// The route whose `_ModalScopeStatus` inherited widget [element] is, or
/// null for any other element. Every [ModalRoute] builds exactly one,
/// directly above its page, so this identifies route boundaries in the
/// element tree. The widget class is private to the framework; its
/// `route` field is read dynamically, and a framework change that
/// removes it throws rather than silently hiding every route.
ModalRoute<Object?>? _routeOfScope(Element element) {
  if (element is! InheritedElement ||
      element.widget.runtimeType.toString() != '_ModalScopeStatus') {
    return null;
  }
  final Object? route = (element.widget as dynamic).route;
  return route is ModalRoute<Object?> ? route : null;
}

/// How far up [_animationKind] looks for the owning widget: a spinner or
/// Lottie builds its animated widgets a handful of elements below itself.
const int _animationOwnerHops = 8;

/// Route transitions, content animations and which routes are hidden.
extension TreeWalkerRoutes on TreeWalker {
  /// Whether a **route transition** is in progress right now — a page push
  /// or pop, a dialog, bottom sheet or menu opening or closing, or an
  /// interactive back-swipe. This is what `/wait_for_idle` waits for, what
  /// the dump's `animating` flag reports and what refuses every tap-like
  /// gesture ([transitionRefusal], bridge protocol 1.11.0): mid-transition
  /// the page under the pointer is still sliding or fading, and Flutter
  /// ignores pointers only on a closing route — a page opening takes them.
  /// A route in a part of the tree that is not showing never counts (see
  /// [_scanTransitions]).
  ///
  /// Continuous content animations (a spinner, a Lottie loop, a live map
  /// feed) are deliberately NOT transitions — they never end, so waiting
  /// for them can never succeed. They are reported separately by
  /// [runningAnimations].
  bool get isTransitioning => _transitionState().transitioning;

  /// The on-screen content animations running right now, by kind
  /// (`spinner`, `lottie`, `shimmer`, `animation`) → count. Excludes route
  /// transitions (see [isTransitioning]) and anything hidden — offstage
  /// tabs, routes underneath, faded-out layers — so the readout only names
  /// motion the user can actually see.
  ///
  /// The signal is the tree, not the scheduler: an [AnimatedWidget]
  /// (`AnimatedBuilder`, `SlideTransition`, …) or [FadeTransition] whose
  /// [Animation] is mid-flight. A focused field's blinking caret and a
  /// tap's ink ripple keep tickers alive without driving such a widget and
  /// are not reported.
  Map<String, int> runningAnimations() {
    final root = WidgetsBinding.instance.rootElement;
    if (root == null) return const {};
    final routeAnimations = _transitionState().routeAnimations;
    final layers = _routeLayers();
    final screen = _screenSize;
    final counts = <String, int>{};
    // One owner widget (a CircularProgressIndicator, a Lottie) typically
    // drives several animated widgets; each owner counts once.
    final owners = <Element>{};

    void visit(Element element) {
      final animation = _drivingAnimation(element.widget);
      if (animation != null &&
          animation.isAnimating &&
          !_derivesFrom(animation, routeAnimations) &&
          _isOnScreen(element, screen) &&
          !layers.hides(element)) {
        final (kind, owner) = _animationKind(element);
        if (owners.add(owner)) counts[kind] = (counts[kind] ?? 0) + 1;
      }
      element.visitChildren(visit);
    }

    root.visitChildren(visit);
    return counts;
  }

  /// Every [ModalRoute] currently in the tree, read off the
  /// `_ModalScopeStatus` inherited widget each route builds. Reading the
  /// route through the element — instead of `ModalRoute.of(context)` —
  /// registers no dependency, so inspecting the app never makes it rebuild.
  List<ModalRoute<Object?>> _modalRoutes() =>
      [for (final (route, _) in _modalRouteScopes()) route];

  /// Every [ModalRoute] currently in the tree with the `_ModalScopeStatus`
  /// element it was read from (see [_modalRoutes]).
  List<(ModalRoute<Object?>, Element)> _modalRouteScopes() {
    final root = WidgetsBinding.instance.rootElement;
    if (root == null) return const [];
    final routes = <(ModalRoute<Object?>, Element)>[];
    void visit(Element element) {
      final route = _routeOfScope(element);
      if (route != null) routes.add((route, element));
      element.visitChildren(visit);
    }

    root.visitChildren(visit);
    return routes;
  }

  ({bool transitioning, Set<Animation<Object?>> routeAnimations})
      _transitionState() {
    final state = _scanTransitions();
    return (
      transitioning: state.moving != null,
      routeAnimations: state.animations,
    );
  }

  /// Why a tap must not be dispatched right now: a route transition is in
  /// progress (see [isTransitioning]) — the page, dialog or sheet it moves
  /// is sliding or fading, so a tap could land on a widget that is not
  /// where it was measured, or on a page that is about to cover it. Null
  /// when no route moves. The reason names what moves, e.g. `a page
  /// transition is in progress (/checkout opening)`. Read-only: the caller
  /// refuses and the engine re-tries the step until the transition ends.
  String? transitionRefusal() {
    final moving = _scanTransitions().moving;
    return moving == null ? null : 'a $moving is in progress';
  }

  /// One pass over the routes: every route animation (so content
  /// animations derived from them are not counted as content), and the
  /// first route transition that is moving, described for a person — or
  /// null when none is.
  ///
  /// A route in a part of the tree that is not showing is never moving:
  /// under `TickerMode(enabled: false)` (an inactive `CupertinoTabScaffold`
  /// tab, a go_router shell branch, an offstage overlay entry) or an
  /// active `Offstage`. Its ticker is muted there, but a muted ticker stays
  /// active, so a push or pop started in a hidden tab reads as "animating"
  /// until the tab is shown again — and would block every tap meanwhile.
  ({String? moving, Set<Animation<Object?>> animations}) _scanTransitions() {
    String? moving;
    var anyMoving = false;
    final animations = <Animation<Object?>>{};
    for (final (route, scope) in _modalRouteScopes()) {
      final primary = route.animation;
      final secondary = route.secondaryAnimation;
      if (primary != null) animations.add(primary);
      if (secondary != null) animations.add(secondary);
      if (moving != null || _isMuted(scope)) continue;
      final gesture = route.navigator?.userGestureInProgress ?? false;
      if (gesture || (primary?.isAnimating ?? false)) {
        moving = gesture ? 'back-swipe' : _transitionOf(route, primary!);
      } else if (secondary?.isAnimating ?? false) {
        // The route under one that opens or closes: it moves too, but the
        // route whose own animation runs names the transition better.
        anyMoving = true;
      }
    }
    if (moving == null && anyMoving) moving = 'route transition';
    return (moving: moving, animations: animations);
  }

  /// What [route], whose own animation runs, is doing: `page transition
  /// (/checkout opening)`, `popup (dialog, sheet or menu) transition
  /// (closing)`.
  String _transitionOf(ModalRoute<Object?> route, Animation<double> primary) {
    final direction =
        primary.status == AnimationStatus.reverse ? 'closing' : 'opening';
    final kind = route is PopupRoute ? 'popup (dialog, sheet or menu)' : 'page';
    final name = route.settings.name;
    final named = name == null || name.isEmpty ? '' : '$name ';
    return '$kind transition ($named$direction)';
  }

  /// Whether [scope] sits where nothing animates for the user: under a
  /// `TickerMode(enabled: false)` or an active `Offstage`. The `TickerMode`
  /// widget is read off the ancestors (no dependency registered, and no
  /// `TickerMode.of`, deprecated after Flutter 3.35).
  bool _isMuted(Element scope) {
    var muted = false;
    scope.visitAncestorElements((ancestor) {
      final widget = ancestor.widget;
      if (widget is TickerMode && !widget.enabled) muted = true;
      return !muted;
    });
    return muted || _isOffstage(scope);
  }

  /// The [Animation] driving [widget], if it is an animation-driven widget:
  /// an [AnimatedWidget] (`SlideTransition`, `AnimatedBuilder`,
  /// `ListenableBuilder`) whose listenable is an animation, or a
  /// [FadeTransition] (a render-object widget, not an [AnimatedWidget]).
  /// Implicitly animated widgets (`AnimatedContainer`, …) keep their
  /// controller protected and are not detected.
  Animation<Object?>? _drivingAnimation(Widget widget) {
    if (widget is AnimatedWidget) {
      final l = widget.listenable;
      return l is Animation<Object?> ? l : null;
    }
    if (widget is FadeTransition) return widget.opacity;
    if (widget is SliverFadeTransition) return widget.opacity;
    return null;
  }

  /// Whether [animation] is, or is derived from (curved, driven through a
  /// tween, proxied, reversed), one of the route [roots] — i.e. it is part
  /// of a route transition, not content animation.
  bool _derivesFrom(
    Animation<Object?> animation,
    Set<Animation<Object?>> roots,
  ) {
    Animation<Object?>? current = animation;
    for (var hops = 0; current != null && hops < 16; hops++) {
      if (roots.contains(current)) return true;
      final Object withParent = current;
      if (withParent is AnimationWithParentMixin<Object?>) {
        current = withParent.parent;
      } else if (current is ProxyAnimation) {
        current = current.parent;
      } else if (current is TrainHoppingAnimation) {
        current = current.currentTrain;
      } else if (current is CompoundAnimation<Object?>) {
        return _derivesFrom(current.first, roots) ||
            _derivesFrom(current.next, roots);
      } else {
        current = null;
      }
    }
    return false;
  }

  /// Names what kind of content animation [element] belongs to, by the
  /// nearest recognisable owner widget a few levels up, and returns that
  /// owner so the several animated widgets one spinner builds count once.
  (String, Element) _animationKind(Element element) {
    String? kind;
    Element owner = element;
    var hops = 0;
    void check(Element e) {
      final name = e.widget.runtimeType.toString();
      if (name.contains('ProgressIndicator') ||
          name.contains('ActivityIndicator') ||
          name.contains('Spinner') ||
          name.contains('Spinkit')) {
        kind = 'spinner';
      } else if (name.startsWith('Lottie')) {
        kind = 'lottie';
      } else if (name.contains('Shimmer') || name.contains('Skeleton')) {
        kind = 'shimmer';
      }
      if (kind != null) owner = e;
    }

    check(element);
    if (kind == null) {
      element.visitAncestorElements((ancestor) {
        check(ancestor);
        hops++;
        return kind == null && hops < _animationOwnerHops;
      });
    }
    return (kind ?? 'animation', owner);
  }

  /// The refusal for [element] when it sits on a page, dialog or sheet that
  /// another route shown above it hides from the user (an opaque page pushed
  /// over it, a dialog or sheet with its barrier); null when its route is
  /// showing, or is merely closing (the pop transition has its own refusal).
  /// Without it the hit-test gate would only say "occluded" about whatever
  /// the top page paints over the widget. Read-only: nothing waits or
  /// settles.
  String? hiddenRouteRefusal(Element element) {
    final hidden = _routeLayers()._hidden;
    if (hidden.isEmpty) return null;
    String? refusal;
    element.visitAncestorElements((ancestor) {
      final route = _routeOfScope(ancestor);
      if (route == null || !hidden.contains(route)) return true;
      if (route.animation?.status == AnimationStatus.reverse) return true;
      final name = route.settings.name;
      final named = name == null || name.isEmpty ? '' : ' (hidden route $name)';
      refusal = 'is on a page hidden behind the page on top$named — it '
          'cannot be acted on until that page closes';
      return false;
    });
    return refusal;
  }

  /// A snapshot of which routes are hidden right now (see [_RouteLayers]).
  _RouteLayers _routeLayers() {
    final routes = _modalRoutes();
    final hidden = <ModalRoute<Object?>>{};
    final underOpaque = <ModalRoute<Object?>>{};
    final coveredBy = <ModalRoute<Object?>, ModalRoute<Object?>>{};
    for (var i = 0; i < routes.length; i++) {
      final route = routes[i];
      if (route.animation?.status == AnimationStatus.reverse) {
        hidden.add(route); // being closed
        continue;
      }
      for (var j = i + 1; j < routes.length; j++) {
        final above = routes[j];
        if (!identical(above.navigator, route.navigator)) continue;
        final status = above.animation?.status;
        final shown = status == AnimationStatus.forward ||
            status == AnimationStatus.completed;
        if (!shown || !_hidesRoutesBelow(above)) continue;
        hidden.add(route);
        coveredBy.putIfAbsent(route, () => above);
        // An opaque page anywhere above takes the whole screen: the route
        // is not merely under an overlay.
        if (above.opaque) {
          underOpaque.add(route);
          break;
        }
      }
    }
    return _RouteLayers(hidden, underOpaque: underOpaque, coveredBy: coveredBy);
  }

  /// Whether [route], once shown, hides the routes below it in its
  /// navigator from a user: an opaque page, or any popup (dialog, bottom
  /// sheet, menu) or barrier-carrying route — its barrier takes every
  /// pointer outside it and dims what is underneath.
  bool _hidesRoutesBelow(ModalRoute<Object?> route) =>
      route.opaque || route is PopupRoute || route.barrierColor != null;
}

/// Which [ModalRoute]s are hidden from the user at one instant: a route
/// that is closing (its primary animation reversing), or one with a
/// shown opaque/popup/barrier route above it in the same navigator. An
/// element is hidden when any route enclosing it is — a dialog on the
/// root navigator hides a nested navigator's pages too.
class _RouteLayers {
  _RouteLayers(
    this._hidden, {
    Set<ModalRoute<Object?>> underOpaque = const {},
    Map<ModalRoute<Object?>, ModalRoute<Object?>> coveredBy = const {},
  })  : _underOpaque = underOpaque,
        _coveredBy = coveredBy;

  final Set<ModalRoute<Object?>> _hidden;

  /// The hidden routes with a shown **opaque** page above them: nothing of
  /// them shows, as opposed to a page dimmed under a dialog's barrier.
  final Set<ModalRoute<Object?>> _underOpaque;

  /// For a route hidden by a route above it, the first such route above.
  final Map<ModalRoute<Object?>, ModalRoute<Object?>> _coveredBy;

  /// Whether [element] sits on a hidden route.
  bool hides(Element element) {
    if (_hidden.isEmpty) return false;
    var hidden = false;
    element.visitAncestorElements((ancestor) {
      final route = _routeOfScope(ancestor);
      if (route != null && _hidden.contains(route)) {
        hidden = true;
        return false;
      }
      return true;
    });
    return hidden;
  }

  /// Whether the route owning the `_ModalScopeStatus` [scope] is hidden.
  bool hidesScope(Element scope) {
    final route = _routeOfScope(scope);
    return route != null && _hidden.contains(route);
  }

  /// How the routes enclosing [element] hide it ([_RouteCover]): under an
  /// opaque page when any of them is, else closing when any of them is,
  /// else under an overlay route (a dialog, sheet, menu or barrier) — with
  /// that route's type as `by` — or [_RouteCoverKind.none].
  _RouteCover coverOf(Element element) {
    if (_hidden.isEmpty) return const _RouteCover(_RouteCoverKind.none);
    var kind = _RouteCoverKind.none;
    String? by;
    element.visitAncestorElements((ancestor) {
      final route = _routeOfScope(ancestor);
      if (route == null || !_hidden.contains(route)) return true;
      if (_underOpaque.contains(route)) {
        kind = _RouteCoverKind.opaquePage;
        return false;
      }
      final above = _coveredBy[route];
      if (above == null) {
        kind = _RouteCoverKind.closing;
      } else if (kind == _RouteCoverKind.none) {
        kind = _RouteCoverKind.overlay;
        by = _routeTypeName(above);
      }
      return true;
    });
    return _RouteCover(kind, by: kind == _RouteCoverKind.overlay ? by : null);
  }

  /// A route's type without its type argument: `DialogRoute`.
  static String _routeTypeName(ModalRoute<Object?> route) {
    final name = route.runtimeType.toString();
    final generic = name.indexOf('<');
    return generic < 0 ? name : name.substring(0, generic);
  }
}

/// How a hidden route hides the widgets on it ([_RouteLayers.coverOf]).
enum _RouteCoverKind {
  /// The route is showing.
  none,

  /// The route is closing (its pop transition runs).
  closing,

  /// An opaque page is shown above the route.
  opaquePage,

  /// A dialog, sheet, menu or barrier route is shown above the route, and
  /// no opaque page is.
  overlay,
}

/// How the routes around a widget hide it, and — under an overlay route —
/// which route is in front (`DialogRoute`).
class _RouteCover {
  const _RouteCover(this.kind, {this.by});

  /// How the widget's route is hidden.
  final _RouteCoverKind kind;

  /// The overlay route in front, for [_RouteCoverKind.overlay].
  final String? by;
}
