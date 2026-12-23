import 'dart:math' as math;
import 'dart:ui';

import 'gen_contract.dart';

/// 像素尺寸和可选的预算弧。cap 是这条弧允许的最大网格面积，不是扣费。
typedef ArcSize = ({int width, int height, int? cap});
typedef ArcRatio = (int, int);
typedef ArcBand = ({int area, int cost, double radius});

/// 拖动帧结果：包含合法 64px 尺寸、用于丝滑绘制的连续极坐标，以及吸附锁定的轨道与比例索引。
typedef ArcDragStep = ({
  ArcSize size,
  double radiusPx,
  double angle,
  int? bandIndex,
  int? ratioIndex,
});

enum ArcHandle { corner, width, height }

class _Point {
  _Point(this.x, this.y)
    : area = x * y,
      logArea = math.log(x * y),
      tilt = math.log(y / x);
  final int x, y, area;
  final double logArea, tilt;
  ArcSize at(int? cap) => (width: x * 64, height: y * 64, cap: cap);
}

/// 半径表示预算，方向表示真实高宽比。可达点只建立一次，无需在拖动时遍历像素。
class GenSizeArcs {
  GenSizeArcs(this.pricing, this.count) {
    final max = pricing.maxPixels ~/ (64 * 64);
    // 只查询可达面积。超过本次张数限制或单张费用上限的区间剔除。
    limit = _last(max, (a) => _cost(a) >= 0);
    final targets = count == 1
        ? [256, 384, 512, 640, limit]
        : count <= 4
        ? [128, 256, 384, 512, limit]
        : [50, limit];
    final values = <int, int>{};
    for (final target in targets) {
      final a = _last(math.min(target, limit), (a) => true);
      if (a == 0) continue;
      final cost = _cost(a);
      values[cost] = _last(limit, (v) => _cost(v) <= cost);
    }
    final start = values.length <= 2 ? .6 : .47;
    bands = [
      for (final (i, entry) in values.entries.indexed)
        (
          area: entry.value,
          cost: entry.key,
          radius: values.length == 1
              ? 1.0
              : start + (1 - start) * i / (values.length - 1),
        ),
    ];
  }

  final GenSizePricing pricing;
  final int count;
  static const ratios = <ArcRatio>[
    (21, 9),
    (16, 9),
    (4, 3),
    (1, 1),
    (3, 4),
    (9, 16),
    (9, 21),
  ];
  static final _points = [
    for (var x = 1; x <= 64; x++)
      for (var y = 1; y <= 64; y++) _Point(x, y),
  ]..sort((a, b) => a.area.compareTo(b.area));
  static final _byArea = {for (final p in _points) p.area: p};
  static final _areas = _byArea.keys.toList();
  final _prices = <int, int>{};
  late final int limit;
  late final List<ArcBand> bands;

  int _last(int upper, bool Function(int) test) {
    int lo = 0, hi = _areas.length;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2, a = _areas[mid];
      if (a <= upper && test(a)) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo == 0 ? 0 : _areas[lo - 1];
  }

  int _cost(int area) => _prices.putIfAbsent(area, () {
    final p = _byArea[area]!;
    return pricing.quote(p.x * 64, p.y * 64, count);
  });

  int areaOf(ArcSize s) => s.width * s.height ~/ (64 * 64);
  int quote(ArcSize s) => pricing.quote(s.width, s.height, count);
  int ceiling(ArcSize s) {
    if (s.cap != null) return s.cap!;
    final cost = quote(s);
    return cost < 0 ? limit : _last(limit, (a) => _cost(a) <= cost);
  }

  double radius(int area) {
    final first = bands.first;
    if (area <= first.area) return math.sqrt(area / first.area) * first.radius;
    for (int i = 1; i < bands.length; i++) {
      final a = bands[i - 1], b = bands[i];
      if (area <= b.area) {
        return a.radius +
            (b.radius - a.radius) * (area - a.area) / (b.area - a.area);
      }
    }
    return 1;
  }

  double _area(double r) {
    final first = bands.first;
    if (r <= first.radius) {
      final t = r / first.radius;
      return math.max(1.0, first.area * t * t);
    }
    for (int i = 1; i < bands.length; i++) {
      final a = bands[i - 1], b = bands[i];
      if (r <= b.radius) {
        return a.area +
            (b.area - a.area) * (r - a.radius) / (b.radius - a.radius);
      }
    }
    return limit.toDouble();
  }

  int bandIndexFor(ArcSize s) {
    final target = s.cap ?? areaOf(s);
    for (int i = 0; i < bands.length; i++) {
      if (bands[i].area >= target) return i;
    }
    return bands.length - 1;
  }

  Offset corner(ArcSize s, double side) => Offset.fromDirection(
    math.atan2(s.height, s.width),
    side * radius(s.cap ?? areaOf(s)),
  );

  ArcSize? exact(ArcRatio ratio, int maxArea) {
    final gcd = ratio.$1.gcd(ratio.$2),
        x = ratio.$1 ~/ gcd,
        y = ratio.$2 ~/ gcd;
    final m = math.min(
      64 ~/ math.max(x, y),
      math.sqrt(maxArea / (x * y)).floor(),
    );
    if (m < 1) return null;
    return (
      width: x * m * 64,
      height: y * m * 64,
      cap: bands.any((b) => b.area == maxArea) ? maxArea : null,
    );
  }

  ArcSize onBand(ArcSize current, ArcBand band) {
    for (final ratio in ratios) {
      if (current.width * ratio.$2 == current.height * ratio.$1) {
        final precise = exact(ratio, band.area);
        if (precise != null) return precise;
      }
    }
    return _pick(
      band.area.toDouble(),
      math.atan2(current.height, current.width),
      band.area,
    );
  }

  // 优先贴近比例，余下误差留在预算内。对数让横竖两种方向等价。
  ArcSize _pick(double area, double angle, int? cap) {
    final bound = math.min(64.0, 4096 / area);
    final tilt = math.log(math.tan(angle).clamp(1 / bound, bound)),
        size = math.log(area);
    var score = double.infinity;
    var chosen = _points.first;
    for (final p in _points) {
      if (p.area > area + 1e-7) break;
      final a = p.logArea - size, b = p.tilt - tilt;
      final error = a * a + 4.5 * b * b;
      if (error < score) {
        score = error;
        chosen = p;
      }
    }
    return chosen.at(cap);
  }

  ArcSize drag(
    ArcSize current,
    Offset offset,
    double side,
    ArcHandle handle, {
    required bool snap,
  }) => dragStep(current, offset, side, handle, snap: snap).size;

  /// 方案 A 丝滑导轨吸附：
  /// - 开启吸附且拖角点时，径向直接锁在预算圆弧导轨上，仅在跨过相邻两轨中线 + 12% 迟滞带时换轨；
  /// - 切向返回连续弧角，路过 7 条标准比例刻度时用迟滞磁吸（进入 4.6px / 退出 7.8px），
  ///   且仅当精确比例占满预算 >= 84% 时直接锁精确解，避免预算缩水或角度打架；
  /// - 关闭吸附（或按住 Alt）时自由选点，同样返回连续跟手极坐标。
  ArcDragStep dragStep(
    ArcSize current,
    Offset offset,
    double side,
    ArcHandle handle, {
    required bool snap,
    int? lockedBandIndex,
    int? lockedRatioIndex,
  }) {
    if (handle != ArcHandle.corner) {
      final width = handle == ArcHandle.width;
      final fixed = ((width ? current.height : current.width) / 64)
          .round()
          .clamp(1, 64);
      final target = width ? offset.dx : offset.dy;
      var delta = double.infinity, chosen = 1;
      for (int k = 1; k <= 64 && k * fixed <= limit; k++) {
        final pos =
            radius(k * fixed) * side * k / math.sqrt(k * k + fixed * fixed);
        final distance = (target - pos).abs();
        if (distance < delta) {
          chosen = k;
          delta = distance;
        }
      }
      if (snap) {
        // 单边拖动保持另一边不变，吸附只向预算以内取整。
        final ceiling = chosen * fixed;
        for (final b in bands) {
          final k = b.area ~/ fixed;
          if (k < 1 || k > 64 || b.area > ceiling) continue;
          final pos =
              radius(k * fixed) * side * k / math.sqrt(k * k + fixed * fixed);
          if ((target - pos).abs() <= 7) {
            chosen = k;
            break;
          }
        }
      }
      final size = (
        width: (width ? chosen : fixed) * 64,
        height: (width ? fixed : chosen) * 64,
        cap: null,
      );
      final c = corner(size, side);
      return (
        size: size,
        radiusPx: c.distance,
        angle: c.direction,
        bandIndex: null,
        ratioIndex: null,
      );
    }

    final point = Offset(
      math.max(0.0001, offset.dx),
      math.max(0.0001, offset.dy),
    );
    final dist = point.distance;
    final rawR = math.min(1.0, dist / side);
    final rawAngle = point.direction;

    if (!snap) {
      final area = _area(rawR);
      final thetaMin = math.atan(area / 4096);
      final clampedAngle = rawAngle.clamp(thetaMin, math.pi / 2 - thetaMin);
      final picked = _pick(area, clampedAngle, null);
      return (
        size: picked,
        radiusPx: math.max(16.0, rawR * side),
        angle: clampedAngle,
        bandIndex: null,
        ratioIndex: null,
      );
    }

    // 1. 径向导轨锁定 + 中线迟滞换轨
    int idx;
    if (lockedBandIndex != null &&
        lockedBandIndex >= 0 &&
        lockedBandIndex < bands.length) {
      idx = lockedBandIndex;
    } else {
      idx = 0;
      var best = double.infinity;
      for (int i = 0; i < bands.length; i++) {
        final d = (rawR - bands[i].radius).abs();
        if (d < best) {
          best = d;
          idx = i;
        }
      }
    }
    while (idx < bands.length - 1) {
      final rA = bands[idx].radius, rB = bands[idx + 1].radius;
      if (rawR > (rA + rB) * 0.5 + (rB - rA) * 0.12) {
        idx++;
      } else {
        break;
      }
    }
    while (idx > 0) {
      final rA = bands[idx - 1].radius, rB = bands[idx].radius;
      if (rawR < (rA + rB) * 0.5 - (rB - rA) * 0.12) {
        idx--;
      } else {
        break;
      }
    }

    final band = bands[idx];
    final railR = band.radius * side;

    // 2. 切向夹紧至有效弧段 + 迟滞比例磁吸
    final thetaMin = math.atan(band.area / 4096);
    final thetaMax = math.pi / 2 - thetaMin;
    final clampedRaw = rawAngle.clamp(thetaMin, thetaMax);
    final arcRadius = math.max(150.0, railR);
    final (visAngle, nextRatioIdx) = _snapRatio(
      clampedRaw,
      arcRadius,
      thetaMin,
      thetaMax,
      lockedRatioIndex,
    );

    // 3. 选点：标准比例在预算不大幅缩水（>= 84%）时直接给精确比例
    ArcSize picked;
    if (nextRatioIdx != null) {
      final ex = exact(ratios[nextRatioIdx], band.area);
      if (ex != null && areaOf(ex) >= band.area * 0.84) {
        picked = ex;
      } else {
        picked = _pick(band.area.toDouble(), visAngle, band.area);
      }
    } else {
      picked = _pick(band.area.toDouble(), visAngle, band.area);
    }

    return (
      size: picked,
      radiusPx: railR,
      angle: visAngle,
      bandIndex: idx,
      ratioIndex: nextRatioIdx,
    );
  }

  (double, int?) _snapRatio(
    double angle,
    double arcRadius,
    double thetaMin,
    double thetaMax,
    int? lockedRatioIndex,
  ) {
    const enterPx = 4.6;
    const exitPx = 7.8;
    if (lockedRatioIndex != null &&
        lockedRatioIndex >= 0 &&
        lockedRatioIndex < ratios.length) {
      final (rx, ry) = ratios[lockedRatioIndex];
      final theta = math.atan2(ry, rx);
      if (theta >= thetaMin &&
          theta <= thetaMax &&
          (angle - theta).abs() * arcRadius <= exitPx) {
        return (theta, lockedRatioIndex);
      }
    }
    for (int i = 0; i < ratios.length; i++) {
      final (rx, ry) = ratios[i];
      final theta = math.atan2(ry, rx);
      if (theta < thetaMin || theta > thetaMax) continue;
      if ((angle - theta).abs() * arcRadius <= enterPx) {
        return (theta, i);
      }
    }
    return (angle, null);
  }
}
