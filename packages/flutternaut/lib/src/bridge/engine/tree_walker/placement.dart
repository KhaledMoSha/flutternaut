part of '../tree_walker.dart';

/// Where a widget is, and what a person sees of it — the `/placement` route
/// (bridge protocol 1.12.0), for checks on what an overlay covers.
extension TreeWalkerPlacement on TreeWalker {
  /// The placement of the one widget a `key`, `text` (compared in [match]
  /// mode) or `semantics` locator names.
  ///
  /// Judged by the one visibility rule ([_visibilityOf], with the
  /// paint-order correction of [_overlayVerdict] for a pointer-transparent
  /// widget), which also says why a widget is not visible
  /// ([PlacementState]). Unlike every other
  /// route this one answers for a widget that is **covered** — laid out on
  /// screen under a scrim, a barrier or a dialog's page — because that is
  /// what a tour, a coach mark or a sheet has to be checked against.
  ///
  /// Which match answers:
  ///  * the visible matches come first — the list every `nth` indexes
  ///    ([visibleMatches]): exactly one answers, several are ambiguous;
  ///  * with none visible, the covered matches: exactly one answers,
  ///    several are ambiguous (a covered widget is in no `nth` list, so the
  ///    route takes no `nth` — give the widget a key);
  ///  * with neither, the first match in reading order answers with why it
  ///    is not shown.
  /// Nothing matching, nothing laid out and an ambiguous locator are
  /// `found: false` with the reason; a caller may ask again.
  PlacementResult placementOf({
    String? key,
    String? text,
    String? semantics,
    TextMatch match = TextMatch.exact,
  }) {
    final String desc;
    final List<Element> matches;
    if (key != null) {
      desc = 'key "$key"';
      matches = findAllElementsByKey(key);
    } else if (text != null) {
      desc = match.describe(text);
      matches = fieldAwareMatches(findAllElementsByTextMatch(text, match));
    } else if (semantics != null) {
      desc = 'semantics "$semantics"';
      matches = findAllElementsBySemantics(semantics);
    } else {
      throw ArgumentError('a "key", "text" or "semantics" locator is required');
    }
    if (matches.isEmpty) {
      return PlacementResult.missing('no widget matches $desc');
    }
    final screen = _screenSize;
    final layers = _routeLayers();
    final ordered = inReadingOrder(matches);
    if (ordered.isEmpty) {
      // Nothing with a place on screen: say why (a page under an opaque
      // page is not laid out), with no rect to give.
      final first = _visibilityOf(matches.first, screen, layers, desc);
      return PlacementResult(
        found: false,
        state: first.state,
        reason: first.reason,
      );
    }

    final visible = <(Element, VisibilityResult)>[];
    final covered = <(Element, VisibilityResult)>[];
    (Element, VisibilityResult)? other;
    for (final element in ordered) {
      final result = _overlayVerdict(element, screen, layers, desc);
      final bucket = switch (result.state) {
        PlacementState.visible => visible,
        PlacementState.covered => covered,
        _ => null,
      };
      if (bucket == null) {
        other ??= (element, result);
      } else if (!bucket.any((b) => _sameStackedControl(b.$1, element))) {
        bucket.add((element, result));
      }
    }

    if (visible.length > 1) {
      return PlacementResult.missing(
        '${visible.length} visible widgets '
        'match $desc; give the one you mean a key',
      );
    }
    if (visible.isEmpty && covered.length > 1) {
      return PlacementResult.missing(
        '${covered.length} covered widgets '
        'match $desc; give the one you mean a key',
      );
    }
    final (element, result) = visible.isNotEmpty
        ? visible.single
        : (covered.isNotEmpty ? covered.single : other!);
    return _placed(element, result, screen);
  }

  /// [result] for [element] as a placement: its whole layout rect and the
  /// part of it that is inside the screen and its clipping ancestors.
  PlacementResult _placed(
    Element element,
    VisibilityResult result,
    Size? screen,
  ) {
    final rect = _rectOf(element);
    if (rect == null) {
      return PlacementResult.missing(
        result.reason ?? 'the widget is not laid out',
      );
    }
    final shown = _visibleRect(element, screen);
    return PlacementResult(
      found: true,
      state: result.state,
      rect: rect,
      visibleRect: shown == null || shown.isEmpty
          ? null
          : ElementRect(
              x: shown.left,
              y: shown.top,
              width: shown.width,
              height: shown.height,
            ),
      coveredBy: result.coveredBy,
      reason: result.visible ? null : result.reason,
    );
  }
}
