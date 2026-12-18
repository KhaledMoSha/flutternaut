import 'package:flutter/foundation.dart';

import 'element_info.dart';

/// What a person sees of a widget that exists — the structured form of a
/// visibility verdict, set by the one visibility rule
/// (`TreeWalkerVisibility._visibilityOf`) and never read back out of a
/// reason string. The `state` of a `/placement` answer.
enum PlacementState {
  /// Visible: on screen and not covered at every point.
  visible('visible'),

  /// Laid out on screen, but another layer is in front of all of it: a
  /// scrim, a barrier or an overlay entry painted over it, or it is on a
  /// page under a dialog, sheet, menu or other non-opaque route.
  covered('covered'),

  /// On a page under an opaque page pushed over it — not under an overlay:
  /// nothing of it shows.
  hiddenPage('hidden_page'),

  /// Laid out, but outside the screen or clipped away by the view it
  /// scrolls in.
  offScreen('off_screen'),

  /// Not shown at all: not laid out, offstage (an inactive tab), faded out,
  /// or on a route that is closing.
  notShown('not_shown');

  const PlacementState(this.wire);

  /// The value on the wire.
  final String wire;
}

/// Result of a visibility check on a widget.
@immutable
class VisibilityResult {
  /// Whether the widget exists in the widget tree.
  final bool exists;

  /// Whether the widget is visible to the user — occlusion-aware:
  /// `onScreen && !obstructed`. An element hidden under a nav bar / app
  /// bar / overlay is **not** visible.
  final bool visible;

  /// Whether the widget's rect intersects the screen viewport, ignoring
  /// occlusion. (`visible` is the occlusion-aware refinement of this.)
  final bool onScreen;

  /// Whether the widget is on screen but covered by a foreign widget
  /// painted on top of its center.
  final bool obstructed;

  /// Full element info if the widget was found.
  final ElementInfo? info;

  /// Why the widget is not visible (`"… is at opacity 0.00"`, `"… is
  /// behind a modal route"`, …). Null when [visible], or when nothing
  /// matched (see [exists]).
  final String? reason;

  /// What a person sees of the widget, as a value ([PlacementState]).
  /// Defaults to [PlacementState.visible] when [visible], else
  /// [PlacementState.notShown].
  final PlacementState state;

  /// What is in front of the widget when [state] is
  /// [PlacementState.covered]; null otherwise.
  final String? coveredBy;

  /// Creates a [VisibilityResult].
  const VisibilityResult({
    required this.exists,
    required this.visible,
    this.onScreen = false,
    this.obstructed = false,
    this.info,
    this.reason,
    PlacementState? state,
    this.coveredBy,
  }) : state = state ??
            (visible ? PlacementState.visible : PlacementState.notShown);

  /// Serializes this result to a JSON map.
  Map<String, dynamic> toJson() {
    return {
      'exists': exists,
      'visible': visible,
      'on_screen': onScreen,
      'obstructed': obstructed,
      if (info?.rect != null) 'rect': info!.rect!.toJson(),
      if (info?.text != null) 'text': info!.text,
      if (info?.type != null && info!.type.isNotEmpty) 'type': info!.type,
      if (reason != null) 'reason': reason,
    };
  }

  @override
  String toString() => 'VisibilityResult(exists: $exists, visible: $visible, '
      'onScreen: $onScreen, obstructed: $obstructed)';
}
