import 'dart:convert';

import '../../core/auth/cas_models.dart';
import '../../core/auth/portal_client.dart';
import 'schedule_models.dart';

/// Result of syncing timetable metadata and courses for a week from my.hzcu.edu.cn.
class PortalTimetableSyncResult {
  const PortalTimetableSyncResult({
    required this.periods,
    required this.weeks,
    required this.weekNumber,
    required this.semester,
    required this.courses,
  });

  final List<BellPeriod> periods;
  final List<TeachingWeekInfo> weeks;
  final int weekNumber;
  final String semester;
  final List<ScheduleItem> courses;
}

/// Fetches HZCU timetable data from the real `my.hzcu.edu.cn` portal APIs:
/// - `GET /ydmh/api/listJcKcb` (bell periods)
/// - `GET /ydmh/api/listZcKcb` (teaching weeks & active semester)
/// - `GET /ydmh/api/listXskcKcb?zc=<week>&xq=<semester>` (student courses)
class PortalTimetableClient {
  const PortalTimetableClient(this._portalClient);

  final MyHzcuPortalClient _portalClient;

  static const periodsPath = '/ydmh/api/listJcKcb';
  static const weeksPath = '/ydmh/api/listZcKcb';
  static const coursesPath = '/ydmh/api/listXskcKcb';

  Future<PortalTimetableSyncResult> fetchWeek({
    required String token,
    int? targetWeek,
    String? targetSemester,
    DateTime? now,
  }) async {
    final referenceNow = now ?? DateTime.now();

    final periodsResp = await _portalClient.getWithToken(
      token: token,
      pathOrUrl: periodsPath,
    );
    _checkAuthStatus(periodsResp.statusCode, periodsResp.body);
    final parsedPeriods = parsePeriods(periodsResp.body);
    final periods = parsedPeriods.isNotEmpty
        ? parsedPeriods
        : defaultHzcuBellPeriods;

    final weeksResp = await _portalClient.getWithToken(
      token: token,
      pathOrUrl: weeksPath,
    );
    _checkAuthStatus(weeksResp.statusCode, weeksResp.body);
    final weeks = parseWeeks(weeksResp.body, fallbackNow: referenceNow);

    final activeWeekInfo = weeks.cast<TeachingWeekInfo?>().firstWhere(
      (w) => w!.isCurrent,
      orElse: () => weeks.isNotEmpty ? weeks.first : null,
    );

    final weekNumber = targetWeek ?? activeWeekInfo?.weekNumber ?? 1;
    final semester =
        targetSemester ??
        activeWeekInfo?.semester ??
        _inferSemester(referenceNow);

    final selectedWeekInfo = weeks.cast<TeachingWeekInfo?>().firstWhere(
      (w) => w!.weekNumber == weekNumber,
      orElse: () => null,
    );
    final weekMonday =
        selectedWeekInfo?.mondayDate ?? mondayOfWeek(referenceNow);

    final queryUri = Uri(
      path: coursesPath,
      queryParameters: {'zc': '$weekNumber', 'xq': semester},
    );
    final coursesResp = await _portalClient.getWithToken(
      token: token,
      pathOrUrl: queryUri.toString(),
    );
    _checkAuthStatus(coursesResp.statusCode, coursesResp.body);

    final courses = parseCourses(
      coursesResp.body,
      weekMonday: weekMonday,
      weekNumber: weekNumber,
      periods: periods,
    );

    return PortalTimetableSyncResult(
      periods: periods,
      weeks: weeks,
      weekNumber: weekNumber,
      semester: semester,
      courses: courses,
    );
  }

  static void _checkAuthStatus(int statusCode, String body) {
    if (statusCode == 401) {
      throw const CasSessionExpiredException('门户会话已失效');
    }
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map && '${decoded['code'] ?? ''}' == '401') {
        throw const CasSessionExpiredException('门户会话已失效');
      }
    } on CasSessionExpiredException {
      rethrow;
    } catch (_) {}
  }

  /// Parses `/ydmh/api/listJcKcb` payload into sorted [BellPeriod] items.
  static List<BellPeriod> parsePeriods(String body) {
    final rows = _extractList(body);
    final result = <BellPeriod>[];
    for (var i = 0; i < rows.length; i++) {
      final map = rows[i];
      final idx =
          _firstInt(map, const ['jc', 'jcdm', 'xh', 'sort', 'id', 'index']) ??
          (i + 1);
      final startText = _firstString(map, const [
        'kssj',
        'qssj',
        'startTime',
        'start_time',
        'ks',
      ]);
      final endText = _firstString(map, const [
        'jssj',
        'zzsj',
        'endTime',
        'end_time',
        'js',
      ]);
      var startMin = _parseMinuteOfDay(startText);
      var endMin = _parseMinuteOfDay(endText);
      if (startMin == null || endMin == null) {
        final combined = _firstString(map, const ['sj', 'time', 'jcsj']);
        if (combined != null && combined.contains('-')) {
          final parts = combined.split('-');
          startMin ??= _parseMinuteOfDay(parts.first);
          endMin ??= _parseMinuteOfDay(parts.last);
        }
      }
      if (startMin != null && endMin != null && endMin > startMin) {
        result.add(
          BellPeriod(index: idx, startMinute: startMin, endMinute: endMin),
        );
      }
    }
    result.sort((a, b) => a.index.compareTo(b.index));
    return result;
  }

  /// Parses `/ydmh/api/listZcKcb` payload into [TeachingWeekInfo] entries.
  static List<TeachingWeekInfo> parseWeeks(
    String body, {
    required DateTime fallbackNow,
  }) {
    final rows = _extractList(body);
    final result = <TeachingWeekInfo>[];
    final today = DateTime(
      fallbackNow.year,
      fallbackNow.month,
      fallbackNow.day,
    );

    for (var i = 0; i < rows.length; i++) {
      final map = rows[i];
      final weekNum =
          _firstInt(map, const [
            'djz',
            'zc',
            'zcdm',
            'week',
            'weekNum',
            'xh',
          ]) ??
          _extractDigits(_firstString(map, const ['zcmc', 'mc', 'name'])) ??
          (i + 1);
      final semester = _firstString(map, const [
        'xqmc',
        'xnxqmc',
        'xnxq',
        'xq',
        'xqm',
        'semester',
      ]);
      final startDateRaw = _firstString(map, const [
        'kssj',
        'ksrq',
        'qsrq',
        'startDate',
        'start_date',
        'rq',
      ]);
      final endDateRaw = _firstString(map, const [
        'jssj',
        'jsrq',
        'endDate',
        'end_date',
      ]);
      final startDate = _parseDate(startDateRaw);
      final endDate = _parseDate(endDateRaw);
      final explicitCurrent = _parseBool(
        map['dqzc'] ??
            map['isCurrent'] ??
            map['is_current'] ??
            map['sfddz'] ??
            map['sfdqz'] ??
            map['current'],
      );
      final dateContainsToday =
          startDate != null &&
          endDate != null &&
          !today.isBefore(startDate) &&
          !today.isAfter(endDate);

      final monday = startDate != null
          ? mondayOfWeek(startDate)
          : mondayOfWeek(today);

      result.add(
        TeachingWeekInfo(
          weekNumber: weekNum,
          mondayDate: monday,
          semester: semester,
          isCurrent: explicitCurrent || dateContainsToday,
        ),
      );
    }

    result.sort((a, b) => a.weekNumber.compareTo(b.weekNumber));
    return result;
  }

  /// Parses `/ydmh/api/listXskcKcb` payload into [ScheduleItem] courses.
  static List<ScheduleItem> parseCourses(
    String body, {
    required DateTime weekMonday,
    required int weekNumber,
    required List<BellPeriod> periods,
  }) {
    final rows = _extractList(body);
    final result = <ScheduleItem>[];
    final effectivePeriods = periods.isNotEmpty
        ? periods
        : defaultHzcuBellPeriods;

    for (var i = 0; i < rows.length; i++) {
      final map = rows[i];
      final title = _firstString(map, const [
        'kcmc',
        'kc',
        'courseName',
        'course_name',
        'name',
        'title',
        'str6',
      ]);
      if (title == null || title.isEmpty) {
        continue;
      }

      final dsz = _firstString(map, const ['dsz']);
      if (dsz != null && !_matchesWeekInDsz(dsz, weekNumber)) {
        continue;
      }

      final location =
          _firstString(map, const [
            'skjs',
            'jxcdmc',
            'cdmc',
            'jsmc',
            'skdd',
            'dd',
            'classroom',
            'location',
            'room',
            'str7',
          ]) ??
          '';

      final teacher = _firstString(map, const [
        'rkls',
        'jsxm',
        'xm',
        'rkjs',
        'js',
        'teacher',
        'teacherName',
      ]);

      final explicitDate = _parseDate(
        _firstString(map, const ['rq', 'skrq', 'date', 'str5']),
      );
      final weekday =
          _parseWeekday(
            map['xqj'] ??
                map['skxq'] ??
                map['zj'] ??
                map['weekday'] ??
                map['dayOfWeek'] ??
                map['xqjmc'],
          ) ??
          explicitDate?.weekday;
      if (weekday == null || weekday < 1 || weekday > 7) {
        continue;
      }

      final date =
          explicitDate ??
          DateTime(
            weekMonday.year,
            weekMonday.month,
            weekMonday.day,
          ).add(Duration(days: weekday - 1));

      final (startMin, endMin) = _resolveCourseTime(map, effectivePeriods);
      if (startMin == null) {
        continue;
      }

      final notes =
          _firstString(map, const ['bz', 'zcd', 'skzc', 'remark', 'notes']) ??
          _extractWeekSummaryFromDsz(dsz) ??
          '';

      final id =
          'portal_w${weekNumber}_${formatIsoDate(date)}_${startMin}_${title.hashCode.abs()}_$i';

      result.add(
        ScheduleItem(
          id: id,
          title: title,
          type: ScheduleType.course,
          date: date,
          startMinute: startMin,
          endMinute: endMin,
          location: location,
          notes: notes,
          teacher: teacher,
          customAttributes: {
            if (teacher != null && teacher.isNotEmpty) '教师': teacher,
          },
          source: ScheduleSource.portalCourse,
          colorIndex: title.hashCode.abs() % scheduleVividPalette.length,
        ),
      );
    }

    return result;
  }

  static (int?, int?) _resolveCourseTime(
    Map<String, Object?> map,
    List<BellPeriod> periods,
  ) {
    // 1) Explicit HH:mm start/end times if present.
    final explicitStart = _parseMinuteOfDay(
      _firstString(map, const ['kssj', 'startTime', 'start_time']),
    );
    final explicitEnd = _parseMinuteOfDay(
      _firstString(map, const ['jssj', 'endTime', 'end_time']),
    );
    if (explicitStart != null) {
      return (explicitStart, explicitEnd);
    }

    // 2) Explicit start/end period numbers (`ksjc`/`jsjc`, `jcs`/`jce`, etc.).
    var startPeriod = _firstInt(map, const [
      'ksjc',
      'qsjc',
      'startSection',
      'startJc',
      'jcks',
      'jc1',
    ]);
    var endPeriod = _firstInt(map, const [
      'jsjc',
      'zzjc',
      'endSection',
      'endJc',
      'jcjs',
      'jc2',
    ]);

    // 3) Combined period range string like `"1-2"`, `"3,4"`, `"第6-7节"`.
    if (startPeriod == null) {
      final rangeStr = _firstString(map, const [
        'jcs',
        'jc',
        'jcd',
        'skjc',
        'section',
        'sections',
      ]);
      if (rangeStr != null) {
        final nums = RegExp(r'\d+')
            .allMatches(rangeStr)
            .map((m) => int.tryParse(m.group(0)!))
            .whereType<int>()
            .toList();
        if (nums.isNotEmpty) {
          startPeriod = nums.first;
          endPeriod = nums.length >= 2 ? nums.last : nums.first;
        }
      }
    }

    if (startPeriod == null) {
      return (null, null);
    }

    // Optional span length (`jcd` / `cd` / `span` when only startPeriod is given).
    final span = _firstInt(map, const ['jcd', 'cd', 'span', 'jcsj']);
    endPeriod ??= (span != null && span > 0)
        ? startPeriod + span - 1
        : startPeriod;

    final startInfo = _periodByIndex(periods, startPeriod);
    final endInfo = _periodByIndex(periods, endPeriod);
    if (startInfo == null) {
      return (null, null);
    }
    return (startInfo.startMinute, endInfo?.endMinute ?? startInfo.endMinute);
  }

  static BellPeriod? _periodByIndex(List<BellPeriod> periods, int index) {
    for (final p in periods) {
      if (p.index == index) {
        return p;
      }
    }
    if (index >= 1 && index <= periods.length) {
      return periods[index - 1];
    }
    return null;
  }

  static List<Map<String, Object?>> _extractList(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((e) => Map<String, Object?>.from(e))
            .toList();
      }
      if (decoded is Map) {
        final data = decoded['data'];
        if (data is List) {
          return data
              .whereType<Map>()
              .map((e) => Map<String, Object?>.from(e))
              .toList();
        }
        if (data is Map) {
          for (final key in const ['list', 'rows', 'records', 'items', 'kcb']) {
            final nested = data[key];
            if (nested is List) {
              return nested
                  .whereType<Map>()
                  .map((e) => Map<String, Object?>.from(e))
                  .toList();
            }
          }
        }
      }
    } catch (_) {}
    return const [];
  }

  static String? _firstString(Map<String, Object?> map, List<String> keys) {
    for (final key in keys) {
      final value = map[key];
      if (value is String) {
        final trimmed = value.trim();
        if (trimmed.isNotEmpty) {
          return trimmed;
        }
      } else if (value is int) {
        return '$value';
      }
    }
    return null;
  }

  static int? _firstInt(Map<String, Object?> map, List<String> keys) {
    for (final key in keys) {
      final value = map[key];
      if (value is int) {
        return value;
      }
      if (value is num) {
        return value.toInt();
      }
      if (value is String) {
        final parsed = int.tryParse(value.trim());
        if (parsed != null) {
          return parsed;
        }
      }
    }
    return null;
  }

  static int? _extractDigits(String? value) {
    if (value == null) {
      return null;
    }
    final match = RegExp(r'\d+').firstMatch(value);
    return match == null ? null : int.tryParse(match.group(0)!);
  }

  static int? _parseMinuteOfDay(String? raw) {
    if (raw == null || raw.isEmpty) {
      return null;
    }
    final match = RegExp(r'(\d{1,2}):(\d{2})').firstMatch(raw);
    if (match == null) {
      return null;
    }
    final h = int.tryParse(match.group(1)!);
    final m = int.tryParse(match.group(2)!);
    if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) {
      return null;
    }
    return h * 60 + m;
  }

  static DateTime? _parseDate(String? raw) {
    if (raw == null || raw.isEmpty) {
      return null;
    }
    final match = RegExp(r'(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})')
        .firstMatch(raw);
    if (match == null) {
      return null;
    }
    final y = int.tryParse(match.group(1)!);
    final m = int.tryParse(match.group(2)!);
    final d = int.tryParse(match.group(3)!);
    if (y == null || m == null || d == null) {
      return null;
    }
    return DateTime(y, m, d);
  }

  static int? _parseWeekday(Object? raw) {
    if (raw is int && raw >= 1 && raw <= 7) {
      return raw;
    }
    if (raw is String) {
      final trimmed = raw.trim();
      final asInt = int.tryParse(trimmed);
      if (asInt != null && asInt >= 1 && asInt <= 7) {
        return asInt;
      }
      const mapping = {
        '一': 1,
        '二': 2,
        '三': 3,
        '四': 4,
        '五': 5,
        '六': 6,
        '日': 7,
        '天': 7,
      };
      for (final entry in mapping.entries) {
        if (trimmed.contains(entry.key)) {
          return entry.value;
        }
      }
    }
    return null;
  }

  static bool _parseBool(Object? raw) {
    if (raw is bool) {
      return raw;
    }
    if (raw is num) {
      return raw == 1;
    }
    if (raw is String) {
      final lower = raw.trim().toLowerCase();
      return lower == 'true' || lower == '1' || lower == 'yes' || lower == 'y';
    }
    return false;
  }

  /// Checks whether [weekNumber] is active according to the `{第10-11周,16-17周|...}`
  /// segment embedded in `listXskcKcb`'s `dsz` field.
  static bool _matchesWeekInDsz(String dsz, int weekNumber) {
    final braceMatch = RegExp(r'\{([^}]+)\}').firstMatch(dsz);
    if (braceMatch == null) {
      return true;
    }
    final spec = braceMatch.group(1)!.split('|').first;
    final segments = spec.split(RegExp(r'[,，、]'));
    var parsedAny = false;

    for (final rawSeg in segments) {
      final seg = rawSeg.trim();
      if (seg.isEmpty) {
        continue;
      }
      final isOddOnly = seg.contains('单');
      final isEvenOnly = seg.contains('双');

      final rangeMatch = RegExp(r'(\d+)\s*[-~至]\s*(\d+)').firstMatch(seg);
      if (rangeMatch != null) {
        parsedAny = true;
        final start = int.parse(rangeMatch.group(1)!);
        final end = int.parse(rangeMatch.group(2)!);
        if (weekNumber >= start && weekNumber <= end) {
          if (isOddOnly && weekNumber.isEven) {
            continue;
          }
          if (isEvenOnly && weekNumber.isOdd) {
            continue;
          }
          return true;
        }
        continue;
      }

      final singleMatch = RegExp(r'(\d+)').firstMatch(seg);
      if (singleMatch != null) {
        parsedAny = true;
        final week = int.parse(singleMatch.group(1)!);
        if (week == weekNumber) {
          return true;
        }
      }
    }

    return !parsedAny;
  }

  static String? _extractWeekSummaryFromDsz(String? dsz) {
    if (dsz == null) {
      return null;
    }
    final match = RegExp(r'\{([^}]+)\}').firstMatch(dsz);
    return match?.group(1)?.trim();
  }

  static String _inferSemester(DateTime date) {
    if (date.month >= 8) {
      return '${date.year}-${date.year + 1}学年第1学期';
    }
    if (date.month == 1) {
      return '${date.year - 1}-${date.year}学年第1学期';
    }
    return '${date.year - 1}-${date.year}学年第2学期';
  }
}
