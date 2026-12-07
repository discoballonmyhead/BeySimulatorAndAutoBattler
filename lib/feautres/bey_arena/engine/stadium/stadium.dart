import 'dart:math' as math;

import '../core/geometry.dart';
import '../core/vec2.dart';
import 'svg_geometry.dart';

enum PocketKind { over, xtreme }

class Pocket {
  const Pocket(this.shape, this.kind);
  final Polygon shape;
  final PocketKind kind;
}

/// The raw layer SVGs, all drawn in the same viewBox.
class StadiumLayers {
  const StadiumLayers({
    required this.platform,
    this.rail,
    this.pockets,
    this.xtreme,
    this.decorations,
  });

  final String platform;
  final String? rail;
  final String? pockets;
  final String? xtreme;
  final String? decorations;
}

/// A stadium in millimetres, centred on the platform (0, 0 is the middle;
/// y grows downwards like the SVG).
class StadiumSpec {
  StadiumSpec._({
    required this.id,
    required this.name,
    required this.layers,
    required this.platform,
    required this.rails,
    required this.pockets,
    required this.xtremeZones,
    required this.decorations,
    required this.walls,
    required this.radiusMm,
    required this.diameterMm,
    required this.concavity,
    required this.svgViewBox,
    required this.svgCenter,
    required this.mmPerUnit,
    required this.spawns,
  });

  final String id;
  final String name;
  final StadiumLayers layers;
  final Polygon platform;
  final List<Polygon> rails;
  final List<Pocket> pockets;
  final List<Polygon> xtremeZones;
  final List<Polygon> decorations;

  /// Platform outline minus the pocket gaps: where beys bounce.
  final List<Segment> walls;

  /// Farthest outline point from the centre.
  final double radiusMm;
  final double diameterMm;

  /// Bowl depth factor (1 = standard).
  final double concavity;

  /// For renderers drawing the original SVGs: svg = center + mm / mmPerUnit.
  final Rect2 svgViewBox;
  final Vec2 svgCenter;
  final double mmPerUnit;

  final List<Vec2> spawns;

  Vec2 toSvg(Vec2 mm) => svgCenter + mm / mmPerUnit;
  Vec2 fromSvg(Vec2 svg) => (svg - svgCenter) * mmPerUnit;

  /// Builds a stadium from its layer SVGs. The platform's longer side is
  /// scaled to [diameterMm].
  factory StadiumSpec.fromLayers(
    StadiumLayers layers, {
    String id = 'stadium',
    String name = 'Stadium',
    double diameterMm = 420,
    double concavity = 1,
    double wallStepMm = 8,
    List<Vec2>? spawnsMm,
  }) {
    final plat = SvgGeometry.parse(layers.platform);
    if (plat.polygons.isEmpty) {
      throw const FormatException('platform.svg has no shape.');
    }
    final platformSvg = plat.polygons.reduce((a, b) => a.area >= b.area ? a : b);
    final b = platformSvg.bounds;
    final mmPerUnit = diameterMm / math.max(b.width, b.height);
    final center = b.center;
    Vec2 toMm(Vec2 v) => (v - center) * mmPerUnit;
    List<Polygon> layer(String? svg) => svg == null
        ? const []
        : SvgGeometry.parse(svg).polygons.map((p) => p.map(toMm)).toList();

    final platform = platformSvg.map(toMm);
    final pockets = [
      for (final p in layer(layers.pockets))
        Pocket(p, (p.hasTag('xtreme') || p.hasTag('extreme')) ? PocketKind.xtreme : PocketKind.over),
    ];

    final walls = <Segment>[];
    for (final e in platform.edges) {
      final n = math.max(1, (e.length / wallStepMm).ceil());
      for (var k = 0; k < n; k++) {
        final a = e.a + (e.b - e.a) * (k / n);
        final c = e.a + (e.b - e.a) * ((k + 1) / n);
        final mid = (a + c) * 0.5;
        if (pockets.any((p) => p.shape.contains(mid))) continue;
        walls.add(Segment(a, c));
      }
    }
    final radius = platform.points.map((p) => p.length).reduce(math.max);

    return StadiumSpec._(
      id: id,
      name: name,
      layers: layers,
      platform: platform,
      rails: layer(layers.rail),
      pockets: pockets,
      xtremeZones: layer(layers.xtreme),
      decorations: layer(layers.decorations),
      walls: walls,
      radiusMm: radius,
      diameterMm: diameterMm,
      concavity: concavity,
      svgViewBox: plat.viewBox,
      svgCenter: center,
      mmPerUnit: mmPerUnit,
      spawns: spawnsMm ??
          [
            Vec2(-radius * 0.45, 0),
            Vec2(radius * 0.45, 0),
            Vec2(0, -radius * 0.45),
            Vec2(0, radius * 0.45),
          ],
    );
  }

  /// Bowl height (0 in the middle, [concavity] at the rim).
  double heightAt(Vec2 p) {
    final r = (p.length / radiusMm).clamp(0.0, 1.2);
    return concavity * r * r;
  }

  /// Slope acceleration toward the middle, for a pull of [pull] at the rim.
  Vec2 slopeAccel(Vec2 p, double pull) {
    final r = p.length / radiusMm;
    if (r < 1e-6) return Vec2.zero;
    return p.normalized * (-pull * concavity * math.min(r, 1.2));
  }

  bool onPlatform(Vec2 p) => platform.contains(p);

  Pocket? pocketAt(Vec2 p) {
    for (final k in pockets) {
      if (k.shape.contains(p)) return k;
    }
    return null;
  }

  bool inXtreme(Vec2 p, {double margin = 0}) {
    for (final z in xtremeZones) {
      if (z.contains(p)) return true;
      if (margin > 0 && z.distanceToOutline(p) <= margin) return true;
    }
    return false;
  }

  /// Nearest point of the Xtreme zones (for the X-Dash), or null.
  Vec2? nearestXtreme(Vec2 p) {
    Vec2? best;
    var bestD = double.infinity;
    for (final z in xtremeZones) {
      final c = z.centroid;
      final d = (c - p).length2;
      if (d < bestD) {
        bestD = d;
        best = c;
      }
    }
    return best;
  }

  /// Direction along the rail at [p] (unit vector, counter-clockwise on
  /// screen when [sign] is +1).
  Vec2 railTangent(Vec2 p, double sign) {
    final radial = p.normalized;
    return Vec2(-radial.y, radial.x) * sign;
  }
}
