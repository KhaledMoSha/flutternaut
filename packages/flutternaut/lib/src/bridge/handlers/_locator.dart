import '../engine/tree_walker.dart';
import '../models/element_info.dart';
import '../models/visibility_result.dart';
import '../router.dart';

/// The [TextMatch] a request's `match` field asks for: absent (or JSON
/// `null`) is [TextMatch.exact]; `"exact"`, `"contains"` and
/// `"starts_with"` name the three modes.
///
/// Any other value — a typo, a mode this bridge does not know, a non-string
/// — throws an [ArgumentError] (HTTP 400). Treating it as exact would
/// quietly run a different comparison than the one the test asked for: a
/// test written for a newer bridge would pass or fail for the wrong reason.
TextMatch textMatchOf(BridgeRequest req) =>
    textMatchOfValue(req.body['match']);

/// [textMatchOf] for a `match` value read from anywhere in a body (a
/// locator nested in a list).
TextMatch textMatchOfValue(Object? raw) {
  return switch (raw) {
    null => TextMatch.exact,
    'exact' => TextMatch.exact,
    'contains' => TextMatch.contains,
    'starts_with' => TextMatch.startsWith,
    _ => throw ArgumentError(
        'match must be "exact", "contains" or "starts_with", got "$raw"',
      ),
  };
}

/// Resolves an element by the `key`, `text` or `semantics` locator field on
/// [req]. `text` honours `match` (see [textMatchOf]); an unknown `match` is
/// rejected whichever locator is present. A `text` that names a field (its
/// label, hint or placeholder) resolves to the field, so `/get_text`,
/// `/read` and `/wait_for_text` answer with the field's value
/// ([TreeWalkerFieldName.findReadableByTextMatch]); a field is never found
/// by its value. Returns null if no locator is present or nothing matches.
ElementInfo? resolveLocator(BridgeRequest req, TreeWalker walker) {
  final match = textMatchOf(req);
  final key = req.string('key');
  if (key != null) return walker.findByKey(key);
  final text = req.string('text');
  if (text != null) return walker.findReadableByTextMatch(text, match);
  final semantics = req.string('semantics');
  if (semantics != null) return walker.findBySemantics(semantics);
  return null;
}

/// Checks visibility for the `key`, `text` or `semantics` locator on [req].
/// `text` honours `match` (see [textMatchOf]); `nth` (when present) requires
/// the nth distinct visible match — the index a catalog ref carries. Returns
/// a not-found result when no locator field is present.
VisibilityResult resolveVisibility(BridgeRequest req, TreeWalker walker) {
  final match = textMatchOf(req);
  final nth = req.body.containsKey('nth') ? req.integer('nth') : null;
  final key = req.string('key');
  if (key != null) return walker.checkVisibleByKey(key, nth: nth);
  final text = req.string('text');
  if (text != null) return walker.checkTextMatchVisible(text, match, nth: nth);
  final semantics = req.string('semantics');
  if (semantics != null) {
    return walker.checkVisibleBySemantics(semantics, nth: nth);
  }
  return const VisibilityResult(
    exists: false,
    visible: false,
    reason: 'no "key", "text" or "semantics" locator given',
  );
}

/// The control a state route (`/assert_enabled`, `/assert_disabled`,
/// `/is_enabled`) checks for the locator on [req] — see
/// [TreeWalkerControls.resolveStateTarget]. `match` and `nth` are honoured.
StateTarget resolveStateLocator(BridgeRequest req, TreeWalker walker) {
  return walker.resolveStateTarget(
    key: req.string('key'),
    text: req.string('text'),
    semantics: req.string('semantics'),
    match: textMatchOf(req),
    nth: req.body.containsKey('nth') ? req.integer('nth') : null,
  );
}
