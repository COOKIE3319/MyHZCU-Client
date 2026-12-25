import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/auth/cas_controller.dart';
import '../../core/auth/cas_models.dart';
import '../../core/auth/portal_client.dart';
import '../../core/debug/debug_store.dart';
import '../../core/jw/jw_models.dart';
import '../../core/jw/jw_session_controller.dart';
import 'schedule_models.dart';
import 'schedule_widget_sync.dart';
import 'timetable_portal_client.dart';

const _scheduleItemsKey = 'schedule.items';
const _scheduleAppearanceKey = 'schedule.appearance';
const _scheduleCustomTypesKey = 'schedule.custom_types';
const _schedulePeriodsKey = 'schedule.periods';
const _scheduleWeeksKey = 'schedule.weeks';

const schedulePreferenceKeys = {
  _scheduleItemsKey,
  _scheduleAppearanceKey,
  _scheduleCustomTypesKey,
  _schedulePeriodsKey,
  _scheduleWeeksKey,
};

final scheduleProvider = NotifierProvider<ScheduleController, ScheduleState>(
  ScheduleController.new,
);

class ScheduleState {
  ScheduleState({
    required this.items,
    required this.periods,
    required this.weeks,
    required this.selectedWeekMonday,
    required this.selectedWeekNumber,
    required this.currentWeekNumber,
    required this.semester,
    required this.appearance,
    required this.customTypes,
    this.isSyncing = false,
    this.syncError,
  });

  final List<ScheduleItem> items;
  final List<BellPeriod> periods;
  final List<TeachingWeekInfo> weeks;
  final DateTime selectedWeekMonday;
  final int selectedWeekNumber;
  final int currentWeekNumber;
  final String semester;
  final ScheduleAppearance appearance;
  final List<String> customTypes;
  final bool isSyncing;
  final String? syncError;

  List<ScheduleItem> itemsForDate(DateTime date) {
    final matched = items.where((item) => item.isSameDay(date)).toList()
      ..sort((a, b) => a.startMinute.compareTo(b.startMinute));
    return matched;
  }

  HomeScheduleSummary homeSummary(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final nowMinutes = now.hour * 60 + now.minute;
    final todayRemaining = itemsForDate(today)
        .where((item) => item.effectiveEndMinute > nowMinutes)
        .toList();
    if (todayRemaining.isNotEmpty) {
      return HomeScheduleSummary(
        isTomorrow: false,
        date: today,
        items: todayRemaining,
      );
    }

    final tomorrow = today.add(const Duration(days: 1));
    final tomorrowItems = itemsForDate(tomorrow);
    if (tomorrowItems.isNotEmpty) {
      return HomeScheduleSummary(
        isTomorrow: true,
        date: tomorrow,
        items: tomorrowItems,
      );
    }

    return HomeScheduleSummary(isTomorrow: false, date: today, items: const []);
  }

  ScheduleState copyWith({
    List<ScheduleItem>? items,
    List<BellPeriod>? periods,
    List<TeachingWeekInfo>? weeks,
    DateTime? selectedWeekMonday,
    int? selectedWeekNumber,
    int? currentWeekNumber,
    String? semester,
    ScheduleAppearance? appearance,
    List<String>? customTypes,
    bool? isSyncing,
    String? syncError,
    bool clearSyncError = false,
  }) {
    return ScheduleState(
      items: items ?? this.items,
      periods: periods ?? this.periods,
      weeks: weeks ?? this.weeks,
      selectedWeekMonday: selectedWeekMonday ?? this.selectedWeekMonday,
      selectedWeekNumber: selectedWeekNumber ?? this.selectedWeekNumber,
      currentWeekNumber: currentWeekNumber ?? this.currentWeekNumber,
      semester: semester ?? this.semester,
      appearance: appearance ?? this.appearance,
      customTypes: customTypes ?? this.customTypes,
      isSyncing: isSyncing ?? this.isSyncing,
      syncError: clearSyncError ? null : (syncError ?? this.syncError),
    );
  }
}

class ScheduleController extends Notifier<ScheduleState> {
  bool _examsSyncedThisSession = false;

  bool get hasSyncedExamsThisSession => _examsSyncedThisSession;

  @override
  ScheduleState build() {
    final prefs = ref.watch(appearancePreferencesProvider);
    final now = DateTime.now();
    final items = _decodeItems(prefs?.getString(_scheduleItemsKey));
    final periods = _decodePeriods(prefs?.getString(_schedulePeriodsKey));
    final weeks = _decodeWeeks(prefs?.getString(_scheduleWeeksKey));
    final appearance = ScheduleAppearance.decodeOrDefault(
      prefs?.getString(_scheduleAppearanceKey),
    );
    final customTypes = _decodeStringList(
      prefs?.getString(_scheduleCustomTypesKey),
    );

    final activeWeek = _resolveCurrentWeek(weeks, now);
    final activeWeekNumber = activeWeek?.weekNumber ?? 1;
    final activeMonday = activeWeek?.mondayDate ?? mondayOfWeek(now);
    final activeSemester = activeWeek?.semester ?? _defaultSemester(now);

    final initialState = ScheduleState(
      items: items,
      periods: periods.isNotEmpty ? periods : defaultHzcuBellPeriods,
      weeks: weeks,
      selectedWeekMonday: activeMonday,
      selectedWeekNumber: activeWeekNumber,
      currentWeekNumber: activeWeekNumber,
      semester: activeSemester,
      appearance: appearance,
      customTypes: customTypes,
    );
    unawaited(ScheduleWidgetSync.sync(items));
    return initialState;
  }

  Future<void> addItem(ScheduleItem item) async {
    final updated = [...state.items, item];
    state = state.copyWith(items: updated);
    await _persistItems(updated);
    if (item.type == ScheduleType.custom &&
        item.customTypeLabel != null &&
        item.customTypeLabel!.trim().isNotEmpty) {
      await addCustomType(item.customTypeLabel!.trim());
    }
  }

  Future<void> updateItem(ScheduleItem updatedItem) async {
    final updated = [
      for (final item in state.items)
        if (item.id == updatedItem.id) updatedItem else item,
    ];
    state = state.copyWith(items: updated);
    await _persistItems(updated);
    if (updatedItem.type == ScheduleType.custom &&
        updatedItem.customTypeLabel != null &&
        updatedItem.customTypeLabel!.trim().isNotEmpty) {
      await addCustomType(updatedItem.customTypeLabel!.trim());
    }
  }

  Future<void> deleteItem(String id) async {
    final updated = state.items.where((item) => item.id != id).toList();
    state = state.copyWith(items: updated);
    await _persistItems(updated);
  }

  Future<void> addCustomType(String label) async {
    final trimmed = label.trim();
    if (trimmed.isEmpty || state.customTypes.contains(trimmed)) {
      return;
    }
    final updated = [...state.customTypes, trimmed];
    state = state.copyWith(customTypes: updated);
    await _saveString(_scheduleCustomTypesKey, jsonEncode(updated));
  }

  Future<void> updateAppearance(ScheduleAppearance appearance) async {
    state = state.copyWith(appearance: appearance);
    await _saveString(_scheduleAppearanceKey, appearance.encode());
  }

  void goToPreviousWeek() {
    final targetNum = (state.selectedWeekNumber - 1).clamp(1, 30);
    final info = _weekInfoFor(targetNum);
    final monday =
        info?.mondayDate ??
        state.selectedWeekMonday.subtract(const Duration(days: 7));
    state = state.copyWith(
      selectedWeekNumber: targetNum,
      selectedWeekMonday: monday,
    );
  }

  void goToNextWeek() {
    final targetNum = (state.selectedWeekNumber + 1).clamp(1, 30);
    final info = _weekInfoFor(targetNum);
    final monday =
        info?.mondayDate ??
        state.selectedWeekMonday.add(const Duration(days: 7));
    state = state.copyWith(
      selectedWeekNumber: targetNum,
      selectedWeekMonday: monday,
    );
  }

  void selectWeekNumber(int weekNumber) {
    final clamped = weekNumber.clamp(1, 30);
    final info = _weekInfoFor(clamped);
    final diffWeeks = clamped - state.selectedWeekNumber;
    final monday =
        info?.mondayDate ??
        state.selectedWeekMonday.add(Duration(days: diffWeeks * 7));
    state = state.copyWith(
      selectedWeekNumber: clamped,
      selectedWeekMonday: monday,
    );
  }

  void goToCurrentWeek() {
    final now = DateTime.now();
    final info = _weekInfoFor(state.currentWeekNumber);
    state = state.copyWith(
      selectedWeekNumber: state.currentWeekNumber,
      selectedWeekMonday: info?.mondayDate ?? mondayOfWeek(now),
    );
  }

  /// Replaces synced JW exam entries on the timetable with [exams] while
  /// preserving portal courses and user-created schedule items.
  Future<void> mergeSyncedExams(List<JwExamItem> exams) async {
    final examItems = _dedupeExamScheduleItems(exams);
    final retained = state.items
        .where((item) => item.source != ScheduleSource.jwExam)
        .toList();
    final merged = [...retained, ...examItems];
    _examsSyncedThisSession = true;
    state = state.copyWith(items: merged);
    await _persistItems(merged);
  }

  /// Best-effort background sync of current-semester exams into the timetable
  /// when opening a cached timetable.
  Future<void> syncExamsOnly() async {
    if (_examsSyncedThisSession) {
      return;
    }
    final auth = ref.read(casAuthProvider);
    if (!auth.isBound) {
      return;
    }
    final exams = await _tryFetchSemesterExams(state.semester);
    if (exams == null || !ref.mounted) {
      return;
    }
    await mergeSyncedExams(exams);
  }

  /// Syncs bell periods, week list, and student courses for [weekNumber] (or
  /// the active week when null) from `my.hzcu.edu.cn`, and also syncs exam
  /// arrangements from `ijw.hzcu.edu.cn` into the timetable.
  Future<bool> syncFromPortal({int? weekNumber}) async {
    if (state.isSyncing) {
      return false;
    }
    final auth = ref.read(casAuthProvider);
    if (!auth.isBound) {
      state = state.copyWith(syncError: '请先在「我的 → 校园身份」登录');
      return false;
    }

    state = state.copyWith(isSyncing: true, clearSyncError: true);
    try {
      final result = await _fetchWeekWithRetry(targetWeek: weekNumber);
      if (!ref.mounted) {
        return true;
      }

      List<ScheduleItem>? syncedExamItems;
      if (weekNumber == null || !_examsSyncedThisSession) {
        final exams = await _tryFetchSemesterExams(result.semester);
        if (!ref.mounted) {
          return true;
        }
        if (exams != null) {
          syncedExamItems = _dedupeExamScheduleItems(exams);
          _examsSyncedThisSession = true;
        }
      }

      final weekInfo = result.weeks.cast<TeachingWeekInfo?>().firstWhere(
        (w) => w!.weekNumber == result.weekNumber,
        orElse: () => null,
      );
      final weekMonday = weekInfo?.mondayDate ?? state.selectedWeekMonday;
      final weekEnd = weekMonday.add(const Duration(days: 6));

      // Keep all user-created schedules, portal courses from other weeks, and
      // existing exams (unless fresh exams were just synced).
      final retained = state.items.where((item) {
        if (syncedExamItems != null && item.source == ScheduleSource.jwExam) {
          return false;
        }
        if (item.source != ScheduleSource.portalCourse) {
          return true;
        }
        return item.date.isBefore(weekMonday) || item.date.isAfter(weekEnd);
      }).toList();

      final mergedItems = [...retained, ...result.courses, ...?syncedExamItems];
      final currentWeek =
          result.weeks
              .cast<TeachingWeekInfo?>()
              .firstWhere((w) => w!.isCurrent, orElse: () => null)
              ?.weekNumber ??
          result.weekNumber;

      state = state.copyWith(
        items: mergedItems,
        periods: result.periods,
        weeks: result.weeks,
        selectedWeekNumber: result.weekNumber,
        selectedWeekMonday: weekMonday,
        currentWeekNumber: currentWeek,
        semester: result.semester,
        isSyncing: false,
        clearSyncError: true,
      );

      await _persistItems(mergedItems);
      await _persistPeriods(result.periods);
      await _persistWeeks(result.weeks);
      ref
          .read(debugProvider.notifier)
          .log(
            'Schedule',
            'Synced week ${result.weekNumber} (${result.semester}): '
                '${result.courses.length} courses, ${result.periods.length} periods'
                '${syncedExamItems != null ? ', ${syncedExamItems.length} exams' : ''}',
          );
      return true;
    } on CasException catch (exc) {
      if (ref.mounted) {
        state = state.copyWith(isSyncing: false, syncError: exc.message);
      }
      return false;
    } catch (exc) {
      if (ref.mounted) {
        state = state.copyWith(isSyncing: false, syncError: '课表同步失败：$exc');
      }
      return false;
    }
  }

  Future<List<JwExamItem>?> _tryFetchSemesterExams(String semester) async {
    final term =
        JwAcademicTerm.tryParseSemesterLabel(semester) ??
        JwAcademicTerm.defaultForDate(DateTime.now());
    try {
      return await ref
          .read(jwSessionProvider.notifier)
          .runWithSession(
            (session, client) => client.fetchExams(session, term: term),
          );
    } catch (exc) {
      if (ref.mounted) {
        ref
            .read(debugProvider.notifier)
            .log(
              'Schedule',
              'Skipped exam sync for ${term.displayLabel}: $exc',
            );
      }
      return null;
    }
  }

  static List<ScheduleItem> _dedupeExamScheduleItems(List<JwExamItem> exams) {
    final byId = <String, ScheduleItem>{};
    for (final exam in exams) {
      final item = exam.toScheduleItem();
      if (item != null) {
        byId[item.id] = item;
      }
    }
    return byId.values.toList();
  }

  Future<PortalTimetableSyncResult> _fetchWeekWithRetry({
    int? targetWeek,
  }) async {
    final casController = ref.read(casAuthProvider.notifier);
    var token = ref.read(casAuthProvider).portalToken;
    if (token == null || token.isEmpty) {
      final portalAuth = await casController.checkPortalConnection();
      token = portalAuth.token;
    }

    final config = ref.read(debugProvider).config;
    final portalClient = MyHzcuPortalClient(
      ref.read(casClientProvider),
      portalOrigin: config.portalOrigin,
    );
    final timetableClient = PortalTimetableClient(portalClient);

    try {
      return await timetableClient.fetchWeek(
        token: token,
        targetWeek: targetWeek,
        targetSemester: targetWeek != null ? state.semester : null,
      );
    } on CasSessionExpiredException {
      final refreshed = await casController.checkPortalConnection();
      return timetableClient.fetchWeek(
        token: refreshed.token,
        targetWeek: targetWeek,
        targetSemester: targetWeek != null ? state.semester : null,
      );
    }
  }

  TeachingWeekInfo? _weekInfoFor(int weekNumber) {
    for (final week in state.weeks) {
      if (week.weekNumber == weekNumber) {
        return week;
      }
    }
    return null;
  }

  Future<void> _persistItems(List<ScheduleItem> items) async {
    final encoded = jsonEncode(items.map((e) => e.toJson()).toList());
    await _saveString(_scheduleItemsKey, encoded);
    unawaited(ScheduleWidgetSync.sync(items));
  }

  Future<void> _persistPeriods(List<BellPeriod> periods) async {
    final encoded = jsonEncode(periods.map((e) => e.toJson()).toList());
    await _saveString(_schedulePeriodsKey, encoded);
  }

  Future<void> _persistWeeks(List<TeachingWeekInfo> weeks) async {
    if (weeks.isEmpty) {
      return;
    }
    final encoded = jsonEncode(weeks.map((e) => e.toJson()).toList());
    await _saveString(_scheduleWeeksKey, encoded);
  }

  static TeachingWeekInfo? _resolveCurrentWeek(
    List<TeachingWeekInfo> weeks,
    DateTime now,
  ) {
    if (weeks.isEmpty) {
      return null;
    }
    final today = DateTime(now.year, now.month, now.day);
    for (final week in weeks) {
      final start = week.mondayDate;
      final end = start.add(const Duration(days: 6));
      if (!today.isBefore(start) && !today.isAfter(end)) {
        return week;
      }
    }
    for (final week in weeks) {
      if (week.isCurrent) {
        return week;
      }
    }
    return weeks.first;
  }

  static List<TeachingWeekInfo> _decodeWeeks(String? raw) {
    if (raw == null || raw.isEmpty) {
      return const [];
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) {
        return const [];
      }
      return decoded
          .map(TeachingWeekInfo.tryFromJson)
          .whereType<TeachingWeekInfo>()
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> _saveString(String key, String value) async {
    try {
      await ref.read(appearancePreferencesProvider)?.setString(key, value);
    } catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack),
      );
    }
  }

  static List<ScheduleItem> _decodeItems(String? raw) {
    if (raw == null || raw.isEmpty) {
      return const [];
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) {
        return const [];
      }
      return decoded
          .map(ScheduleItem.tryFromJson)
          .whereType<ScheduleItem>()
          .toList();
    } catch (_) {
      return const [];
    }
  }

  static List<BellPeriod> _decodePeriods(String? raw) {
    if (raw == null || raw.isEmpty) {
      return const [];
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) {
        return const [];
      }
      return decoded
          .map(BellPeriod.tryFromJson)
          .whereType<BellPeriod>()
          .toList();
    } catch (_) {
      return const [];
    }
  }

  static List<String> _decodeStringList(String? raw) {
    if (raw == null || raw.isEmpty) {
      return const [];
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) {
        return const [];
      }
      return decoded.whereType<String>().toList();
    } catch (_) {
      return const [];
    }
  }

  static String _defaultSemester(DateTime date) {
    if (date.month >= 8) {
      return '${date.year}-${date.year + 1}学年第1学期';
    }
    if (date.month == 1) {
      return '${date.year - 1}-${date.year}学年第1学期';
    }
    return '${date.year - 1}-${date.year}学年第2学期';
  }
}
