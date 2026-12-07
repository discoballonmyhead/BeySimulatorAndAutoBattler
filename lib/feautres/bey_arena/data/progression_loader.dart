import 'package:flutter/services.dart';

import '../progression/progression_config.dart';
import '../progression/skill_tree.dart';

/// Loads progression.json and skill_trees.json once. Missing or broken
/// files fall back to the built-in defaults.
class ProgressionLoader {
  ProgressionLoader(
    this._bundle, {
    this.configPath = 'assets/bey_arena/config/progression.json',
    this.treesPath = 'assets/bey_arena/config/skill_trees.json',
  });

  final AssetBundle _bundle;
  final String configPath;
  final String treesPath;
  Future<(ProgressionConfig, SkillTreeCatalog)>? _future;

  Future<(ProgressionConfig, SkillTreeCatalog)> load() => _future ??= () async {
        ProgressionConfig config;
        SkillTreeCatalog trees;
        try {
          config = ProgressionConfig.fromJsonString(await _bundle.loadString(configPath));
        } catch (_) {
          config = ProgressionConfig();
        }
        try {
          trees = SkillTreeCatalog.fromJsonString(await _bundle.loadString(treesPath));
        } catch (_) {
          trees = SkillTreeCatalog.empty;
        }
        return (config, trees);
      }();
}
