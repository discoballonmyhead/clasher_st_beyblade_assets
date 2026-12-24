import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/services/data_change_notifier.dart';
import '../../../domain/entities/field_info.dart';
import '../../../domain/usecases/sheet_usecases.dart';

class FieldCatalogState extends Equatable {
  const FieldCatalogState({this.sheets = const {}, this.arena = const ArenaInfo()});

  /// Tab -> column -> how it is edited.
  final Map<String, Map<String, FieldInfo>> sheets;
  final ArenaInfo arena;

  Map<String, FieldInfo> of(String? sheet) => sheets[sheet] ?? const {};

  @override
  List<Object?> get props => [sheets, arena];
}

/// How the columns of each tab are edited, read once per tab. An engine that doesn't know (older tools folder)
/// leaves it empty: every column is then a plain text field.
class FieldCatalogCubit extends Cubit<FieldCatalogState> {
  FieldCatalogCubit({
    required GetFieldInfo fieldInfo,
    required GetArenaInfo arenaInfo,
    required DataChangeNotifier changes,
  }) : _fieldInfo = fieldInfo,
       _arenaInfo = arenaInfo,
       super(const FieldCatalogState()) {
    _sub = changes.stream.listen((c) {
      if (c == DataChange.workbookOpened) {
        _asked.clear();
        emit(FieldCatalogState(arena: state.arena));
      } else if (c == DataChange.structureChanged || c == DataChange.undone) {
        final again = _asked.toList();
        _asked.clear();
        again.forEach(need);
      }
    });
  }

  final GetFieldInfo _fieldInfo;
  final GetArenaInfo _arenaInfo;
  late final StreamSubscription<DataChange> _sub;
  final _asked = <String>{};

  Future<void> need(String sheet) async {
    if (!_asked.add(sheet)) return;
    final info = (await _fieldInfo(sheet)).valueOrNull ?? const {};
    if (isClosed || !_asked.contains(sheet)) return;
    emit(FieldCatalogState(sheets: {...state.sheets, sheet: info}, arena: state.arena));
    if (info.values.any((f) => f.kind == FieldKind.abilities) && state.arena.abilities.isEmpty) await _loadArena();
  }

  Future<void> _loadArena() async {
    final a = (await _arenaInfo()).valueOrNull;
    if (a != null && !isClosed) emit(FieldCatalogState(sheets: state.sheets, arena: a));
  }

  @override
  Future<void> close() async {
    await _sub.cancel();
    return super.close();
  }
}
