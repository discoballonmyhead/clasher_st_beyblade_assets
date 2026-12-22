import 'package:hive_ce/hive.dart';

import 'local_arena_store.dart';

/// [ArenaKeyValue] on a Hive box of strings. Call `Hive.initFlutter()` (or
/// `Hive.init(path)`) before first use, as the app does for its other boxes.
class HiveArenaKeyValue implements ArenaKeyValue {
  HiveArenaKeyValue({this.boxName = 'bey_arena'});

  final String boxName;
  Future<Box<String>>? _box;

  Future<Box<String>> get _open => _box ??= Hive.openBox<String>(boxName);

  @override
  Future<String?> read(String key) async => (await _open).get(key);

  @override
  Future<void> write(String key, String value) async => (await _open).put(key, value);

  @override
  Future<void> remove(String key) async => (await _open).delete(key);
}
