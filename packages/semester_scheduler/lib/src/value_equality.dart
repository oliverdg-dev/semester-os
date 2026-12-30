/// Structural equality for the engine's immutable data types.
///
/// Inputs and outputs are compared by value so determinism tests can assert
/// that two runs produce equal results (SCHEDULING_ALGORITHM §1).
mixin ValueEquality {
  /// The fields that define equality, in a stable order.
  List<Object?> get props;

  @override
  bool operator ==(Object other) =>
      other.runtimeType == runtimeType &&
      other is ValueEquality &&
      _deepEquals(props, other.props);

  @override
  int get hashCode => _deepHash(props);

  /// Debug aid only; the engine never produces user-facing text.
  @override
  String toString() => '$runtimeType(${props.join(', ')})';
}

bool _deepEquals(Object? a, Object? b) {
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_deepEquals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

int _deepHash(Object? value) =>
    value is List ? Object.hashAll(value.map(_deepHash)) : value.hashCode;
