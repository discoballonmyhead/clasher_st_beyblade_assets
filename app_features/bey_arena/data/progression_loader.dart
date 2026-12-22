import 'package:flutter/services.dart';

import '../progression/progression_config.dart';
import '../progression/skill_tree.dart';
import '../progression/stage_catalog.dart';

/// Loads progression.json, skill_trees.json and stages.json once. Missing
/// or broken files fall back to the built-in defaults (no stages).
class ProgressionLoader {
  ProgressionLoader(
    this._bundle, {
    this.configPath = 'assets/bey_arena/config/progression.json',
    this.treesPath = 'assets/bey_arena/config/skill_trees.json',
    this.stagesPath = 'assets/bey_arena/config/stages.json',
  });

  final AssetBundle _bundle;
  final String configPath;
  final String treesPath;
  final String stagesPath;
  Future<(ProgressionConfig, SkillTreeCatalog)>? _future;
  Future<StageCatalog>? _stages;

  Future<StageCatalog> loadStages() => _stages ??= () async {
        try {
          return StageCatalog.fromJsonString(
              await _bundle.loadString(stagesPath));
        } catch (_) {
          return StageCatalog.empty;
        }
      }();

  Future<(ProgressionConfig, SkillTreeCatalog)> load() => _future ??= () async {
        ProgressionConfig config;
        SkillTreeCatalog trees;
        try {
          config = ProgressionConfig.fromJsonString(
              await _bundle.loadString(configPath));
        } catch (_) {
          config = ProgressionConfig();
        }
        try {
          trees = SkillTreeCatalog.fromJsonString(
              await _bundle.loadString(treesPath));
        } catch (_) {
          trees = SkillTreeCatalog.empty;
        }
        return (config, trees);
      }();
}
