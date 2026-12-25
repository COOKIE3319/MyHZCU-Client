import '../../features/schedule/schedule_models.dart';

/// Helpers for HZCU ZFSoft 教务系统 (`ijw.hzcu.edu.cn`) academic year & term codes.
class JwAcademicTerm {
  const JwAcademicTerm({required this.year, required this.term});

  /// Starting calendar year (e.g. `2026` for `2026-2027`), or `0` for all years.
  final int year;

  /// `0` = all terms, `1` = first term (`xqm=3`), `2` = second term (`xqm=12`).
  final int term;

  String get xnm => year == 0 ? '' : '$year';

  String get xqm => switch (term) {
    1 => '3',
    2 => '12',
    _ => '',
  };

  String get displayLabel {
    if (year == 0) {
      return '全部学年';
    }
    final termStr = switch (term) {
      1 => ' 第1学期',
      2 => ' 第2学期',
      _ => ' 全学年',
    };
    return '$year-${year + 1}$termStr';
  }

  /// Shifts forward/backward by [delta] semesters (`+1` or `-1`).
  JwAcademicTerm shift(int delta, {DateTime? now}) {
    final fallback = defaultForDate(now ?? DateTime.now());
    var y = year == 0 ? fallback.year : year;
    var t = term == 0 ? fallback.term : term;
    final total = y * 2 + (t - 1) + delta;
    final nextYear = total ~/ 2;
    final nextTerm = (total % 2) + 1;
    return JwAcademicTerm(year: nextYear.clamp(2020, 2035), term: nextTerm);
  }

  static int termFromCode(String? code) {
    return switch (code?.trim()) {
      '3' || '1' => 1,
      '12' || '2' => 2,
      _ => 0,
    };
  }

  static JwAcademicTerm defaultForDate(DateTime date) {
    if (date.month >= 8) {
      return JwAcademicTerm(year: date.year, term: 1);
    }
    if (date.month == 1) {
      return JwAcademicTerm(year: date.year - 1, term: 1);
    }
    return JwAcademicTerm(year: date.year - 1, term: 2);
  }

  /// Default target term for course selection when the selection page does not
  /// expose an explicit term (e.g. between selection rounds).
  ///
  /// During mid/late semester (May–Jul, Nov–Jan) students select courses for
  /// the upcoming term; early in a semester (Feb–Apr, Aug–Oct) add/drop targets
  /// the current term.
  static JwAcademicTerm defaultSelectionForDate(DateTime date) {
    final current = defaultForDate(date);
    if (date.month == 1 ||
        date.month >= 11 ||
        (date.month >= 5 && date.month <= 7)) {
      return current.shift(1, now: date);
    }
    return current;
  }

  /// Parses semester labels such as `"2026-2027学年第1学期"` or `"2026-2027-1"`.
  static JwAcademicTerm? tryParseSemesterLabel(String? label) {
    if (label == null || label.trim().isEmpty) {
      return null;
    }
    final m = RegExp(r'(\d{4})[-—]\d{4}(?:学年第?|-)([12])')
        .firstMatch(label.trim());
    if (m == null) {
      return null;
    }
    final y = int.tryParse(m.group(1)!);
    final t = int.tryParse(m.group(2)!);
    if (y == null || t == null) {
      return null;
    }
    return JwAcademicTerm(year: y, term: t);
  }

  static List<int> yearOptions(DateTime now) {
    final base = defaultForDate(now).year;
    return [0, base + 1, base, base - 1, base - 2, base - 3, base - 4];
  }
}

/// One exam arrangement returned by `kwgl/kscx_cxXsksxxIndex.html`.
class JwExamItem {
  const JwExamItem({
    required this.courseId,
    required this.title,
    required this.timeRaw,
    required this.location,
    required this.campus,
    required this.seatNumber,
    required this.examName,
    required this.examMode,
    required this.teacherDisplay,
    required this.className,
    required this.college,
    required this.credit,
    required this.remark,
    required this.year,
    required this.term,
    this.date,
    this.startMinute,
    this.endMinute,
  });

  final String courseId;
  final String title;
  final String timeRaw;
  final String location;
  final String campus;
  final String seatNumber;
  final String examName;
  final String examMode;
  final String teacherDisplay;
  final String className;
  final String college;
  final String credit;
  final String remark;
  final int year;
  final int term;
  final DateTime? date;
  final int? startMinute;
  final int? endMinute;

  String get displayPlace {
    final base = location.isNotEmpty ? location : campus;
    if (seatNumber.isNotEmpty) {
      return base.isNotEmpty ? '$base · $seatNumber号座' : '$seatNumber号座';
    }
    return base;
  }

  /// Converts this exam into a [ScheduleItem] so it renders on the timetable
  /// and Home Schedule Card with the `[考]` badge.
  ScheduleItem? toScheduleItem() {
    if (date == null || startMinute == null) {
      return null;
    }
    final attrs = <String, String>{
      if (seatNumber.isNotEmpty) '座号': seatNumber,
      if (examMode.isNotEmpty) '方式': examMode,
      if (examName.isNotEmpty) '批次': examName,
      if (teacherDisplay.isNotEmpty) '教师': teacherDisplay,
    };
    final noteParts = <String>[
      if (examName.isNotEmpty) examName,
      if (remark.isNotEmpty) remark,
    ];
    final safeId = courseId.isNotEmpty ? courseId : '${title.hashCode.abs()}';
    return ScheduleItem(
      id: 'jw_exam_${safeId}_${formatIsoDate(date!)}_$startMinute',
      title: title,
      type: ScheduleType.exam,
      date: date!,
      startMinute: startMinute!,
      endMinute: endMinute,
      location: displayPlace,
      notes: noteParts.join(' · '),
      teacher: teacherDisplay.isNotEmpty ? teacherDisplay : null,
      customAttributes: attrs,
      source: ScheduleSource.jwExam,
    );
  }

  static JwExamItem? tryFromApi(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final map = Map<String, Object?>.from(raw);
    final title = _str(map['kcmc']);
    if (title.isEmpty) {
      return null;
    }
    final timeRaw = _str(map['kssj']);
    final parsed = parseExamTime(timeRaw);
    return JwExamItem(
      courseId: _str(map['kch']),
      title: title,
      timeRaw: timeRaw,
      location: _str(map['cdmc']),
      campus: _str(map['cdxqmc']),
      seatNumber: _str(map['zwh']),
      examName: _str(map['ksmc']),
      examMode: _str(map['ksfs']),
      teacherDisplay: formatJwTeachers(_str(map['jsxx'])),
      className: _str(map['jxbmc']),
      college: _str(map['kkxy']),
      credit: _formatFloat(_str(map['xf'])),
      remark: _str(map['bz1']),
      year: int.tryParse(_str(map['xnm'])) ?? 0,
      term: JwAcademicTerm.termFromCode(_str(map['xqmmc'])),
      date: parsed?.date,
      startMinute: parsed?.startMinute,
      endMinute: parsed?.endMinute,
    );
  }

  /// Parses ZFSoft exam time strings like `"2027-01-18(14:00-16:00)"`.
  static ({DateTime date, int startMinute, int? endMinute})? parseExamTime(
    String raw,
  ) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return null;
    }
    final m = RegExp(
      r'(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})\s*[（(]?\s*(\d{1,2}):(\d{2})(?:\s*[-~～]\s*(\d{1,2}):(\d{2}))?',
    ).firstMatch(trimmed);
    if (m == null) {
      return null;
    }
    final y = int.tryParse(m.group(1)!);
    final mo = int.tryParse(m.group(2)!);
    final d = int.tryParse(m.group(3)!);
    final sh = int.tryParse(m.group(4)!);
    final sm = int.tryParse(m.group(5)!);
    if (y == null || mo == null || d == null || sh == null || sm == null) {
      return null;
    }
    final startMin = (sh * 60 + sm).clamp(0, 24 * 60 - 1);
    int? endMin;
    if (m.group(6) != null && m.group(7) != null) {
      final eh = int.tryParse(m.group(6)!);
      final em = int.tryParse(m.group(7)!);
      if (eh != null && em != null) {
        final candidate = (eh * 60 + em).clamp(0, 24 * 60);
        if (candidate > startMin) {
          endMin = candidate;
        }
      }
    }
    return (date: DateTime(y, mo, d), startMinute: startMin, endMinute: endMin);
  }
}

/// One course grade entry returned by `cjcx/cjcx_cxXsgrcj.html`.
class JwGradeItem {
  const JwGradeItem({
    required this.courseId,
    required this.title,
    required this.teacher,
    required this.className,
    required this.credit,
    required this.creditValue,
    required this.category,
    required this.nature,
    required this.grade,
    required this.gradePoint,
    required this.gradePointValue,
    required this.gradeNature,
    required this.college,
    required this.mark,
    required this.year,
    required this.term,
    required this.jxbId,
    this.numericScore,
  });

  final String courseId;
  final String title;
  final String teacher;
  final String className;
  final String credit;
  final double creditValue;
  final String category;
  final String nature;
  final String grade;
  final String gradePoint;
  final double? gradePointValue;
  final String gradeNature;
  final String college;
  final String mark;
  final int year;
  final int term;
  final String jxbId;
  final double? numericScore;

  bool get isFailed {
    if (numericScore != null) {
      return numericScore! < 60;
    }
    return grade == '不及格' || grade == '不合格' || grade == 'F' || grade == '无效';
  }

  bool get isExcellent {
    if (numericScore != null) {
      return numericScore! >= 90;
    }
    return grade == '优秀' || grade == 'A' || grade == 'A+';
  }

  String get termLabel => year > 0 ? '$year-${year + 1} 第$term学期' : '';

  static JwGradeItem? tryFromApi(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final map = Map<String, Object?>.from(raw);
    final title = _str(map['kcmc']);
    if (title.isEmpty) {
      return null;
    }
    final creditRaw = _str(map['xf']);
    final creditVal = double.tryParse(creditRaw) ?? 0.0;
    final gradeRaw = _str(map['cj']);
    final gpaRaw = _str(map['jd']);
    final gpaVal = double.tryParse(gpaRaw);
    return JwGradeItem(
      courseId: _str(map['kch_id']),
      title: title,
      teacher: _str(map['jsxm']),
      className: _str(map['jxbmc']),
      credit: _formatFloat(creditRaw),
      creditValue: creditVal,
      category: _str(map['kclbmc']),
      nature: _str(map['kcxzmc']),
      grade: gradeRaw,
      gradePoint: gpaVal != null ? gpaVal.toStringAsFixed(2) : gpaRaw,
      gradePointValue: gpaVal,
      gradeNature: _str(map['ksxz']),
      college: _str(map['kkbmmc']),
      mark: _str(map['kcbj']),
      year: int.tryParse(_str(map['xnm'])) ?? 0,
      term: JwAcademicTerm.termFromCode(_str(map['xqmmc'])),
      jxbId: _str(map['jxb_id']),
      numericScore: double.tryParse(gradeRaw),
    );
  }
}

/// Summary statistics calculated over a list of [JwGradeItem]s.
class JwGradeSummary {
  const JwGradeSummary({
    required this.courseCount,
    required this.totalCredits,
    required this.weightedGpa,
    required this.weightedScore,
  });

  final int courseCount;
  final double totalCredits;
  final double? weightedGpa;
  final double? weightedScore;

  factory JwGradeSummary.fromGrades(List<JwGradeItem> items) {
    var credits = 0.0;
    var gpaCreditSum = 0.0;
    var gpaWeightSum = 0.0;
    var scoreCreditSum = 0.0;
    var scoreWeightSum = 0.0;

    for (final item in items) {
      credits += item.creditValue;
      if (item.creditValue > 0 && item.gradePointValue != null) {
        gpaWeightSum += item.creditValue * item.gradePointValue!;
        gpaCreditSum += item.creditValue;
      }
      if (item.creditValue > 0 && item.numericScore != null) {
        scoreWeightSum += item.creditValue * item.numericScore!;
        scoreCreditSum += item.creditValue;
      }
    }

    return JwGradeSummary(
      courseCount: items.length,
      totalCredits: credits,
      weightedGpa: gpaCreditSum > 0 ? gpaWeightSum / gpaCreditSum : null,
      weightedScore: scoreCreditSum > 0
          ? scoreWeightSum / scoreCreditSum
          : null,
    );
  }
}

/// One score sub-component row parsed from `cjcx/cjcx_cxCjxqGjh.html`.
class JwGradeBreakdownRow {
  const JwGradeBreakdownRow({
    required this.name,
    required this.ratio,
    required this.score,
  });

  final String name;
  final String ratio;
  final String score;
}

/// One selectable block tab on `xsxk/zzxkyzb_cxZzxkYzbIndex.html`.
class JwSelectionBlock {
  const JwSelectionBlock({
    required this.code,
    required this.label,
    required this.xkkzId,
    this.njdmId = '',
    this.zyhId = '',
    this.xkkzXh = '',
  });

  final String code;
  final String label;
  final String xkkzId;
  final String njdmId;
  final String zyhId;
  final String xkkzXh;
}

/// Result of loading `xsxk/zzxkyzb_cxZzxkYzbIndex.html`.
class JwSelectionIndex {
  const JwSelectionIndex({
    required this.year,
    required this.term,
    required this.round,
    required this.headData,
    required this.blocks,
    this.closedNotice,
    this.hasExplicitTerm = false,
  });

  final int year;
  final int term;
  final String round;
  final Map<String, String> headData;
  final List<JwSelectionBlock> blocks;
  final String? closedNotice;
  final bool hasExplicitTerm;

  bool get isOpen =>
      blocks.isNotEmpty && (closedNotice == null || closedNotice!.isEmpty);
}

/// Filter criteria matching `SelectionFilters.vue` and `zfn_api.selection_filter_data`.
class JwSelectionFilters {
  const JwSelectionFilters({
    this.keyword = '',
    this.weekdays = const [],
    this.sessions = const [],
    this.hasCapacity = '',
    this.retake = '',
    this.timeConflict = '',
    this.courseNature = '',
    this.courseGroup = '',
  });

  final String keyword;
  final List<int> weekdays;
  final List<int> sessions;

  /// `'1'` (有), `'0'` (无), or `''` (全部).
  final String hasCapacity;

  /// `'1'` (是), `'0'` (否), or `''` (全部).
  final String retake;

  /// `'1'` (是), `'0'` (否), or `''` (全部).
  final String timeConflict;

  /// `'01'` 必修, `'02'` 限选, `'03'` 任选, `'04'` 公选, or `''`.
  final String courseNature;

  /// General course attribution code (e.g. `'a'` 计算机类) or `''`.
  final String courseGroup;

  bool get isEmpty =>
      keyword.trim().isEmpty &&
      weekdays.isEmpty &&
      sessions.isEmpty &&
      hasCapacity.isEmpty &&
      retake.isEmpty &&
      timeConflict.isEmpty &&
      courseNature.isEmpty &&
      courseGroup.isEmpty;

  JwSelectionFilters copyWith({
    String? keyword,
    List<int>? weekdays,
    List<int>? sessions,
    String? hasCapacity,
    String? retake,
    String? timeConflict,
    String? courseNature,
    String? courseGroup,
  }) {
    return JwSelectionFilters(
      keyword: keyword ?? this.keyword,
      weekdays: weekdays ?? this.weekdays,
      sessions: sessions ?? this.sessions,
      hasCapacity: hasCapacity ?? this.hasCapacity,
      retake: retake ?? this.retake,
      timeConflict: timeConflict ?? this.timeConflict,
      courseNature: courseNature ?? this.courseNature,
      courseGroup: courseGroup ?? this.courseGroup,
    );
  }

  Map<String, String> toFormFields() {
    final data = <String, String>{};
    final sortedDays = weekdays.where((d) => d >= 1 && d <= 7).toSet().toList()
      ..sort();
    for (var i = 0; i < sortedDays.length; i++) {
      data['sksj_list[$i]'] = '${sortedDays[i]}';
    }
    final sortedSessions =
        sessions.where((s) => s >= 1 && s <= 12).toSet().toList()..sort();
    for (var i = 0; i < sortedSessions.length; i++) {
      data['skjc_list[$i]'] = '${sortedSessions[i]}';
    }
    if (keyword.trim().isNotEmpty) {
      data['filter_list[0]'] = keyword.trim();
    }
    if (hasCapacity.isNotEmpty) {
      data['yl_list[0]'] = hasCapacity;
    }
    if (retake.isNotEmpty) {
      data['cxbj_list[0]'] = retake;
    }
    if (timeConflict.isNotEmpty) {
      data['sksjct_list[0]'] = timeConflict;
    }
    if (courseNature.isNotEmpty) {
      data['kcxzdm_list[0]'] = courseNature;
    }
    if (courseGroup.isNotEmpty) {
      data['kcgs_list[0]'] = courseGroup;
    }
    return data;
  }
}

/// One selectable teaching class returned by `get_block_courses`.
class JwSelectionCourse {
  const JwSelectionCourse({
    required this.year,
    required this.term,
    required this.termCode,
    required this.courseId,
    required this.classId,
    required this.doId,
    required this.title,
    required this.teacher,
    required this.credit,
    required this.kklxdm,
    required this.capacity,
    required this.selectedNumber,
    required this.place,
    required this.time,
    this.jxbzls = '1',
    this.xkkzId = '',
    this.xklc = '',
    this.rwlx = '1',
    this.cxbj = '0',
    this.courseGroup = '',
    this.courseGroupName = '其他',
    this.courseModuleName = '',
    this.category = '',
    this.nature = '',
    this.className = '',
    this.college = '',
    this.note = '',
  });

  final int year;
  final int term;
  final String termCode;
  final String courseId;
  final String classId;
  final String doId;
  final String title;
  final String teacher;
  final double credit;
  final String kklxdm;
  final int capacity;
  final int selectedNumber;
  final String place;
  final String time;
  final String jxbzls;
  final String xkkzId;
  final String xklc;
  final String rwlx;
  final String cxbj;
  final String courseGroup;
  final String courseGroupName;
  final String courseModuleName;
  final String category;
  final String nature;
  final String className;
  final String college;
  final String note;

  bool get isFull => capacity > 0 && selectedNumber >= capacity;

  static JwSelectionCourse fromMergedApi(
    Map<String, Object?> item, {
    required Map<String, String> headData,
    required String blockCode,
  }) {
    final xnm = int.tryParse(headData['xkxnm'] ?? '') ?? 0;
    final xqm = headData['xkxqm'] ?? '3';
    final rawTeacher = _str(item['jsxx']);
    final teacher = formatJwTeachers(rawTeacher).isNotEmpty
        ? formatJwTeachers(rawTeacher)
        : _str(item['jsxm']);
    return JwSelectionCourse(
      year: xnm,
      term: JwAcademicTerm.termFromCode(xqm),
      termCode: xqm,
      courseId: _firstNonEmpty([_str(item['kch_id']), _str(item['kch'])]),
      classId: _str(item['jxb_id']),
      doId: _str(item['do_jxb_id']),
      jxbzls: _firstNonEmpty([_str(item['jxbzls']), '1']),
      xkkzId: headData['xkkz_id'] ?? '',
      xklc: headData['xklc'] ?? '',
      rwlx: _firstNonEmpty([headData['rwlx'] ?? '', '1']),
      cxbj: _firstNonEmpty([_str(item['cxbj']), '0']),
      title: _str(item['kcmc']),
      teacher: teacher,
      credit: double.tryParse(_str(item['xf'])) ?? 0.0,
      kklxdm: blockCode,
      capacity:
          int.tryParse(
            _firstNonEmpty([_str(item['jxbrl']), _str(item['jxbrs'])]),
          ) ??
          0,
      selectedNumber: int.tryParse(_str(item['yxzrs'])) ?? 0,
      place: cleanJwPlace(_str(item['jxdd'])),
      time: cleanJwCourseTime(_str(item['sksj'])),
      courseGroup: _firstNonEmpty([
        _str(item['kcgsdm']),
        _str(item['kcgs_id']),
        _str(item['kcgs']),
      ]),
      courseGroupName: _firstNonEmpty([_str(item['kcgsmc']), '其他']),
      courseModuleName: _str(item['kzmc']),
      category: _firstNonEmpty([_str(item['kcgsmc']), _str(item['kcgs'])]),
      nature: _str(item['kcxzmc']),
      className: _str(item['jxbmc']),
      college: _str(item['kkxymc']),
      note: _str(item['xkbz']),
    );
  }
}

/// Paginated response from `fetchSelectionBlockCourses`.
class JwSelectionBlockPage {
  const JwSelectionBlockPage({
    required this.blockCode,
    required this.page,
    required this.pageSize,
    required this.hasMore,
    required this.courses,
  });

  final String blockCode;
  final int page;
  final int pageSize;
  final bool hasMore;
  final List<JwSelectionCourse> courses;
}

/// Already-selected course returned by `zzxkyzb_cxZzxkYzbChoosedDisplay.html`.
class JwSelectedCourse {
  const JwSelectedCourse({
    required this.courseId,
    required this.classId,
    required this.doId,
    required this.title,
    required this.teacher,
    required this.credit,
    required this.category,
    required this.capacity,
    required this.selectedNumber,
    required this.place,
    required this.time,
    required this.year,
    required this.term,
  });

  final String courseId;
  final String classId;
  final String doId;
  final String title;
  final String teacher;
  final double credit;
  final String category;
  final int capacity;
  final int selectedNumber;
  final String place;
  final String time;
  final int year;
  final int term;

  bool matchesTeachingClass(JwSelectionCourse candidate) {
    if (doId.isNotEmpty &&
        candidate.doId.isNotEmpty &&
        doId == candidate.doId) {
      return true;
    }
    if (courseId.isNotEmpty &&
        classId.isNotEmpty &&
        courseId == candidate.courseId &&
        classId == candidate.classId) {
      return true;
    }
    return false;
  }

  static JwSelectedCourse? tryFromApi(
    Object? raw, {
    required int year,
    required int term,
  }) {
    if (raw is! Map) {
      return null;
    }
    final map = Map<String, Object?>.from(raw);
    final title = _str(map['kcmc']);
    if (title.isEmpty) {
      return null;
    }
    final teacher = formatJwTeachers(_str(map['jsxx'])).isNotEmpty
        ? formatJwTeachers(_str(map['jsxx']))
        : _str(map['jsxm']);
    return JwSelectedCourse(
      courseId: _firstNonEmpty([_str(map['kch_id']), _str(map['kch'])]),
      classId: _str(map['jxb_id']),
      doId: _str(map['do_jxb_id']),
      title: title,
      teacher: teacher,
      credit:
          double.tryParse(
            _firstNonEmpty([_str(map['xf']), _str(map['jxbxf'])]),
          ) ??
          0.0,
      category: _str(map['kklxmc']),
      capacity: int.tryParse(_str(map['jxbrs'])) ?? 0,
      selectedNumber: int.tryParse(_str(map['yxzrs'])) ?? 0,
      place: cleanJwPlace(_str(map['jxdd'])),
      time: cleanJwCourseTime(_str(map['sksj'])),
      year: year,
      term: term,
    );
  }
}

/// One semester timetable entry used to render the 7x12 occupancy grid inside
/// the course selection drawer (matching `SelectionDrawer.vue`).
class JwOccupancyCourse {
  const JwOccupancyCourse({
    required this.courseId,
    required this.title,
    required this.teacher,
    required this.place,
    required this.weekday,
    required this.sessions,
    required this.weeks,
  });

  final String courseId;
  final String title;
  final String teacher;
  final String place;
  final int weekday;
  final List<int> sessions;
  final List<int> weeks;

  static JwOccupancyCourse? tryFromApi(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final map = Map<String, Object?>.from(raw);
    final title = _str(map['kcmc']);
    final weekday = int.tryParse(_str(map['xqj'])) ?? 0;
    if (title.isEmpty || weekday < 1 || weekday > 7) {
      return null;
    }
    return JwOccupancyCourse(
      courseId: _str(map['kch_id']),
      title: title,
      teacher: _str(map['xm']),
      place: _str(map['cdmc']),
      weekday: weekday,
      sessions: parseJwSessions(_str(map['jc'])),
      weeks: parseJwWeeks(_str(map['zcd'])),
    );
  }
}

const jwCourseNatureOptions = <(String code, String label)>[
  ('01', '必修'),
  ('02', '限选'),
  ('03', '任选'),
  ('04', '公选'),
];

const jwCourseGroupOptions = <(String code, String label)>[
  ('a', '计算机类'),
  ('n', '创新创业类'),
  ('c', '军事理论类'),
  ('b', '体育类'),
  ('w', '外语类'),
  ('f', '劳育类'),
  ('j', '人文科学类'),
  ('k', '社会科学类'),
  ('l', '自然科学类'),
  ('m', '工程技术类'),
  ('q', '医学科学类'),
  ('r', '艺术设计类'),
  ('d', '创业基础类'),
  ('e', '美育类'),
  ('g', '大学英语类'),
  ('h', '其他外语类'),
  ('i', '其他公选课'),
  ('o', '经典精读'),
  ('p', '英才精练'),
  ('s', '第二课堂'),
  ('t', '社会科学类(通识推荐)'),
  ('u', '自然科学类(通识推荐)'),
  ('v', '人文科学类(通识推荐)'),
];

/// Parses `"C23034/史麒豪;C11691/王波"` into `"史麒豪、王波"`.
String formatJwTeachers(String raw) {
  if (raw.trim().isEmpty) {
    return '';
  }
  final names = <String>[];
  for (final part in raw.split(';')) {
    final trimmed = part.trim();
    if (trimmed.isEmpty) {
      continue;
    }
    final segments = trimmed.split('/');
    if (segments.length >= 2) {
      final name = segments[1].trim();
      if (name.isNotEmpty && name != '--' && !names.contains(name)) {
        names.add(name);
      }
    } else if (!names.contains(trimmed)) {
      names.add(trimmed);
    }
  }
  return names.join('、');
}

String cleanJwPlace(String raw) {
  final cleaned = raw.replaceAll(
    RegExp(r'<br\s*/?>', caseSensitive: false),
    '、',
  );
  return cleaned.trim();
}

String cleanJwCourseTime(String raw) {
  return raw.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '、').trim();
}

List<int> parseJwSessions(String raw) {
  final nums = RegExp(r'\d+')
      .allMatches(raw)
      .map((m) => int.tryParse(m.group(0)!))
      .whereType<int>()
      .toList();
  if (nums.isEmpty) {
    return const [];
  }
  if (nums.length == 1) {
    return [nums.first];
  }
  final start = nums.first;
  final end = nums[1];
  if (end < start) {
    return [start];
  }
  return [for (var i = start; i <= end; i++) i];
}

List<int> parseJwWeeks(String raw) {
  final result = <int>{};
  for (final part in raw.split(',')) {
    final trimmed = part.trim();
    if (trimmed.isEmpty) {
      continue;
    }
    final nums = RegExp(r'\d+')
        .allMatches(trimmed)
        .map((m) => int.tryParse(m.group(0)!))
        .whereType<int>()
        .toList();
    if (nums.isEmpty) {
      continue;
    }
    if (trimmed.contains('-') && nums.length >= 2) {
      final oddOnly = trimmed.contains('单');
      final evenOnly = trimmed.contains('双');
      for (var w = nums[0]; w <= nums[1]; w++) {
        if (oddOnly && w.isEven) {
          continue;
        }
        if (evenOnly && w.isOdd) {
          continue;
        }
        result.add(w);
      }
    } else {
      result.add(nums.first);
    }
  }
  final list = result.toList()..sort();
  return list;
}

String _str(Object? value) {
  if (value is String) {
    return value.trim();
  }
  if (value != null) {
    return '$value'.trim();
  }
  return '';
}

String _firstNonEmpty(List<String> values) {
  for (final v in values) {
    if (v.isNotEmpty) {
      return v;
    }
  }
  return '';
}

String _formatFloat(String raw) {
  if (raw.isEmpty || raw == '无') {
    return '0.0';
  }
  final parsed = double.tryParse(raw);
  if (parsed == null) {
    return raw;
  }
  return parsed.toStringAsFixed(1);
}
