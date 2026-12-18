import 'package:flutter/foundation.dart';

import 'element_rect.dart';
import 'visibility_result.dart';

/// Where one widget is and whether a person can see it — one entry of the
/// `/placement` answer (bridge protocol 1.12.0). Unlike a visibility check
/// it also answers for a widget that is laid out on the page but covered —
/// under a tour's scrim, a dialog's barrier, a bottom sheet — so a test can
/// assert on what an overlay highlights.
@immutable
class PlacementResult {
  /// Whether the locator resolved to one widget with a place on screen.
  /// False when nothing matches, the match is not laid out, or several
  /// widgets match ([reason] says which).
  final bool found;

  /// What a person sees of the widget ([PlacementState]).
  final PlacementState state;

  /// The widget's whole layout rect in global logical pixels — not clipped
  /// by the screen or a scroll view. Null when it is not laid out.
  final ElementRect? rect;

  /// The part of [rect] inside the screen and every clipping ancestor. Null
  /// when nothing of it is.
  final ElementRect? visibleRect;

  /// What is in front of the widget when [state] is
  /// [PlacementState.covered] (`ModalBarrier`, `DialogRoute`).
  final String? coveredBy;

  /// Why the widget is not visible, or why none was found.
  final String? reason;

  /// Creates a [PlacementResult].
  const PlacementResult({
    required this.found,
    required this.state,
    this.rect,
    this.visibleRect,
    this.coveredBy,
    this.reason,
  });

  /// No single widget to answer for: [reason] says why.
  const PlacementResult.missing(String this.reason)
      : found = false,
        state = PlacementState.notShown,
        rect = null,
        visibleRect = null,
        coveredBy = null;

  /// Serializes this result to a JSON map.
  Map<String, dynamic> toJson() => {
        'found': found,
        'state': state.wire,
        if (rect != null) 'rect': rect!.toJson(),
        if (visibleRect != null) 'visible_rect': visibleRect!.toJson(),
        if (coveredBy != null) 'covered_by': coveredBy,
        if (reason != null) 'reason': reason,
      };

  @override
  String toString() => 'PlacementResult(found: $found, state: ${state.wire})';
}
