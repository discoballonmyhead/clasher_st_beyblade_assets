import '../../../../core/error/failure.dart';
import '../entities/combo_proposal.dart';
import '../entities/fill_proposal.dart';
import '../entities/open_point.dart';
import '../repositories/missing_data_repository.dart';

class GetFillProposals {
  const GetFillProposals(this._repo);
  final MissingDataRepository _repo;
  Future<Result<List<FillProposal>>> call(String sheet, {bool arena = false}) => _repo.proposals(sheet, arena: arena);
}

class GetPointFixes {
  const GetPointFixes(this._repo);
  final MissingDataRepository _repo;
  Future<Result<List<FillProposal>>> call(String sheet, String code) => _repo.pointFixes(sheet, code);
}

/// Launchers, grips and stadiums from Accessories to their own tabs.
class MoveGear {
  const MoveGear(this._repo);
  final MissingDataRepository _repo;
  Future<Result<GearMove>> call() => _repo.moveGear();
}

/// Stock combos put together from the releases the parts name.
class GetComboProposals {
  const GetComboProposals(this._repo);
  final MissingDataRepository _repo;
  Future<Result<List<ComboProposal>>> call() => _repo.comboProposals();
}

class AddCombos {
  const AddCombos(this._repo);
  final MissingDataRepository _repo;
  Future<Result<int>> call(List<ComboProposal> items, {bool contents = true}) =>
      _repo.addCombos(items, contents: contents);
}

class ApplyFillProposals {
  const ApplyFillProposals(this._repo);
  final MissingDataRepository _repo;
  Future<Result<int>> call(String sheet, List<FillProposal> items) => _repo.applyProposals(sheet, items);
}

class FillFromWiki {
  const FillFromWiki(this._repo);
  final MissingDataRepository _repo;
  Future<Result<int>> call(String sheet, List<String> ids) => _repo.fillFromWiki(sheet, ids);
  Future<Result<void>> stop() => _repo.stopWiki();
  Stream<String> get log => _repo.logLines;
}
