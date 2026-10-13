/// In-memory undo for one soft delete (ARCHITECTURE §8). Pure Dart.
///
/// A token is held by the screen that showed the "Deleted. Undo" snackbar. It
/// is never stored: closing the app, navigating away or deleting something
/// else makes it unusable, and tombstones simply stay in the database.
final class UndoToken {
  UndoToken(this.description, Future<void> Function() restore)
    : _restore = restore;

  /// What was deleted, for the snackbar ("Task deleted").
  final String description;

  final Future<void> Function() _restore;
  final List<void Function()> _expiryListeners = [];
  _UndoState _state = _UndoState.pending;

  /// True until the token is used, expires or is discarded.
  bool get isActive => _state == _UndoState.pending;

  /// Restores the deleted rows. Returns true when the restore ran, and false
  /// when the token was already used, is running, or has expired (nothing is
  /// changed then). A restore that throws leaves the token usable so the user
  /// can try again.
  Future<bool> undo() async {
    if (_state != _UndoState.pending) return false;
    _state = _UndoState.running;
    try {
      await _restore();
    } on Object {
      _state = _UndoState.pending;
      rethrow;
    }
    _state = _UndoState.used;
    return true;
  }

  /// Makes the token unusable (navigation, the snackbar closing, a newer
  /// delete). Does nothing once the token is used or already expired.
  void expire() {
    if (_state != _UndoState.pending) return;
    _state = _UndoState.expired;
    for (final listener in List.of(_expiryListeners)) {
      listener();
    }
    _expiryListeners.clear();
  }

  /// Calls [listener] when this token expires unused (so a snackbar can close
  /// with it).
  void onExpire(void Function() listener) {
    if (_state == _UndoState.expired) {
      listener();
    } else if (_state == _UndoState.pending) {
      _expiryListeners.add(listener);
    }
  }
}

enum _UndoState { pending, running, used, expired }

/// Holds the one token that can still be undone. Registering a new token
/// expires the previous one, and [expireAll] is called on navigation, so an
/// Undo is only possible right after the delete, on the same screen.
final class UndoRegistry {
  UndoToken? _current;

  UndoToken? get current => _current;

  void register(UndoToken token) {
    _current?.expire();
    _current = token;
  }

  void expireAll() {
    _current?.expire();
    _current = null;
  }
}
