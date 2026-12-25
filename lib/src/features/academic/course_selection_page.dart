import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/auth/cas_controller.dart';
import '../../core/auth/cas_models.dart';
import '../../core/jw/jw_models.dart';
import '../../core/jw/jw_session_controller.dart';
import 'academic_widgets.dart';
import 'course_selection_drawer.dart';

class _CourseGroup {
  _CourseGroup({
    required this.key,
    required this.courseId,
    required this.title,
    required this.credit,
    required this.courseGroupName,
    required this.courseModuleName,
    required this.classes,
  });

  final String key;
  final String courseId;
  final String title;
  final double credit;
  final String courseGroupName;
  final String courseModuleName;
  final List<JwSelectionCourse> classes;
}

class CourseSelectionPage extends ConsumerStatefulWidget {
  const CourseSelectionPage({super.key});

  @override
  ConsumerState<CourseSelectionPage> createState() =>
      _CourseSelectionPageState();
}

class _CourseSelectionPageState extends ConsumerState<CourseSelectionPage> {
  static const _pageSize = 10;

  final _keywordController = TextEditingController();
  final _drawerNotifier = ValueNotifier<int>(0);
  JwSelectionIndex? _index;
  JwAcademicTerm? _overrideTerm;
  String? _activeBlockCode;
  JwSelectionFilters _filters = const JwSelectionFilters();
  bool _filtersExpanded = false;

  List<JwSelectionCourse> _blockCourses = const [];
  int _page = 1;
  bool _hasMore = false;
  bool _queried = false;

  List<JwSelectedCourse> _selectedCourses = const [];
  List<JwOccupancyCourse> _occupancyCourses = const [];
  final Set<String> _expandedGroups = <String>{};

  bool _indexLoading = false;
  bool _blockLoading = false;
  bool _drawerLoading = false;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ref.read(casAuthProvider).isBound) {
        _loadSelectionIndex();
      }
    });
  }

  @override
  void dispose() {
    _keywordController.dispose();
    _drawerNotifier.dispose();
    super.dispose();
  }

  bool get _busy => _indexLoading || _blockLoading;

  JwAcademicTerm get _activeTerm {
    if (_overrideTerm != null) {
      return _overrideTerm!;
    }
    final idx = _index;
    if (idx != null && idx.year > 0 && idx.term > 0) {
      return JwAcademicTerm(year: idx.year, term: idx.term);
    }
    return JwAcademicTerm.defaultSelectionForDate(DateTime.now());
  }

  void _notifyDrawer() {
    _drawerNotifier.value++;
  }

  Future<void> _loadSelectionIndex() async {
    if (_indexLoading) {
      return;
    }
    setState(() {
      _indexLoading = true;
      _error = null;
    });
    try {
      final index = await ref
          .read(jwSessionProvider.notifier)
          .runWithSession(
            (session, client) => client.fetchSelectionIndex(session),
          );
      if (!mounted) {
        return;
      }
      final preferredBlock = index.blocks.any((b) => b.code == _activeBlockCode)
          ? _activeBlockCode
          : (index.blocks.isNotEmpty ? index.blocks.first.code : null);
      setState(() {
        _index = index;
        if (index.hasExplicitTerm) {
          _overrideTerm = null;
        }
        _activeBlockCode = preferredBlock;
        _indexLoading = false;
        if (!index.isOpen) {
          _blockCourses = const [];
          _hasMore = false;
          _queried = false;
        }
      });
      _notifyDrawer();

      unawaited(_refreshDrawerData());
      if (index.isOpen && preferredBlock != null) {
        await _loadBlockCourses(reset: true);
      }
    } on CasException catch (exc) {
      if (!mounted) {
        return;
      }
      setState(() {
        _indexLoading = false;
        _error = exc.message;
      });
    } catch (exc) {
      if (!mounted) {
        return;
      }
      setState(() {
        _indexLoading = false;
        _error = '读取选课信息失败：$exc';
      });
    }
  }

  Future<void> _loadBlockCourses({required bool reset}) async {
    final index = _index;
    final blockCode = _activeBlockCode;
    if (index == null || blockCode == null || !index.isOpen || _blockLoading) {
      return;
    }
    final nextPage = reset ? 1 : _page + 1;
    final currentFilters = _filters.copyWith(
      keyword: _keywordController.text.trim(),
    );
    setState(() {
      _filters = currentFilters;
      _blockLoading = true;
      _error = null;
      if (reset) {
        _blockCourses = const [];
        _expandedGroups.clear();
      }
    });
    try {
      final pageResult = await ref
          .read(jwSessionProvider.notifier)
          .runWithSession(
            (session, client) => client.fetchSelectionBlockCourses(
              session,
              index: index,
              blockCode: blockCode,
              page: nextPage,
              pageSize: _pageSize,
              filters: currentFilters,
            ),
          );
      if (!mounted) {
        return;
      }
      setState(() {
        _page = pageResult.page;
        _hasMore = pageResult.hasMore;
        _blockCourses = reset
            ? pageResult.courses
            : [..._blockCourses, ...pageResult.courses];
        _blockLoading = false;
        _queried = true;
      });
    } on CasException catch (exc) {
      if (!mounted) {
        return;
      }
      setState(() {
        _blockLoading = false;
        _error = exc.message;
      });
    } catch (exc) {
      if (!mounted) {
        return;
      }
      setState(() {
        _blockLoading = false;
        _error = '查询课程失败：$exc';
      });
    }
  }

  Future<void> _refreshDrawerData({bool force = false}) async {
    if (_drawerLoading && !force) {
      return;
    }
    setState(() => _drawerLoading = true);
    _notifyDrawer();
    final term = _activeTerm;
    try {
      final results = await ref.read(jwSessionProvider.notifier).runWithSession(
        (session, client) async {
          final selected = await client.fetchSelectedCourses(
            session,
            term: term,
          );
          final occupancy = await client.fetchOccupancySchedule(
            session,
            term: term,
          );
          return (selected: selected, occupancy: occupancy);
        },
      );
      if (!mounted) {
        return;
      }
      // Ignore stale responses if the user switched terms mid-flight.
      if (term.year != _activeTerm.year || term.term != _activeTerm.term) {
        return;
      }
      setState(() {
        _selectedCourses = results.selected;
        _occupancyCourses = results.occupancy;
        _drawerLoading = false;
      });
      _notifyDrawer();
    } catch (_) {
      if (mounted) {
        setState(() => _drawerLoading = false);
        _notifyDrawer();
      }
    }
  }

  Future<void> _handleSelectCourse(JwSelectionCourse course) async {
    if (_submitting) {
      return;
    }
    final studentId = ref.read(casAuthProvider).displayUsername ?? '';
    setState(() => _submitting = true);
    try {
      final msg = await ref
          .read(jwSessionProvider.notifier)
          .runWithSession(
            (session, client) => client.selectCourse(
              session,
              studentId: studentId,
              course: course,
            ),
          );
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text('${course.title}：$msg')));
      await _refreshDrawerData();
      if (_index?.isOpen ?? false) {
        await _loadBlockCourses(reset: true);
      }
    } on CasException catch (exc) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(SnackBar(content: Text(exc.message)));
      }
    } catch (exc) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(SnackBar(content: Text('选课失败：$exc')));
      }
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  Future<void> _confirmCancelCourse(JwSelectedCourse course) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('确认退课'),
        content: Text('确认退掉「${course.title}」？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('确认退课'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _submitting) {
      return;
    }

    setState(() => _submitting = true);
    try {
      final term = course.year > 0 && course.term > 0
          ? JwAcademicTerm(year: course.year, term: course.term)
          : _activeTerm;
      final msg = await ref
          .read(jwSessionProvider.notifier)
          .runWithSession(
            (session, client) => client.cancelCourse(
              session,
              doId: course.doId,
              courseId: course.courseId,
              term: term,
            ),
          );
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text('${course.title}：$msg')));
      await _refreshDrawerData();
      if (_index?.isOpen ?? false) {
        await _loadBlockCourses(reset: true);
      }
    } on CasException catch (exc) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(SnackBar(content: Text(exc.message)));
      }
    } catch (exc) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(SnackBar(content: Text('退课失败：$exc')));
      }
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  Future<void> _openDrawer() async {
    unawaited(_refreshDrawerData());
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        return ValueListenableBuilder<int>(
          valueListenable: _drawerNotifier,
          builder: (context, _, _) {
            return CourseSelectionDrawerSheet(
              termLabel: _activeTerm.displayLabel,
              selectedCourses: _selectedCourses,
              occupancyCourses: _occupancyCourses,
              loading: _drawerLoading,
              onRefresh: () => _refreshDrawerData(force: true),
              onShiftTerm: (_index?.isOpen ?? false)
                  ? null
                  : (delta) {
                      setState(() {
                        _overrideTerm = _activeTerm.shift(delta);
                        _selectedCourses = const [];
                        _occupancyCourses = const [];
                      });
                      _notifyDrawer();
                      _refreshDrawerData(force: true);
                    },
              onCancelCourse: (course) async {
                Navigator.of(sheetContext).pop();
                await _confirmCancelCourse(course);
              },
            );
          },
        );
      },
    );
  }

  List<_CourseGroup> _groupCourses() {
    final map = <String, _CourseGroup>{};
    for (final course in _blockCourses) {
      final key = course.courseId.isNotEmpty
          ? course.courseId
          : (course.title.isNotEmpty ? course.title : course.doId);
      map.putIfAbsent(
        key,
        () => _CourseGroup(
          key: key,
          courseId: course.courseId,
          title: course.title,
          credit: course.credit,
          courseGroupName: course.courseGroupName,
          courseModuleName: course.courseModuleName,
          classes: <JwSelectionCourse>[],
        ),
      );
      map[key]!.classes.add(course);
    }
    return map.values.toList();
  }

  JwSelectedCourse? _findSelectedMatch(JwSelectionCourse candidate) {
    for (final selected in _selectedCourses) {
      if (selected.matchesTeachingClass(candidate)) {
        return selected;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<CasAuthState>(casAuthProvider, (previous, next) {
      if (!(previous?.isBound ?? false) && next.isBound && _index == null) {
        _loadSelectionIndex();
      }
    });

    final auth = ref.watch(casAuthProvider);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final index = _index;
    final groups = _groupCourses();
    final selectedCourseIds = _selectedCourses
        .map((c) => c.courseId)
        .where((id) => id.isNotEmpty)
        .toSet();
    final allExpanded =
        groups.isNotEmpty &&
        groups.every((g) => _expandedGroups.contains(g.key));

    return Scaffold(
      appBar: AppBar(
        title: const Text('选课'),
        actions: [
          if (auth.isBound)
            IconButton(
              tooltip: '刷新板块',
              onPressed: _busy ? null : _loadSelectionIndex,
              icon: const Icon(Icons.refresh),
            ),
        ],
      ),
      floatingActionButton: auth.isBound
          ? FloatingActionButton.extended(
              onPressed: _openDrawer,
              icon: const Icon(Icons.view_list_outlined),
              label: Text(
                _selectedCourses.isNotEmpty
                    ? '已选与占用 (${_selectedCourses.length})'
                    : '已选与占用',
              ),
            )
          : null,
      body: !auth.isBound
          ? const AcademicLoginPrompt()
          : RefreshIndicator(
              onRefresh: _loadSelectionIndex,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  spaceMedium,
                  spaceSmall,
                  spaceMedium,
                  96,
                ),
                children: [
                  _buildHeaderBar(theme, colors, index),
                  if (_error != null) ...[
                    const SizedBox(height: spaceSmall + 4),
                    AcademicErrorBanner(
                      message: _error!,
                      onRetry: _loadSelectionIndex,
                    ),
                  ],
                  if (_indexLoading && index == null)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 48),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (index != null && !index.isOpen) ...[
                    const SizedBox(height: spaceMedium),
                    _buildClosedNoticeCard(theme, colors, index),
                  ] else if (index != null && index.isOpen) ...[
                    const SizedBox(height: spaceSmall + 4),
                    _buildBlockTabs(colors, index),
                    const SizedBox(height: spaceSmall + 4),
                    _buildFiltersCard(theme, colors),
                    const SizedBox(height: spaceMedium),
                    Row(
                      children: [
                        Text(
                          '板块课列表',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const Spacer(),
                        if (groups.isNotEmpty)
                          TextButton(
                            onPressed: () {
                              setState(() {
                                if (allExpanded) {
                                  _expandedGroups.clear();
                                } else {
                                  _expandedGroups
                                    ..clear()
                                    ..addAll(groups.map((g) => g.key));
                                }
                              });
                            },
                            child: Text(allExpanded ? '收起全部' : '展开全部'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (_blockLoading && groups.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 40),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (groups.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 36),
                        child: Center(
                          child: Text(
                            _queried ? '没有符合筛选条件的课程' : '选择板块或点击查询查看教学班',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                      )
                    else ...[
                      for (final group in groups) ...[
                        _buildGroupCard(
                          theme,
                          colors,
                          group,
                          isSelected: selectedCourseIds.contains(
                            group.courseId,
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      if (_hasMore)
                        Center(
                          child: OutlinedButton(
                            onPressed: _blockLoading
                                ? null
                                : () => _loadBlockCourses(reset: false),
                            child: Text(_blockLoading ? '正在加载...' : '加载更多'),
                          ),
                        )
                      else
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Center(
                            child: Text(
                              '已加载全部',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ],
                ],
              ),
            ),
    );
  }

  Widget _buildHeaderBar(
    ThemeData theme,
    ColorScheme colors,
    JwSelectionIndex? index,
  ) {
    final term = _activeTerm;
    final roundSuffix = index != null && index.round.isNotEmpty
        ? ' · 第 ${index.round} 轮'
        : '';
    final termText =
        '${term.year}–${term.year + 1} 学年 第 ${term.term} 学期$roundSuffix';
    return Card(
      margin: EdgeInsets.zero,
      color: colors.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Icon(
              Icons.event_available_outlined,
              size: 18,
              color: colors.primary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                termText,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            TextButton(
              onPressed: _busy ? null : _loadSelectionIndex,
              child: Text(_indexLoading ? '读取中...' : '刷新板块'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildClosedNoticeCard(
    ThemeData theme,
    ColorScheme colors,
    JwSelectionIndex index,
  ) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(spaceLarge),
        child: Column(
          children: [
            Icon(
              Icons.schedule_outlined,
              size: 40,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(
              index.closedNotice ?? '当前不属于选课阶段',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge,
            ),
            const SizedBox(height: 16),
            FilledButton.tonalIcon(
              onPressed: _openDrawer,
              icon: const Icon(Icons.view_list_outlined),
              label: const Text('查看已选与占用'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBlockTabs(ColorScheme colors, JwSelectionIndex index) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final block in index.blocks) ...[
            ChoiceChip(
              label: Text(block.label),
              selected: _activeBlockCode == block.code,
              selectedColor: colors.primaryContainer,
              onSelected: _busy
                  ? null
                  : (_) {
                      setState(() => _activeBlockCode = block.code);
                      _loadBlockCourses(reset: true);
                    },
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }

  Widget _buildFiltersCard(ThemeData theme, ColorScheme colors) {
    final activeFilterCount =
        (_filters.weekdays.isNotEmpty ? 1 : 0) +
        (_filters.sessions.isNotEmpty ? 1 : 0) +
        (_filters.hasCapacity.isNotEmpty ? 1 : 0) +
        (_filters.retake.isNotEmpty ? 1 : 0) +
        (_filters.timeConflict.isNotEmpty ? 1 : 0) +
        (_filters.courseNature.isNotEmpty ? 1 : 0) +
        (_filters.courseGroup.isNotEmpty ? 1 : 0);

    return Card(
      margin: EdgeInsets.zero,
      color: colors.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _keywordController,
                    enabled: !_busy,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _loadBlockCourses(reset: true),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: colors.surface,
                      hintText: '课程号、名称、教学班、教师',
                      prefixIcon: const Icon(Icons.search, size: 18),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: colors.outlineVariant),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _busy
                      ? null
                      : () => _loadBlockCourses(reset: true),
                  child: const Text('查询'),
                ),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: '重置条件',
                  onPressed: _busy
                      ? null
                      : () {
                          _keywordController.clear();
                          setState(() => _filters = const JwSelectionFilters());
                          _loadBlockCourses(reset: true);
                        },
                  icon: const Icon(Icons.restart_alt),
                ),
              ],
            ),
            if (_filtersExpanded) ...[
              const SizedBox(height: 10),
              _MultiIntFilterRow(
                label: '上课星期',
                values: _filters.weekdays,
                options: const [
                  (1, '一'),
                  (2, '二'),
                  (3, '三'),
                  (4, '四'),
                  (5, '五'),
                  (6, '六'),
                  (7, '日'),
                ],
                enabled: !_busy,
                onChanged: (next) => setState(
                  () => _filters = _filters.copyWith(weekdays: next),
                ),
              ),
              const SizedBox(height: 6),
              _MultiIntFilterRow(
                label: '上课节次',
                values: _filters.sessions,
                options: [for (var i = 1; i <= 12; i++) (i, '$i')],
                enabled: !_busy,
                onChanged: (next) => setState(
                  () => _filters = _filters.copyWith(sessions: next),
                ),
              ),
              const SizedBox(height: 6),
              _SingleStringFilterRow(
                label: '有无余量',
                value: _filters.hasCapacity,
                options: const [('1', '有'), ('0', '无')],
                enabled: !_busy,
                onChanged: (next) => setState(
                  () => _filters = _filters.copyWith(hasCapacity: next),
                ),
              ),
              const SizedBox(height: 6),
              _SingleStringFilterRow(
                label: '是否重修',
                value: _filters.retake,
                options: const [('1', '是'), ('0', '否')],
                enabled: !_busy,
                onChanged: (next) =>
                    setState(() => _filters = _filters.copyWith(retake: next)),
              ),
              const SizedBox(height: 6),
              _SingleStringFilterRow(
                label: '时间冲突',
                value: _filters.timeConflict,
                options: const [('1', '是'), ('0', '否')],
                enabled: !_busy,
                onChanged: (next) => setState(
                  () => _filters = _filters.copyWith(timeConflict: next),
                ),
              ),
              const SizedBox(height: 6),
              _SingleStringFilterRow(
                label: '课程性质',
                value: _filters.courseNature,
                options: jwCourseNatureOptions,
                enabled: !_busy,
                onChanged: (next) => setState(
                  () => _filters = _filters.copyWith(courseNature: next),
                ),
              ),
              const SizedBox(height: 6),
              _SingleStringFilterRow(
                label: '课程归属',
                value: _filters.courseGroup,
                options: jwCourseGroupOptions,
                enabled: !_busy,
                onChanged: (next) => setState(
                  () => _filters = _filters.copyWith(courseGroup: next),
                ),
              ),
            ],
            Align(
              alignment: Alignment.center,
              child: TextButton.icon(
                onPressed: () =>
                    setState(() => _filtersExpanded = !_filtersExpanded),
                icon: Icon(
                  _filtersExpanded ? Icons.expand_less : Icons.tune,
                  size: 18,
                ),
                label: Text(
                  _filtersExpanded
                      ? '收起筛选'
                      : activeFilterCount > 0
                      ? '筛选条件 ($activeFilterCount)'
                      : '筛选条件',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGroupCard(
    ThemeData theme,
    ColorScheme colors,
    _CourseGroup group, {
    required bool isSelected,
  }) {
    final expanded = _expandedGroups.contains(group.key);
    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isSelected
              ? colors.primary.withValues(alpha: 0.65)
              : colors.outlineVariant.withValues(alpha: 0.5),
          width: isSelected ? 1.4 : 0.8,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () {
              setState(() {
                if (expanded) {
                  _expandedGroups.remove(group.key);
                } else {
                  _expandedGroups.add(group.key);
                }
              });
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                group.title,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (isSelected) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.primaryContainer,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  '已选',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: colors.onPrimaryContainer,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          [
                            if (group.courseId.isNotEmpty) group.courseId,
                            '${group.credit.toStringAsFixed(1)} 学分',
                            '归属：${group.courseGroupName}',
                            if (_activeBlockCode == '10' &&
                                group.courseModuleName.isNotEmpty)
                              '课程组：${group.courseModuleName}',
                          ].join(' · '),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${group.classes.length} 班',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    expanded ? Icons.expand_less : Icons.expand_more,
                    color: colors.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
          if (expanded) ...[
            Divider(height: 1, color: colors.outlineVariant),
            for (var i = 0; i < group.classes.length; i++) ...[
              if (i > 0)
                Divider(
                  height: 1,
                  indent: 14,
                  endIndent: 14,
                  color: colors.outlineVariant.withValues(alpha: 0.5),
                ),
              _buildTeachingClassRow(theme, colors, group.classes[i]),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildTeachingClassRow(
    ThemeData theme,
    ColorScheme colors,
    JwSelectionCourse course,
  ) {
    final selectedMatch = _findSelectedMatch(course);
    final capacityColor = course.isFull ? colors.error : colors.primary;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  course.teacher.isNotEmpty ? course.teacher : '待定教师',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  course.time.isNotEmpty ? course.time : '时间待定',
                  style: theme.textTheme.bodySmall,
                ),
                if (course.place.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    course.place,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
                if (course.college.isNotEmpty || course.nature.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    [
                      if (course.college.isNotEmpty) course.college,
                      if (course.nature.isNotEmpty) course.nature,
                    ].join(' · '),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${course.selectedNumber}/${course.capacity}',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: capacityColor,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              if (selectedMatch != null)
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: colors.error,
                    side: BorderSide(
                      color: colors.error.withValues(alpha: 0.5),
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: _submitting
                      ? null
                      : () => _confirmCancelCourse(selectedMatch),
                  child: const Text('退课'),
                )
              else
                FilledButton(
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: _submitting
                      ? null
                      : () => _handleSelectCourse(course),
                  child: const Text('选课'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MultiIntFilterRow extends StatelessWidget {
  const _MultiIntFilterRow({
    required this.label,
    required this.values,
    required this.options,
    required this.enabled,
    required this.onChanged,
  });

  final String label;
  final List<int> values;
  final List<(int, String)> options;
  final bool enabled;
  final ValueChanged<List<int>> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 64,
          child: Padding(
            padding: const EdgeInsets.only(top: 7),
            child: Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        ),
        Expanded(
          child: Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              FilterChip(
                label: const Text('全部'),
                selected: values.isEmpty,
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
                onSelected: enabled ? (_) => onChanged(const []) : null,
              ),
              for (final (code, text) in options)
                FilterChip(
                  label: Text(text),
                  selected: values.contains(code),
                  showCheckmark: false,
                  visualDensity: VisualDensity.compact,
                  onSelected: enabled
                      ? (_) {
                          final next = List<int>.from(values);
                          if (next.contains(code)) {
                            next.remove(code);
                          } else {
                            next.add(code);
                          }
                          onChanged(next);
                        }
                      : null,
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SingleStringFilterRow extends StatelessWidget {
  const _SingleStringFilterRow({
    required this.label,
    required this.value,
    required this.options,
    required this.enabled,
    required this.onChanged,
  });

  final String label;
  final String value;
  final List<(String, String)> options;
  final bool enabled;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 64,
          child: Padding(
            padding: const EdgeInsets.only(top: 7),
            child: Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        ),
        Expanded(
          child: Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              ChoiceChip(
                label: const Text('全部'),
                selected: value.isEmpty,
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
                onSelected: enabled ? (_) => onChanged('') : null,
              ),
              for (final (code, text) in options)
                ChoiceChip(
                  label: Text(text),
                  selected: value == code,
                  showCheckmark: false,
                  visualDensity: VisualDensity.compact,
                  onSelected: enabled ? (_) => onChanged(code) : null,
                ),
            ],
          ),
        ),
      ],
    );
  }
}
