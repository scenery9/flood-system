import '../errors.dart';

abstract class Table<T> {
  Future<List<T>> all();
  Future<T?> byId(String id);
  Future<void> put(String id, T value);
  Future<void> remove(String id);
}

class MemoryTable<T> implements Table<T> {
  final Map<String, T> _rows = {};

  /// Simulates unreachable storage in tests
  bool fail = false;
  void _check() {
    if (fail) throw StateError('storage unavailable');
  }

  @override
  Future<List<T>> all() async {
    _check();
    return _rows.values.toList();
  }

  @override
  Future<T?> byId(String id) async {
    _check();
    return _rows[id];
  }

  @override
  Future<void> put(String id, T value) async {
    _check();
    _rows[id] = value;
  }

  @override
  Future<void> remove(String id) async {
    _check();
    _rows.remove(id);
  }
}

/// Tries a "+n" change once more when another staff member saved first
Future<T> retryOnConflict<T>(Future<T> Function() change) async {
  try {
    return await change();
  } on ConflictException {
    return change();
  }
}

typedef IdGenerator = String Function();

IdGenerator sequentialIds([String prefix = 'id']) {
  var n = 0;
  return () => '$prefix-${++n}';
}
