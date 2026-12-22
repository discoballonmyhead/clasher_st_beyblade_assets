import 'dart:convert';

import 'package:clasher_st/features/bey_testing/domain/entities/test_entities.dart';
import 'package:hive_ce_flutter/hive_ce_flutter.dart';

/// One Hive box of JSON strings, keyed by test id. Plain strings need no
/// type adapters. The box opens on first use (Hive itself is initialised
/// at app start, as for the other boxes).
class BeyTestsLocalDataSource {
  static const boxName = 'bey_tests';

  Box<String>? _box;

  Future<Box<String>> _open() async {
    final open = _box;
    if (open != null && open.isOpen) return open;
    final box = Hive.isBoxOpen(boxName)
        ? Hive.box<String>(boxName)
        : await Hive.openBox<String>(boxName);
    _box = box;
    return box;
  }

  Future<List<TestSession>> getAll() async {
    final box = await _open();
    final out = <TestSession>[];
    for (final raw in box.values) {
      try {
        out.add(TestSession.fromJson(
            Map<String, dynamic>.from(jsonDecode(raw) as Map)));
      } catch (_) {
        // A corrupt entry is skipped rather than breaking the whole list.
      }
    }
    out.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return out;
  }

  Future<TestSession?> get(String id) async {
    final raw = (await _open()).get(id);
    if (raw == null) return null;
    try {
      return TestSession.fromJson(
          Map<String, dynamic>.from(jsonDecode(raw) as Map));
    } catch (_) {
      return null;
    }
  }

  Future<void> put(TestSession s) async =>
      (await _open()).put(s.id, jsonEncode(s.toJson()));

  Future<void> delete(String id) async => (await _open()).delete(id);
}
