import 'dart:convert';

import 'package:flutter/services.dart';

import '../engine/stadium/stadium.dart';

class StadiumInfo {
  const StadiumInfo({required this.id, required this.name, this.diameterMm = 420, this.concavity = 1});
  final String id;
  final String name;
  final double diameterMm;
  final double concavity;
}

/// Stadiums from `assets/bey_arena/stadiums/<id>/`: platform.svg (required),
/// rail.svg, pockets.svg, xtreme.svg, decorations.svg and stadium.json.
class StadiumRepository {
  StadiumRepository(this._bundle, {required this.ids, this.basePath = 'assets/bey_arena/stadiums'});

  final AssetBundle _bundle;
  final List<String> ids;
  final String basePath;
  final Map<String, Future<StadiumSpec>> _cache = {};
  Future<List<StadiumInfo>>? _list;

  Future<String?> _maybe(String path) async {
    try {
      return await _bundle.loadString(path);
    } catch (_) {
      return null;
    }
  }

  Future<StadiumInfo> _info(String id) async {
    final raw = await _maybe('$basePath/$id/stadium.json');
    var name = id;
    var diameter = 420.0, concavity = 1.0;
    if (raw != null) {
      try {
        final j = jsonDecode(raw) as Map;
        name = '${j['name'] ?? id}';
        diameter = (j['diameterMm'] as num?)?.toDouble() ?? diameter;
        concavity = (j['concavity'] as num?)?.toDouble() ?? concavity;
      } catch (_) {}
    }
    return StadiumInfo(id: id, name: name, diameterMm: diameter, concavity: concavity);
  }

  Future<List<StadiumInfo>> list() => _list ??= Future.wait(ids.map(_info));

  Future<StadiumSpec> load(String id) => _cache[id] ??= () async {
        final info = await _info(id);
        final platform = await _maybe('$basePath/$id/platform.svg');
        if (platform == null) {
          throw StateError('Stadium "$id" has no platform.svg.');
        }
        return StadiumSpec.fromLayers(
          StadiumLayers(
            platform: platform,
            rail: await _maybe('$basePath/$id/rail.svg'),
            pockets: await _maybe('$basePath/$id/pockets.svg'),
            xtreme: await _maybe('$basePath/$id/xtreme.svg'),
            decorations: await _maybe('$basePath/$id/decorations.svg'),
          ),
          id: id,
          name: info.name,
          diameterMm: info.diameterMm,
          concavity: info.concavity,
        );
      }();
}
