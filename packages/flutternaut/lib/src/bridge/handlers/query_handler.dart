import '../engine/main_thread_runner.dart';
import '../engine/tree_walker.dart';
import '../router.dart';
import '_locator.dart';

/// Handles query endpoints: read, get_text, is_visible, is_enabled,
/// is_selected, placement.
class QueryHandler {
  final TreeWalker _walker;
  final MainThreadRunner _runner;

  QueryHandler({required TreeWalker walker, required MainThreadRunner runner})
      : _walker = walker,
        _runner = runner;

  void register(BridgeRouter router) {
    router.post('/read', _read);
    router.post('/get_text', _getText);
    router.post('/is_visible', _isVisible);
    router.post('/is_enabled', _isEnabled);
    router.post('/is_selected', _isSelected);
    router.post('/placement', _placement);
  }

  Future<Map<String, dynamic>> _read(BridgeRequest req) async {
    return _runner.run<Map<String, dynamic>>(() {
      final info = resolveLocator(req, _walker);
      if (info == null) return {'found': false};
      return {
        'found': true,
        'text': info.text,
        'type': info.type,
        'enabled': info.enabled,
        if (info.key != null) 'key': info.key,
      };
    });
  }

  Future<Map<String, dynamic>> _getText(BridgeRequest req) async {
    return _runner.run<Map<String, dynamic>>(() {
      final info = resolveLocator(req, _walker);
      if (info == null) return {'found': false};
      return {'found': true, 'text': info.text, 'type': info.type};
    });
  }

  /// Whether the widget the locator names is visible to a person
  /// ([TreeWalkerVisibility] — the `/screen` dump's own rule): `visible`,
  /// `exists`, `on_screen`, `obstructed`, and — when it is not visible —
  /// `reason`, why not (`… exists but is off-screen or clipped to under
  /// 1 px`, `… is on a route hidden behind a dialog/sheet/page …`, `no
  /// widget matches …`).
  Future<Map<String, dynamic>> _isVisible(BridgeRequest req) async {
    return _runner.run<Map<String, dynamic>>(() {
      final result = resolveVisibility(req, _walker);
      final reason = result.visible ? null : result.reason;
      return {
        'visible': result.visible,
        'exists': result.exists,
        'on_screen': result.onScreen,
        'obstructed': result.obstructed,
        if (reason != null) 'reason': reason,
      };
    });
  }

  /// The enabled state of the control the locator names (see
  /// [TreeWalkerControls.resolveStateTarget]): `found` with `enabled` and
  /// `control`, or `found: false` with the `reason` there is none to read.
  Future<Map<String, dynamic>> _isEnabled(BridgeRequest req) async {
    req.requireLocator();
    return _runner.run<Map<String, dynamic>>(() {
      return switch (resolveStateLocator(req, _walker)) {
        StateFound(:final enabled, :final description) => {
            'found': true,
            'enabled': enabled,
            'control': description,
          },
        StateMissing(:final reason) => {'found': false, 'reason': reason},
        final StateNotAControl notAControl => {
            'found': false,
            'reason': notAControl.reason,
          },
      };
    });
  }

  /// The selection state of the control the locator names (the control
  /// [TreeWalkerControls.resolveStateTarget] picks, read by
  /// [TreeWalkerSelection.selectionOf]): `found` with `selected` (true /
  /// false) or `mixed: true`, and `control`; `found: false` with the
  /// `reason` — retryable when nothing matches right now, `final` when the
  /// locator names no control or a control that declares no selection.
  Future<Map<String, dynamic>> _isSelected(BridgeRequest req) async {
    req.requireLocator();
    return _runner.run<Map<String, dynamic>>(() {
      return switch (resolveStateLocator(req, _walker)) {
        StateFound(:final control, :final description) => switch (
              _walker.selectionOf(control)) {
            SelectedState(:final value) => {
                'found': true,
                'selected': value,
                'control': description,
              },
            MixedState() => {
                'found': true,
                'mixed': true,
                'control': description,
              },
            NoSelection() => {
                'found': false,
                'final': true,
                'control': description,
                'reason': _walker.notSelectableReason(control),
              },
          },
        StateMissing(:final reason) => {'found': false, 'reason': reason},
        final StateNotAControl notAControl => {
            'found': false,
            'final': true,
            'reason': notAControl.reason,
          },
      };
    });
  }

  /// Where the one or two widgets named by `locators` are, and what a
  /// person sees of each ([TreeWalkerPlacement.placementOf]) — answered in
  /// one frame, so two rects compared with each other were measured
  /// together. Each locator is `{key | text | semantics, match?}`; `nth` is
  /// not taken (a covered widget is in no `nth` list).
  Future<Map<String, dynamic>> _placement(BridgeRequest req) async {
    final locators = _placementLocators(req);
    return _runner.run<Map<String, dynamic>>(() {
      return {
        'placements': [
          for (final locator in locators)
            _walker
                .placementOf(
                  key: locator.key,
                  text: locator.text,
                  semantics: locator.semantics,
                  match: locator.match,
                )
                .toJson(),
        ],
      };
    });
  }

  /// The `locators` of a `/placement` request, validated: a list of one or
  /// two objects, each with a `key`, `text` or `semantics` string and an
  /// optional `match`. Anything else is a 400.
  static List<_PlacementLocator> _placementLocators(BridgeRequest req) {
    final raw = req.body['locators'];
    if (raw is! List || raw.isEmpty || raw.length > 2) {
      throw ArgumentError('"locators" must be a list of one or two locators');
    }
    return [for (final entry in raw) _placementLocator(entry)];
  }

  static _PlacementLocator _placementLocator(Object? entry) {
    if (entry is! Map<String, dynamic>) {
      throw ArgumentError('each locator must be an object with a "key", '
          '"text" or "semantics" field');
    }
    if (entry.containsKey('nth')) {
      throw ArgumentError('/placement takes no "nth": a covered widget is in '
          'no nth list — give the widget a key');
    }
    String? field(String name) {
      if (!entry.containsKey(name)) return null;
      final value = entry[name];
      if (value is String && value.isNotEmpty) return value;
      throw ArgumentError('a locator\'s "$name" must be a non-empty string, '
          'got ${value is String ? '""' : value}');
    }

    final key = field('key');
    final text = field('text');
    final semantics = field('semantics');
    if (key == null && text == null && semantics == null) {
      throw ArgumentError('each locator needs a "key", "text" or "semantics" '
          'field');
    }
    return (
      key: key,
      text: key == null ? text : null,
      semantics: key == null && text == null ? semantics : null,
      match: textMatchOfValue(entry['match']),
    );
  }
}

/// One locator of a `/placement` request.
typedef _PlacementLocator = ({
  String? key,
  String? text,
  String? semantics,
  TextMatch match,
});
