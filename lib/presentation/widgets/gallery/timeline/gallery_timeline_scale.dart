import 'dart:math' as math;

import 'package:intl/intl.dart';

import '../../../../data/services/gallery/unified_gallery_service.dart'
    show GalleryTimelineEntry;

typedef GalleryTimeMark = ({int index, String? label, bool major});

/// 用筛选后图片的顺序做连续坐标。没有图片的时段不占位置，同排、
/// 同一分钟的图片也有各自的落点。日历刻度只负责标注，不参与排版。
class GalleryTimelineScale {
  const GalleryTimelineScale(this.entries, this.start, this.span, this.height);

  final List<GalleryTimelineEntry> entries;
  final double start, span, height;

  double get end => start + span;
  bool get overview => span >= entries.length - 1;
  bool get detailed => !overview && height / span >= 10;

  double yAt(num index) => (index - start) / span * height;

  /// 缩放后优先显示当前图片，太近的标记保留小点。概览先排年份。
  List<GalleryTimeMark> marks(String locale, int current) {
    final first = start.ceil(), last = end.floor();
    DateTime date(int i) => entries[i].modifiedAt;
    final days = date(last).difference(date(first)).inDays.abs();
    final months = overview || !detailed && days >= 90;
    final times = detailed || !months && days < 2;
    final format = times
        ? DateFormat('H:mm', locale)
        : months
        ? DateFormat.MMM(locale)
        : DateFormat('M/d', locale);
    final result = <GalleryTimeMark>[];
    final gap = span * 21 / height;
    final selected = detailed && current >= first && current <= last;
    int? previous;
    int? year;
    int minute(int i) => date(i).millisecondsSinceEpoch ~/ 60000;

    // 跨过同月、同日的大段图片，缩放和随动时只访问可显示的刻度。
    int period(int i) {
      final d = date(i);
      final month = d.year * 12 + d.month;
      return months ? month : month * 32 + d.day;
    }

    int afterPeriod(int i) {
      final key = period(i);
      var lo = i + 1, hi = last + 1;
      while (lo < hi) {
        final mid = (lo + hi) >> 1;
        if (period(mid) == key) {
          lo = mid + 1;
        } else {
          hi = mid;
        }
      }
      return lo;
    }

    for (var i = first; i <= last;) {
      final d = date(i);
      final major = months && year != d.year;
      final sameMinute =
          times &&
          ((previous != null && minute(previous) == minute(i)) ||
              (selected && minute(i) == minute(current)));
      final nearCurrent = selected && (current - i).abs() < gap;
      if (major &&
          previous != null &&
          i - previous < gap &&
          !result.last.major) {
        result.removeLast();
        previous = result.lastOrNull?.index;
      }
      final fits = previous == null || i - previous >= gap;
      if ((selected && i == current) || (fits && !nearCurrent && !sameMinute)) {
        result.add((
          index: i,
          label: major ? '${d.year}' : format.format(d),
          major: major,
        ));
        previous = i;
        year = d.year;
      } else if (detailed) {
        result.add((index: i, label: null, major: false));
      }
      i = !times
          ? afterPeriod(i)
          : i + (detailed ? 1 : math.max(1, gap.ceil()));
    }
    return result;
  }
}
