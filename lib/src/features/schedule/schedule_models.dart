import 'dart:convert';

import 'package:material_ui/material_ui.dart';

enum ScheduleType {
  course('课程', '课'),
  exam('考试', '考'),
  activity('活动', '活'),
  lecture('讲座', '讲'),
  other('其他', '其'),
  custom('自定义', '自');

  const ScheduleType(this.defaultLabel, this.defaultWatermark);

  final String defaultLabel;
  final String defaultWatermark;
}

enum ScheduleSource { portalCourse, userCreated, jwExam }

enum SchedulePaletteStyle { vivid, tonal }

/// One bell period on the left vertical timetable axis.
class BellPeriod {
  const BellPeriod({
    required this.index,
    required this.startMinute,
    required this.endMinute,
  });

  final int index;
  final int startMinute;
  final int endMinute;

  String get startLabel => formatMinuteOfDay(startMinute);
  String get endLabel => formatMinuteOfDay(endMinute);

  Map<String, Object?> toJson() => {
    'index': index,
    'startMinute': startMinute,
    'endMinute': endMinute,
  };

  static BellPeriod? tryFromJson(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final idx = raw['index'];
    final start = raw['startMinute'];
    final end = raw['endMinute'];
    if (idx is! int || start is! int || end is! int) {
      return null;
    }
    return BellPeriod(index: idx, startMinute: start, endMinute: end);
  }
}

/// Verified default HZCU 13-period schedule matching `docs/references/timetable.jpg`.
const defaultHzcuBellPeriods = <BellPeriod>[
  BellPeriod(index: 1, startMinute: 8 * 60, endMinute: 8 * 60 + 45),
  BellPeriod(index: 2, startMinute: 8 * 60 + 50, endMinute: 9 * 60 + 35),
  BellPeriod(index: 3, startMinute: 9 * 60 + 50, endMinute: 10 * 60 + 35),
  BellPeriod(index: 4, startMinute: 10 * 60 + 40, endMinute: 11 * 60 + 25),
  BellPeriod(index: 5, startMinute: 11 * 60 + 30, endMinute: 12 * 60 + 15),
  BellPeriod(index: 6, startMinute: 13 * 60 + 30, endMinute: 14 * 60 + 15),
  BellPeriod(index: 7, startMinute: 14 * 60 + 20, endMinute: 15 * 60 + 5),
  BellPeriod(index: 8, startMinute: 15 * 60 + 20, endMinute: 16 * 60 + 5),
  BellPeriod(index: 9, startMinute: 16 * 60 + 10, endMinute: 16 * 60 + 55),
  BellPeriod(index: 10, startMinute: 18 * 60 + 30, endMinute: 19 * 60 + 15),
  BellPeriod(index: 11, startMinute: 19 * 60 + 20, endMinute: 20 * 60 + 5),
  BellPeriod(index: 12, startMinute: 20 * 60 + 10, endMinute: 20 * 60 + 55),
  BellPeriod(index: 13, startMinute: 21 * 60 + 35, endMinute: 22 * 60 + 20),
];

/// Metadata for a teaching week fetched from `listZcKcb`.
class TeachingWeekInfo {
  const TeachingWeekInfo({
    required this.weekNumber,
    required this.mondayDate,
    this.semester,
    this.isCurrent = false,
  });

  final int weekNumber;
  final DateTime mondayDate;
  final String? semester;
  final bool isCurrent;

  DateTime dateForWeekday(int weekday) {
    final normalized = DateTime(
      mondayDate.year,
      mondayDate.month,
      mondayDate.day,
    );
    return normalized.add(Duration(days: weekday - 1));
  }

  Map<String, Object?> toJson() => {
    'weekNumber': weekNumber,
    'mondayDate': formatIsoDate(mondayDate),
    'semester': semester,
    'isCurrent': isCurrent,
  };

  static TeachingWeekInfo? tryFromJson(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final weekNum = raw['weekNumber'];
    final mondayRaw = raw['mondayDate'];
    if (weekNum is! int || mondayRaw is! String) {
      return null;
    }
    final monday = DateTime.tryParse(mondayRaw);
    if (monday == null) {
      return null;
    }
    return TeachingWeekInfo(
      weekNumber: weekNum,
      mondayDate: monday,
      semester: raw['semester'] is String ? raw['semester'] as String : null,
      isCurrent: raw['isCurrent'] is bool ? raw['isCurrent'] as bool : false,
    );
  }
}

/// Unified schedule entry covering courses, exams, activities, lectures, and
/// user-created events.
class ScheduleItem {
  ScheduleItem({
    required this.id,
    required this.title,
    required this.type,
    required DateTime date,
    required this.startMinute,
    this.endMinute,
    this.customTypeLabel,
    this.location = '',
    this.notes = '',
    this.teacher,
    this.customAttributes = const {},
    this.source = ScheduleSource.userCreated,
    this.colorIndex,
  }) : date = DateTime(date.year, date.month, date.day);

  final String id;
  final String title;
  final ScheduleType type;
  final String? customTypeLabel;
  final DateTime date;
  final int startMinute;

  /// Optional end time in minutes from midnight. When null, the UI omits the
  /// end time text while rendering a default 90-minute block on the grid.
  final int? endMinute;
  final String location;
  final String notes;
  final String? teacher;
  final Map<String, String> customAttributes;
  final ScheduleSource source;
  final int? colorIndex;

  static const int defaultDurationMinutes = 90;

  int get effectiveEndMinute {
    final raw = endMinute ?? (startMinute + defaultDurationMinutes);
    return raw > startMinute ? raw : startMinute + 30;
  }

  String get typeLabel {
    if (type == ScheduleType.custom &&
        customTypeLabel != null &&
        customTypeLabel!.trim().isNotEmpty) {
      return customTypeLabel!.trim();
    }
    return type.defaultLabel;
  }

  String get watermarkChar {
    final label = typeLabel;
    if (label.isEmpty) {
      return type.defaultWatermark;
    }
    return label.characters.first;
  }

  /// Displays `HH:mm-HH:mm` when an explicit end time exists, otherwise `HH:mm`.
  String get timeRangeLabel {
    final start = formatMinuteOfDay(startMinute);
    if (endMinute == null) {
      return start;
    }
    return '$start-${formatMinuteOfDay(endMinute!)}';
  }

  String? get effectiveTeacher {
    if (teacher != null && teacher!.trim().isNotEmpty) {
      return teacher!.trim();
    }
    final attr = customAttributes['教师'];
    if (attr != null && attr.trim().isNotEmpty) {
      return attr.trim();
    }
    return null;
  }

  bool isSameDay(DateTime other) =>
      date.year == other.year &&
      date.month == other.month &&
      date.day == other.day;

  ScheduleItem copyWith({
    String? id,
    String? title,
    ScheduleType? type,
    String? customTypeLabel,
    bool clearCustomTypeLabel = false,
    DateTime? date,
    int? startMinute,
    int? endMinute,
    bool clearEndMinute = false,
    String? location,
    String? notes,
    String? teacher,
    bool clearTeacher = false,
    Map<String, String>? customAttributes,
    ScheduleSource? source,
    int? colorIndex,
  }) {
    return ScheduleItem(
      id: id ?? this.id,
      title: title ?? this.title,
      type: type ?? this.type,
      customTypeLabel: clearCustomTypeLabel
          ? null
          : (customTypeLabel ?? this.customTypeLabel),
      date: date ?? this.date,
      startMinute: startMinute ?? this.startMinute,
      endMinute: clearEndMinute ? null : (endMinute ?? this.endMinute),
      location: location ?? this.location,
      notes: notes ?? this.notes,
      teacher: clearTeacher ? null : (teacher ?? this.teacher),
      customAttributes: customAttributes ?? this.customAttributes,
      source: source ?? this.source,
      colorIndex: colorIndex ?? this.colorIndex,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'type': type.name,
    'customTypeLabel': customTypeLabel,
    'date': formatIsoDate(date),
    'startMinute': startMinute,
    'endMinute': endMinute,
    'location': location,
    'notes': notes,
    'teacher': teacher,
    'customAttributes': customAttributes,
    'source': source.name,
    'colorIndex': colorIndex,
  };

  static ScheduleItem? tryFromJson(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final id = raw['id'];
    final title = raw['title'];
    final dateRaw = raw['date'];
    final startMinute = raw['startMinute'];
    if (id is! String ||
        title is! String ||
        dateRaw is! String ||
        startMinute is! int) {
      return null;
    }
    final date = DateTime.tryParse(dateRaw);
    if (date == null) {
      return null;
    }
    final typeName = raw['type'] is String ? raw['type'] as String : null;
    final type =
        ScheduleType.values.asNameMap()[typeName] ?? ScheduleType.other;
    final sourceName = raw['source'] is String ? raw['source'] as String : null;
    final source =
        ScheduleSource.values.asNameMap()[sourceName] ??
        ScheduleSource.userCreated;
    final attrsRaw = raw['customAttributes'];
    final attrs = <String, String>{};
    if (attrsRaw is Map) {
      attrsRaw.forEach((key, value) {
        if (key is String && value is String) {
          attrs[key] = value;
        }
      });
    }

    return ScheduleItem(
      id: id,
      title: title,
      type: type,
      customTypeLabel: raw['customTypeLabel'] is String
          ? raw['customTypeLabel'] as String
          : null,
      date: date,
      startMinute: startMinute,
      endMinute: raw['endMinute'] is int ? raw['endMinute'] as int : null,
      location: raw['location'] is String ? raw['location'] as String : '',
      notes: raw['notes'] is String ? raw['notes'] as String : '',
      teacher: raw['teacher'] is String ? raw['teacher'] as String : null,
      customAttributes: attrs,
      source: source,
      colorIndex: raw['colorIndex'] is int ? raw['colorIndex'] as int : null,
    );
  }
}

/// Prefilled parameters sent from a course detail drawer's 「快速请假」 button
/// to the 「课程请假」 service page.
class QuickLeaveDraft {
  const QuickLeaveDraft({
    required this.courseTitle,
    required this.date,
    required this.startMinute,
    required this.endMinute,
    this.teacher,
    this.location,
  });

  factory QuickLeaveDraft.fromCourse(ScheduleItem item) {
    final adjustedStart = (item.startMinute - 20).clamp(0, 24 * 60 - 1);
    final adjustedEnd = (item.effectiveEndMinute + 20).clamp(
      adjustedStart + 10,
      24 * 60,
    );
    return QuickLeaveDraft(
      courseTitle: item.title,
      date: item.date,
      startMinute: adjustedStart,
      endMinute: adjustedEnd,
      teacher: item.effectiveTeacher,
      location: item.location.isEmpty ? null : item.location,
    );
  }

  final String courseTitle;
  final DateTime date;
  final int startMinute;
  final int endMinute;
  final String? teacher;
  final String? location;
}

/// Appearance settings edited from the timetable's floating menu.
class ScheduleAppearance {
  const ScheduleAppearance({
    this.showWeekend = true,
    this.showPeriodTimes = true,
    this.rowHeight = 56,
    this.paletteStyle = SchedulePaletteStyle.tonal,
  });

  final bool showWeekend;
  final bool showPeriodTimes;
  final double rowHeight;
  final SchedulePaletteStyle paletteStyle;

  ScheduleAppearance copyWith({
    bool? showWeekend,
    bool? showPeriodTimes,
    double? rowHeight,
    SchedulePaletteStyle? paletteStyle,
  }) {
    return ScheduleAppearance(
      showWeekend: showWeekend ?? this.showWeekend,
      showPeriodTimes: showPeriodTimes ?? this.showPeriodTimes,
      rowHeight: (rowHeight ?? this.rowHeight).clamp(44, 76),
      paletteStyle: paletteStyle ?? this.paletteStyle,
    );
  }

  Map<String, Object?> toJson() => {
    'showWeekend': showWeekend,
    'showPeriodTimes': showPeriodTimes,
    'rowHeight': rowHeight,
    'paletteStyle': paletteStyle.name,
  };

  String encode() => jsonEncode(toJson());

  static ScheduleAppearance decodeOrDefault(String? raw) {
    if (raw == null || raw.isEmpty) {
      return const ScheduleAppearance();
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return const ScheduleAppearance();
      }
      final paletteName = decoded['paletteStyle'] is String
          ? decoded['paletteStyle'] as String
          : null;
      return ScheduleAppearance(
        showWeekend: decoded['showWeekend'] is bool
            ? decoded['showWeekend'] as bool
            : true,
        showPeriodTimes: decoded['showPeriodTimes'] is bool
            ? decoded['showPeriodTimes'] as bool
            : true,
        rowHeight: decoded['rowHeight'] is num
            ? (decoded['rowHeight'] as num).toDouble().clamp(44, 76)
            : 56,
        paletteStyle:
            SchedulePaletteStyle.values.asNameMap()[paletteName] ??
            SchedulePaletteStyle.tonal,
      );
    } catch (_) {
      return const ScheduleAppearance();
    }
  }
}

/// Summary rendered in the top Home Schedule Card.
class HomeScheduleSummary {
  const HomeScheduleSummary({
    required this.isTomorrow,
    required this.date,
    required this.items,
  });

  final bool isTomorrow;
  final DateTime date;
  final List<ScheduleItem> items;

  String get headline {
    if (items.isEmpty) {
      return '今明两天都没有安排';
    }
    final prefix = isTomorrow ? '明日' : '今日';
    return '$prefix有 ${items.length} 个日程安排';
  }
}

/// Vibrant course/event palette inspired by `docs/references/timetable.jpg`.
const scheduleVividPalette = <Color>[
  Color(0xFFEA4C6A), // coral red
  Color(0xFF5698F7), // azure blue
  Color(0xFF49D5A5), // mint green
  Color(0xFFAE7CF6), // lavender purple
  Color(0xFFF3A738), // amber orange
  Color(0xFFEB7553), // vermilion
  Color(0xFF43AEEB), // sky blue
  Color(0xFFDF728E), // rose pink
  Color(0xFFE7D33E), // warm yellow
  Color(0xFF60B664), // leaf green
];

Color scheduleBlockColor(
  ScheduleItem item,
  ColorScheme colors,
  SchedulePaletteStyle style,
) {
  final idx =
      (item.colorIndex ?? item.title.hashCode.abs()) %
      scheduleVividPalette.length;
  final vivid = scheduleVividPalette[idx];
  if (style == SchedulePaletteStyle.vivid) {
    return vivid;
  }
  return Color.alphaBlend(
    vivid.withValues(alpha: 0.24),
    colors.surfaceContainerHigh,
  );
}

Color scheduleBlockForeground(
  Color background,
  ColorScheme colors,
  SchedulePaletteStyle style,
) {
  if (style == SchedulePaletteStyle.tonal) {
    return colors.onSurface;
  }
  return background.computeLuminance() > 0.62
      ? const Color(0xFF2B2610)
      : Colors.white;
}

String formatMinuteOfDay(int minutes) {
  final clamped = minutes.clamp(0, 24 * 60);
  final h = (clamped ~/ 60).toString().padLeft(2, '0');
  final m = (clamped % 60).toString().padLeft(2, '0');
  return '$h:$m';
}

String formatIsoDate(DateTime date) {
  final y = date.year.toString().padLeft(4, '0');
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

DateTime mondayOfWeek(DateTime date) {
  final normalized = DateTime(date.year, date.month, date.day);
  return normalized.subtract(Duration(days: normalized.weekday - 1));
}
