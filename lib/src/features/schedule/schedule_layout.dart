import 'dart:math' as math;

import 'schedule_models.dart';

/// Continuous real-time vertical range for the timetable grid.
class ScheduleTimelineRange {
  const ScheduleTimelineRange({
    required this.startMinute,
    required this.endMinute,
  });

  final int startMinute;
  final int endMinute;

  int get totalMinutes => (endMinute - startMinute).clamp(60, 24 * 60);

  /// Computes a real-time day span covering all bell [periods] as well as any
  /// early-morning or late-night [weekItems].
  factory ScheduleTimelineRange.compute({
    required List<BellPeriod> periods,
    required Iterable<ScheduleItem> weekItems,
  }) {
    var minMinute = periods.isNotEmpty ? periods.first.startMinute : 8 * 60;
    var maxMinute = periods.isNotEmpty ? periods.last.endMinute : 21 * 60;

    for (final item in weekItems) {
      if (item.startMinute < minMinute) {
        minMinute = item.startMinute;
      }
      if (item.effectiveEndMinute > maxMinute) {
        maxMinute = item.effectiveEndMinute;
      }
    }

    // Round down/up cleanly to 15-minute bounds with small breathing room.
    final roundedStart = ((minMinute ~/ 15) * 15).clamp(0, 23 * 60);
    final roundedEnd = (((maxMinute + 14) ~/ 15) * 15).clamp(
      roundedStart + 60,
      24 * 60,
    );
    return ScheduleTimelineRange(
      startMinute: roundedStart,
      endMinute: roundedEnd,
    );
  }
}

/// Positioned geometry for a single schedule block inside one day column.
class ScheduleBlockPlacement {
  const ScheduleBlockPlacement({
    required this.item,
    required this.top,
    required this.height,
    required this.columnIndex,
    required this.columnCount,
  });

  final ScheduleItem item;
  final double top;
  final double height;
  final int columnIndex;
  final int columnCount;
}

/// Computes true real-time proportional pixel coordinates and conflict-splitting
/// columns for a day's schedules.
///
/// Every minute maps linearly (`rowHeight / 45.0` px/min) so non-overlapping
/// events—even closely spaced ones or events during lunch/dinner breaks—never
/// collide visually, while genuinely overlapping events split width evenly.
final class ScheduleDayLayout {
  ScheduleDayLayout._();

  static const double _standardPeriodMinutes = 45.0;

  static double pixelsPerMinute(double rowHeight) =>
      rowHeight / _standardPeriodMinutes;

  static double minuteToY(
    int minute,
    ScheduleTimelineRange range,
    double rowHeight,
  ) {
    final clamped = minute.clamp(range.startMinute, range.endMinute);
    return (clamped - range.startMinute) * pixelsPerMinute(rowHeight);
  }

  static double totalHeight(ScheduleTimelineRange range, double rowHeight) {
    return range.totalMinutes * pixelsPerMinute(rowHeight);
  }

  /// Lays out all [items] for a single day on the real-time axis, splitting
  /// concurrent overlapping schedules evenly across columns (`1/2`, `1/3`, ...).
  static List<ScheduleBlockPlacement> computeDayPlacements({
    required List<ScheduleItem> items,
    required ScheduleTimelineRange range,
    required double rowHeight,
  }) {
    if (items.isEmpty) {
      return const [];
    }

    final sorted = List<ScheduleItem>.from(items)
      ..sort((a, b) {
        final startCmp = a.startMinute.compareTo(b.startMinute);
        if (startCmp != 0) {
          return startCmp;
        }
        return b.effectiveEndMinute.compareTo(a.effectiveEndMinute);
      });

    // Partition into connected overlap clusters (strict inequality: touching
    // times like 13:00 and 13:00 do NOT overlap).
    final clusters = <List<ScheduleItem>>[];
    var currentCluster = <ScheduleItem>[];
    var clusterMaxEnd = -1;

    for (final item in sorted) {
      if (currentCluster.isEmpty || item.startMinute < clusterMaxEnd) {
        currentCluster.add(item);
        if (item.effectiveEndMinute > clusterMaxEnd) {
          clusterMaxEnd = item.effectiveEndMinute;
        }
      } else {
        clusters.add(currentCluster);
        currentCluster = [item];
        clusterMaxEnd = item.effectiveEndMinute;
      }
    }
    if (currentCluster.isNotEmpty) {
      clusters.add(currentCluster);
    }

    final placements = <ScheduleBlockPlacement>[];
    for (var cIdx = 0; cIdx < clusters.length; cIdx++) {
      final cluster = clusters[cIdx];
      final nextClusterStartY = cIdx + 1 < clusters.length
          ? minuteToY(clusters[cIdx + 1].first.startMinute, range, rowHeight)
          : totalHeight(range, rowHeight);

      final columnEndMinutes = <int>[];
      final columnItems = <List<ScheduleItem>>[];
      final assignedColumn = <ScheduleItem, int>{};

      for (final item in cluster) {
        var col = -1;
        for (var i = 0; i < columnEndMinutes.length; i++) {
          if (columnEndMinutes[i] <= item.startMinute) {
            col = i;
            columnEndMinutes[i] = item.effectiveEndMinute;
            columnItems[i].add(item);
            break;
          }
        }
        if (col == -1) {
          col = columnEndMinutes.length;
          columnEndMinutes.add(item.effectiveEndMinute);
          columnItems.add([item]);
        }
        assignedColumn[item] = col;
      }

      final totalCols = columnEndMinutes.length;
      for (var col = 0; col < totalCols; col++) {
        final itemsInCol = columnItems[col];
        for (var j = 0; j < itemsInCol.length; j++) {
          final item = itemsInCol[j];
          final top = minuteToY(item.startMinute, range, rowHeight);
          final naturalBottom = minuteToY(
            item.effectiveEndMinute,
            range,
            rowHeight,
          );
          final ceilingY = j + 1 < itemsInCol.length
              ? minuteToY(itemsInCol[j + 1].startMinute, range, rowHeight)
              : nextClusterStartY;

          // Keep a readable minimum height ONLY within the available gap so
          // a short event never visually overflows into the next non-overlapping item.
          final availableHeight = math.max(12.0, ceilingY - top);
          final naturalHeight = math.max(0.0, naturalBottom - top);
          final desiredMin = math.min(24.0, availableHeight);
          final height = naturalHeight
              .clamp(desiredMin, availableHeight)
              .toDouble();

          placements.add(
            ScheduleBlockPlacement(
              item: item,
              top: top,
              height: height,
              columnIndex: assignedColumn[item]!,
              columnCount: totalCols,
            ),
          );
        }
      }
    }

    return placements;
  }

  /// Exports a list of schedules to standard iCalendar (`.ics`) format.
  static String exportToIcs(List<ScheduleItem> items) {
    final buffer = StringBuffer()
      ..writeln('BEGIN:VCALENDAR')
      ..writeln('VERSION:2.0')
      ..writeln('PRODID:-//MyHZCU//Schedule//ZH');

    for (final item in items) {
      final start = DateTime(
        item.date.year,
        item.date.month,
        item.date.day,
        item.startMinute ~/ 60,
        item.startMinute % 60,
      );
      final endMin = item.effectiveEndMinute;
      final end = DateTime(
        item.date.year,
        item.date.month,
        item.date.day,
        endMin ~/ 60,
        endMin % 60,
      );
      final descParts = <String>[
        '类型：${item.typeLabel}',
        if (item.effectiveTeacher != null) '教师：${item.effectiveTeacher}',
        for (final entry in item.customAttributes.entries)
          if (entry.key != '教师') '${entry.key}：${entry.value}',
        if (item.notes.isNotEmpty) item.notes,
      ];

      buffer
        ..writeln('BEGIN:VEVENT')
        ..writeln('UID:${item.id}@myhzcu.app')
        ..writeln('DTSTART:${_icsDateTime(start)}')
        ..writeln('DTEND:${_icsDateTime(end)}')
        ..writeln('SUMMARY:${_escapeIcs(item.title)}');
      if (item.location.isNotEmpty) {
        buffer.writeln('LOCATION:${_escapeIcs(item.location)}');
      }
      if (descParts.isNotEmpty) {
        buffer.writeln('DESCRIPTION:${_escapeIcs(descParts.join('\\n'))}');
      }
      buffer.writeln('END:VEVENT');
    }

    buffer.writeln('END:VCALENDAR');
    return buffer.toString();
  }

  static String _icsDateTime(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final h = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return '$y$m${d}T$h${min}00';
  }

  static String _escapeIcs(String value) {
    return value
        .replaceAll('\\', '\\\\')
        .replaceAll(',', '\\,')
        .replaceAll(';', '\\;')
        .replaceAll('\n', '\\n');
  }
}
