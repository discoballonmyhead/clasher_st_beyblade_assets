import 'package:equatable/equatable.dart';

import '../../../domain/entities/combo_proposal.dart';

/// Which proposals are listed.
enum ComboFilter {
  all('All'),
  sure('Certain'),
  check('To check'),
  incomplete('Part missing');

  const ComboFilter(this.label);
  final String label;

  bool suits(ComboProposal p) => switch (this) {
    all => true,
    sure => p.sure,
    check => p.complete && !p.sure,
    incomplete => !p.complete,
  };
}

class CombosState extends Equatable {
  const CombosState({
    this.items = const [],
    this.selected = const {},
    this.filter = ComboFilter.all,
    this.query = '',
    this.contents = true,
    this.loading = false,
    this.adding = false,
    this.error,
  });

  final List<ComboProposal> items;

  /// Indexes into [items] that will be added, shown or not.
  final Set<int> selected;
  final ComboFilter filter;
  final String query;

  /// Also list the parts in the products' boxes (ProductContents).
  final bool contents;
  final bool loading;
  final bool adding;
  final String? error;

  int count(ComboFilter f) => items.where(f.suits).length;

  List<int> get visible {
    final words = query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    return [
      for (var i = 0; i < items.length; i++)
        if (filter.suits(items[i]) && _has(items[i], words)) i,
    ];
  }

  static bool _has(ComboProposal p, List<String> words) {
    if (words.isEmpty) return true;
    final text = '${p.productId} ${p.product} ${p.name} ${p.parts.join(' ')}'.toLowerCase();
    return words.every(text.contains);
  }

  CombosState copyWith({
    Set<int>? selected,
    ComboFilter? filter,
    String? query,
    bool? contents,
    bool? adding,
    String? error,
  }) => CombosState(
    items: items,
    selected: selected ?? this.selected,
    filter: filter ?? this.filter,
    query: query ?? this.query,
    contents: contents ?? this.contents,
    adding: adding ?? this.adding,
    error: error,
  );

  @override
  List<Object?> get props => [items, selected, filter, query, contents, loading, adding, error];
}
