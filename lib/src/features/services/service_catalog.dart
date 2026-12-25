import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';

const scheduleRoute = 'service-schedule';
const examsRoute = 'service-exams';
const gradesRoute = 'service-grades';
const courseSelectionRoute = 'service-course-selection';
const guideRoute = 'service-guide';
const leaveRoute = 'service-leave';
const yimatongRoute = 'service-yimatong';
const yimatongInfoRoute = 'service-yimatong-info';
const userInfoRoute = 'service-user-info';
const userInfoEditRoute = 'service-user-info-edit';
const dormLockRoute = 'service-dorm-lock';
const servicePlaceholderRoute = 'service-detail';

const _homeServicesOrderKey = 'services.home_order';
const servicePreferenceKeys = {_homeServicesOrderKey};

class ServiceCategory {
  const ServiceCategory({
    required this.id,
    required this.title,
    required this.shortLabel,
  });

  final String id;
  final String title;
  final String shortLabel;
}

class CampusServiceEntry {
  const CampusServiceEntry({
    required this.id,
    required this.title,
    required this.icon,
    required this.categoryId,
    this.routeName,
  });

  final String id;
  final String title;
  final IconData icon;
  final String categoryId;
  final String? routeName;
}

const serviceCategories = <ServiceCategory>[
  ServiceCategory(id: 'academic', title: '学习与教务', shortLabel: '教务'),
  ServiceCategory(id: 'life', title: '校园与生活', shortLabel: '生活'),
  ServiceCategory(id: 'tools', title: '指南与工具', shortLabel: '指南'),
];

const campusServiceCatalog = <CampusServiceEntry>[
  // 学习与教务
  CampusServiceEntry(
    id: 'schedule',
    title: '日程表',
    icon: Icons.calendar_month_outlined,
    categoryId: 'academic',
    routeName: scheduleRoute,
  ),
  CampusServiceEntry(
    id: 'exams',
    title: '考试安排',
    icon: Icons.event_note_outlined,
    categoryId: 'academic',
    routeName: examsRoute,
  ),
  CampusServiceEntry(
    id: 'grades',
    title: '成绩查询',
    icon: Icons.grade_outlined,
    categoryId: 'academic',
    routeName: gradesRoute,
  ),
  CampusServiceEntry(
    id: 'course_selection',
    title: '选课',
    icon: Icons.playlist_add_check_outlined,
    categoryId: 'academic',
    routeName: courseSelectionRoute,
  ),
  CampusServiceEntry(
    id: 'attendance',
    title: '我的考勤',
    icon: Icons.fact_check_outlined,
    categoryId: 'academic',
  ),
  CampusServiceEntry(
    id: 'leave',
    title: '课程请假',
    icon: Icons.edit_calendar_outlined,
    categoryId: 'academic',
    routeName: leaveRoute,
  ),
  CampusServiceEntry(
    id: 'xuexi',
    title: '学在城院',
    icon: Icons.school_outlined,
    categoryId: 'academic',
  ),
  CampusServiceEntry(
    id: 'zhiyun',
    title: '智云课堂',
    icon: Icons.ondemand_video_outlined,
    categoryId: 'academic',
  ),
  // 校园与生活
  CampusServiceEntry(
    id: 'yimatong',
    title: '一码通',
    icon: Icons.qr_code_2_outlined,
    categoryId: 'life',
    routeName: yimatongRoute,
  ),
  CampusServiceEntry(
    id: 'user_info',
    title: '我的信息',
    icon: Icons.badge_outlined,
    categoryId: 'life',
    routeName: userInfoRoute,
  ),
  CampusServiceEntry(
    id: 'map',
    title: '城院地图',
    icon: Icons.map_outlined,
    categoryId: 'life',
  ),
  CampusServiceEntry(
    id: 'dorm_lock',
    title: '寝室门锁',
    icon: Icons.door_front_door_outlined,
    categoryId: 'life',
    routeName: dormLockRoute,
  ),
  CampusServiceEntry(
    id: 'water',
    title: '订桶装水',
    icon: Icons.water_drop_outlined,
    categoryId: 'life',
  ),
  // 指南与工具
  CampusServiceEntry(
    id: 'guide',
    title: '使用教程',
    icon: Icons.menu_book_outlined,
    categoryId: 'tools',
    routeName: guideRoute,
  ),
];

/// Default 8 quick-access services displayed on the Home screen.
const defaultHomeServiceIds = <String>[
  'xuexi',
  'map',
  'leave',
  'water',
  'exams',
  'grades',
  'attendance',
  'dorm_lock',
];

CampusServiceEntry? findServiceById(String id) {
  for (final service in campusServiceCatalog) {
    if (service.id == id) {
      return service;
    }
  }
  return null;
}

final homeServicesProvider =
    NotifierProvider<HomeServicesController, List<String>>(
      HomeServicesController.new,
    );

class HomeServicesController extends Notifier<List<String>> {
  @override
  List<String> build() {
    final prefs = ref.watch(appearancePreferencesProvider);
    final raw = prefs?.getString(_homeServicesOrderKey);
    if (raw == null || raw.isEmpty) {
      return defaultHomeServiceIds;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) {
        return defaultHomeServiceIds;
      }
      final validIds = campusServiceCatalog.map((e) => e.id).toSet();
      final list = decoded
          .whereType<String>()
          .where(validIds.contains)
          .toList();
      return list.isEmpty ? defaultHomeServiceIds : list;
    } catch (_) {
      return defaultHomeServiceIds;
    }
  }

  Future<void> setOrder(List<String> ids) async {
    state = List.unmodifiable(ids);
    await _persist(ids);
  }

  Future<void> toggleService(String id) async {
    final next = List<String>.from(state);
    if (next.contains(id)) {
      next.remove(id);
    } else {
      next.add(id);
    }
    state = List.unmodifiable(next);
    await _persist(next);
  }

  Future<void> move(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= state.length) {
      return;
    }
    final next = List<String>.from(state);
    final item = next.removeAt(oldIndex);
    next.insert(newIndex.clamp(0, next.length), item);
    state = List.unmodifiable(next);
    await _persist(next);
  }

  Future<void> resetDefault() async {
    state = defaultHomeServiceIds;
    await _persist(defaultHomeServiceIds);
  }

  Future<void> _persist(List<String> ids) async {
    try {
      await ref
          .read(appearancePreferencesProvider)
          ?.setString(_homeServicesOrderKey, jsonEncode(ids));
    } catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack),
      );
    }
  }
}
