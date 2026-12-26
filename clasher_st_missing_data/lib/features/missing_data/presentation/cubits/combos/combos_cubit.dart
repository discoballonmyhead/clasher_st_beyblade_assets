import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/services/data_change_notifier.dart';
import '../../../domain/usecases/fill_usecases.dart';
import 'combos_state.dart';

/// The stock combos the engine can put together. The certain ones start ticked; the user looks at the others.
class CombosCubit extends Cubit<CombosState> {
  CombosCubit({
    required GetComboProposals proposals,
    required AddCombos add,
    required DataChangeNotifier changes,
  }) : _proposals = proposals,
       _add = add,
       _changes = changes,
       super(const CombosState(loading: true));

  final GetComboProposals _proposals;
  final AddCombos _add;
  final DataChangeNotifier _changes;

  Future<void> load() async {
    final res = await _proposals();
    if (isClosed) return;
    emit(
      res.fold(
        (f) => CombosState(error: f.message),
        (list) => CombosState(
          items: list,
          selected: {
            for (var i = 0; i < list.length; i++)
              if (list[i].sure) i,
          },
        ),
      ),
    );
  }

  void show(ComboFilter filter) => emit(state.copyWith(filter: filter));

  void search(String query) => emit(state.copyWith(query: query));

  void fillContents(bool on) => emit(state.copyWith(contents: on));

  void toggle(int i) {
    if (!state.items[i].complete) return;
    emit(state.copyWith(selected: state.selected.contains(i) ? ({...state.selected}..remove(i)) : {...state.selected, i}));
  }

  /// Ticks or unticks what is listed now; the rest stays as it is.
  void tickShown(bool on) {
    final shown = state.visible.where((i) => state.items[i].complete).toSet();
    emit(state.copyWith(selected: on ? state.selected.union(shown) : state.selected.difference(shown)));
  }

  /// -> rows added, or null when that failed ([CombosState.error]).
  Future<int?> add() async {
    final order = state.selected.toList()..sort();
    if (order.isEmpty || state.adding) return null;
    emit(state.copyWith(adding: true));
    final res = await _add([for (final i in order) state.items[i]], contents: state.contents);
    if (res.valueOrNull != null) _changes.notify(DataChange.structureChanged);
    if (!isClosed) emit(state.copyWith(adding: false, error: res.fold((f) => f.message, (_) => null)));
    return res.valueOrNull;
  }
}
