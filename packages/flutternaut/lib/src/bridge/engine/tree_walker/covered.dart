part of '../tree_walker.dart';

/// The opt-in read of what an overlay covers — `GET /screen?covered=1`
/// (bridge protocol 1.12.0).
extension TreeWalkerCovered on TreeWalker {
  /// The addressable widgets that are laid out on screen with another layer
  /// in front of all of them ([PlacementState.covered]): what is under a
  /// tour's scrim, a coach mark, a dialog's barrier or a bottom sheet.
  ///
  /// A flat list, in tree order, of nodes carrying `type`, `key` / `text` /
  /// `semantics` (at least one — a widget no locator can name is left out),
  /// `rect` (the part of it inside the screen and its clipping ancestors)
  /// and `covered_by`. It is a separate walk with a separate answer: the
  /// `/screen` dump's `elements` never holds a covered widget, and nothing
  /// here takes an `nth`, a `scrollIndex` or a ref — a covered widget
  /// cannot be tapped, only checked (`/placement`).
  ///
  /// Not listed: a widget on a page under an opaque page, on a closing
  /// route, offstage, off screen or faded out — those are not under an
  /// overlay. As in the dump, a text that only repeats the label of the
  /// covered control it sits in is that control's own text, not a second
  /// entry.
  List<Map<String, dynamic>> coveredNodes() {
    final root = WidgetsBinding.instance.rootElement;
    if (root == null) return const [];
    final screen = _screenSize;
    final layers = _routeLayers();
    final nodes = <Map<String, dynamic>>[];

    void walk(Element element, String? parentLabel) {
      var label = parentLabel;
      final node = _coveredNode(element, screen, layers, parentLabel);
      if (node != null) {
        nodes.add(node);
        final text = node['text'];
        if (text is String && text.isNotEmpty) label = text;
      }
      element.visitChildren((child) => walk(child, label));
    }

    root.visitChildren((child) => walk(child, null));
    return nodes;
  }

  /// [element]'s entry in the covered list, or null when it is not an
  /// addressable covered widget (see [coveredNodes]).
  Map<String, dynamic>? _coveredNode(
    Element element,
    Size? screen,
    _RouteLayers layers,
    String? parentLabel,
  ) {
    final widget = element.widget;
    if (_scrollContainerName(widget) != null) return null;
    // A LayoutId is the framework's keyed slot (Scaffold body), not an entry.
    if (widget is LayoutId || !_isMeaningful(element)) return null;
    if (!_isOnScreen(element, screen)) return null;
    final result = _overlayVerdict(element, screen, layers, '');
    if (result.state != PlacementState.covered) return null;

    final key = TreeWalker.keyOf(widget);
    final text = textRunLabel(element);
    final semantics = semanticsOf(element);
    if (key == null && text == null && semantics == null) return null;
    // A control's inner text (a button's `Text`, its `RichText`) repeats
    // the label of the entry above it.
    if (key == null && semantics == null && text == parentLabel) return null;

    final rect = _visibleRect(element, screen);
    if (rect == null) return null;
    return {
      'type': widget.runtimeType.toString(),
      if (key != null) 'key': key,
      if (text != null) 'text': text,
      if (semantics != null) 'semantics': semantics,
      'rect': ElementRect(
        x: rect.left,
        y: rect.top,
        width: rect.width,
        height: rect.height,
      ).toJson(),
      'covered_by': result.coveredBy ?? 'another widget',
    };
  }

  /// [_visibilityOf] for the overlay reads (`/placement`, the covered
  /// list), with one correction: a **pointer-transparent** widget — one
  /// under an ignoring `IgnorePointer`, the way a tour draws its highlight
  /// ring — is judged by paint order, not by hit test. A hit test never
  /// reaches such a widget, so whatever takes the pointer under it (the
  /// tour's scrim) reads as "in front of it"; it is covered only where that
  /// layer is painted after it. The `/screen` dump, the visibility routes
  /// and the tap gate keep the hit-test verdict.
  VisibilityResult _overlayVerdict(
    Element element,
    Size? screen,
    _RouteLayers layers,
    String desc,
  ) {
    final result = _visibilityOf(element, screen, layers, desc);
    if (result.state != PlacementState.covered) return result;
    if (layers.coverOf(element).kind != _RouteCoverKind.none) return result;
    final target = element.renderObject;
    if (target == null || !_ignoresPointers(target)) return result;
    final root = _rootRenderObject(target);
    if (root is! RenderView) return result;
    for (final point in _samplePoints(element, screen: screen)) {
      final top = _frontmost(_hitTest(root, point));
      if (top == null || !_paintedAfter(top, target)) {
        return VisibilityResult(
          exists: true,
          visible: true,
          onScreen: true,
          info: result.info,
        );
      }
    }
    return result;
  }

  /// Whether [ro] sits under an ignoring `IgnorePointer` (box or sliver):
  /// no hit test reaches it.
  bool _ignoresPointers(RenderObject ro) {
    RenderObject? current = ro;
    while (current != null) {
      if (_isIgnoring(current)) return true;
      current = current.parent;
    }
    return false;
  }

  /// Whether [a] is painted after [b] — on top of it where they overlap.
  /// Children are painted in the order a render object visits them (a
  /// `Stack`'s, an `Overlay`'s entries), so the later of the two branches
  /// under their nearest common ancestor is on top. A render object is
  /// painted before its descendants. False when the two share no ancestor.
  bool _paintedAfter(RenderObject a, RenderObject b) {
    final chainB = <RenderObject>[];
    for (RenderObject? x = b; x != null; x = x.parent) {
      chainB.add(x);
    }
    RenderObject? branchA;
    for (RenderObject? x = a; x != null; x = x.parent) {
      final at = chainB.indexWhere((c) => identical(c, x));
      if (at < 0) {
        branchA = x;
        continue;
      }
      // [a] is [b] or above it: painted first. [b] above [a]: [a] is part
      // of what [b] paints.
      if (branchA == null) return false;
      if (at == 0) return true;
      final branchB = chainB[at - 1];
      var seenB = false;
      bool? after;
      x.visitChildren((child) {
        if (identical(child, branchB)) seenB = true;
        if (identical(child, branchA)) after ??= seenB;
      });
      return after ?? false;
    }
    return false;
  }
}
