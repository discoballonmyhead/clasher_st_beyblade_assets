import 'package:equatable/equatable.dart';

/// A bey that comes out of a product's box, put together by the engine: a StockCombos row to be.
class ComboProposal extends Equatable {
  const ComboProposal({
    required this.productId,
    required this.product,
    required this.name,
    required this.raw,
    this.parts = const [],
    this.sure = true,
    this.why = const [],
    this.missing = const [],
  });

  final String productId;
  final String product;
  final String name;

  /// 'DranSword #70', '3-60 #73', 'Flat #81'
  final List<String> parts;

  /// Every part is the one of this very release. Otherwise [why] says what to look at.
  final bool sure;
  final List<String> why;

  /// Parts without a row yet ('blade'): the combo can't be added before they have one.
  final List<String> missing;

  bool get complete => missing.isEmpty;

  /// As the engine sent it, to hand back when it is added.
  final Map<String, dynamic> raw;

  @override
  List<Object?> get props => [productId, product, name, parts, sure, why, missing];
}
