import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/cas_controller.dart';
import '../../core/auth/cas_models.dart';
import '../../core/cjgl/cjgl_client.dart';
import '../../core/debug/debug_store.dart';
import 'course_leave_models.dart';
import 'course_leave_service.dart';

final courseLeaveProvider =
    NotifierProvider<CourseLeaveController, CourseLeaveState>(
      CourseLeaveController.new,
    );

class CourseLeaveState {
  const CourseLeaveState({
    this.records = const [],
    this.pageNum = 0,
    this.total = 0,
    this.hasMore = false,
    this.isLoading = false,
    this.isLoadingMore = false,
    this.isSubmitting = false,
    this.isLoadingMetadata = false,
    this.errorMessage,
    this.applicant,
    this.leaveTypes = CourseLeaveService.defaultLeaveTypes,
    this.allowCompensatoryLeave = false,
    this.courseNatures = const [],
    this.coursesByNature = const {},
    this.session,
  });

  final List<LeaveRecordSummary> records;
  final int pageNum;
  final int total;
  final bool hasMore;
  final bool isLoading;
  final bool isLoadingMore;
  final bool isSubmitting;
  final bool isLoadingMetadata;
  final String? errorMessage;
  final LeaveApplicantInfo? applicant;
  final List<String> leaveTypes;
  final bool allowCompensatoryLeave;
  final List<CourseNatureOption> courseNatures;
  final Map<String, List<LeaveCourseOption>> coursesByNature;
  final CjglSession? session;

  CourseLeaveState copyWith({
    List<LeaveRecordSummary>? records,
    int? pageNum,
    int? total,
    bool? hasMore,
    bool? isLoading,
    bool? isLoadingMore,
    bool? isSubmitting,
    bool? isLoadingMetadata,
    String? errorMessage,
    bool clearError = false,
    LeaveApplicantInfo? applicant,
    List<String>? leaveTypes,
    bool? allowCompensatoryLeave,
    List<CourseNatureOption>? courseNatures,
    Map<String, List<LeaveCourseOption>>? coursesByNature,
    CjglSession? session,
  }) {
    return CourseLeaveState(
      records: records ?? this.records,
      pageNum: pageNum ?? this.pageNum,
      total: total ?? this.total,
      hasMore: hasMore ?? this.hasMore,
      isLoading: isLoading ?? this.isLoading,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      isLoadingMetadata: isLoadingMetadata ?? this.isLoadingMetadata,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      applicant: applicant ?? this.applicant,
      leaveTypes: leaveTypes ?? this.leaveTypes,
      allowCompensatoryLeave:
          allowCompensatoryLeave ?? this.allowCompensatoryLeave,
      courseNatures: courseNatures ?? this.courseNatures,
      coursesByNature: coursesByNature ?? this.coursesByNature,
      session: session ?? this.session,
    );
  }
}

/// Manages `cjh52` student course-leave records, details, form metadata,
/// voucher uploads, submission, cancellation, and manual resumption.
class CourseLeaveController extends Notifier<CourseLeaveState> {
  static const _pageSize = 20;

  @override
  CourseLeaveState build() {
    ref.listen<CasAuthState>(casAuthProvider, (previous, next) {
      if ((previous?.isBound ?? false) && !next.isBound) {
        state = const CourseLeaveState();
      }
    });
    return const CourseLeaveState();
  }

  CourseLeaveService _service() =>
      CourseLeaveService(CjglClient(ref.read(casClientProvider)));

  String? resolveVoucherUrl(String? tokenOrPath) =>
      _service().resolveVoucherUrl(tokenOrPath);

  /// Loads page 0 of the student's leave application history.
  Future<void> loadList({bool silent = false}) async {
    if (state.isLoading) {
      return;
    }
    final auth = ref.read(casAuthProvider);
    if (!auth.isBound) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: '请先在「我的 → 校园身份」登录',
      );
      return;
    }

    if (!silent) {
      state = state.copyWith(isLoading: true, clearError: true);
    }
    try {
      final page = await _runWithSession(
        (session, service) =>
            service.fetchMyLeaveList(session, pageNum: 0, pageSize: _pageSize),
      );
      if (!ref.mounted) {
        return;
      }
      ref
          .read(debugProvider.notifier)
          .log('CourseLeave', 'Loaded ${page.records.length}/${page.total}');
      state = state.copyWith(
        records: page.records,
        pageNum: 0,
        total: page.total,
        hasMore: page.hasMore,
        isLoading: false,
        clearError: true,
      );
    } on CasException catch (exc) {
      if (ref.mounted) {
        state = state.copyWith(isLoading: false, errorMessage: exc.message);
      }
    } catch (exc) {
      ref.read(debugProvider.notifier).log('CourseLeave', 'List error: $exc');
      if (ref.mounted) {
        state = state.copyWith(isLoading: false, errorMessage: '获取请假记录失败');
      }
    }
  }

  /// Loads the next page of leave records.
  Future<void> loadMore() async {
    if (state.isLoading || state.isLoadingMore || !state.hasMore) {
      return;
    }
    final nextPage = state.pageNum + 1;
    state = state.copyWith(isLoadingMore: true);
    try {
      final page = await _runWithSession(
        (session, service) => service.fetchMyLeaveList(
          session,
          pageNum: nextPage,
          pageSize: _pageSize,
        ),
      );
      if (!ref.mounted) {
        return;
      }
      final existingIds = state.records.map((r) => r.id).toSet();
      final merged = [
        ...state.records,
        ...page.records.where((r) => !existingIds.contains(r.id)),
      ];
      state = state.copyWith(
        records: merged,
        pageNum: nextPage,
        total: page.total,
        hasMore: page.hasMore,
        isLoadingMore: false,
      );
    } catch (_) {
      if (ref.mounted) {
        state = state.copyWith(isLoadingMore: false);
      }
    }
  }

  /// Fetches full detail + approval workflow timeline for a leave record.
  Future<LeaveRecordDetail> loadDetail(LeaveRecordSummary summary) async {
    return _runWithSession(
      (session, service) => service.fetchLeaveDetail(
        session,
        id: summary.id,
        flowCode: summary.flowCode,
        status: summary.status,
      ),
    );
  }

  /// Loads applicant profile, leave types, compensatory policy, course natures,
  /// and enrolled courses for the first nature category.
  Future<void> loadFormMetadata() async {
    final auth = ref.read(casAuthProvider);
    if (!auth.isBound) {
      return;
    }
    if (state.isLoadingMetadata) {
      return;
    }
    state = state.copyWith(isLoadingMetadata: true, clearError: true);
    try {
      await _runWithSession((session, service) async {
        final applicant =
            state.applicant ?? await service.fetchApplicantInfo(session);
        final results = await Future.wait<Object?>([
          service
              .fetchLeaveTypes(session)
              .catchError((Object _) => CourseLeaveService.defaultLeaveTypes),
          service
              .fetchAllowCompensatoryLeave(session)
              .catchError((Object _) => false),
          service
              .fetchCourseNatures(session)
              .catchError((Object _) => const <CourseNatureOption>[]),
        ]);
        final leaveTypes = results[0] as List<String>;
        final allowComp = results[1] as bool;
        final natures = results[2] as List<CourseNatureOption>;

        final coursesByNature = Map<String, List<LeaveCourseOption>>.from(
          state.coursesByNature,
        );
        if (natures.isNotEmpty) {
          final defaultNature = natures.first.code;
          if (!coursesByNature.containsKey(defaultNature)) {
            final courses = await service
                .fetchEnrolledCourses(
                  session,
                  uid: applicant.userSid,
                  natureCode: defaultNature,
                )
                .catchError((Object _) => const <LeaveCourseOption>[]);
            coursesByNature[defaultNature] = courses;
          }
        }

        if (ref.mounted) {
          state = state.copyWith(
            applicant: applicant,
            leaveTypes: leaveTypes,
            allowCompensatoryLeave: allowComp,
            courseNatures: natures,
            coursesByNature: coursesByNature,
            isLoadingMetadata: false,
          );
        }
      });
    } on CasException catch (exc) {
      if (ref.mounted) {
        state = state.copyWith(
          isLoadingMetadata: false,
          errorMessage: exc.message,
        );
      }
    } catch (_) {
      if (ref.mounted) {
        state = state.copyWith(isLoadingMetadata: false);
      }
    }
  }

  /// Ensures enrolled courses for [natureCode] are loaded and returns them.
  Future<List<LeaveCourseOption>> loadCoursesForNature(
    String natureCode,
  ) async {
    final cached = state.coursesByNature[natureCode];
    if (cached != null) {
      return cached;
    }
    return _runWithSession((session, service) async {
      final applicant =
          state.applicant ?? await service.fetchApplicantInfo(session);
      final courses = await service.fetchEnrolledCourses(
        session,
        uid: applicant.userSid,
        natureCode: natureCode,
      );
      if (ref.mounted) {
        final next = Map<String, List<LeaveCourseOption>>.from(
          state.coursesByNature,
        )..[natureCode] = courses;
        state = state.copyWith(applicant: applicant, coursesByNature: next);
      }
      return courses;
    });
  }

  /// Uploads the required voucher image and submits the ZUCC leave application.
  Future<void> submitLeave({
    required DateTime beginTime,
    required DateTime endTime,
    required String leaveType,
    required String reason,
    required List<LeaveCourseOption> courses,
    required String natureCode,
    required LeaveVoucherFile voucher,
  }) async {
    if (state.isSubmitting) {
      return;
    }
    state = state.copyWith(isSubmitting: true, clearError: true);
    try {
      await _runWithSession((session, service) async {
        final applicant =
            state.applicant ?? await service.fetchApplicantInfo(session);
        final token = await service.uploadVoucher(session, voucher);
        await service.submitLeave(
          session,
          LeaveSubmitRequest(
            applicant: applicant,
            beginTime: beginTime,
            endTime: endTime,
            leaveType: leaveType,
            reason: reason,
            courses: courses,
            natureCode: natureCode,
            pictureVoucher: token,
          ),
        );
      });
      if (!ref.mounted) {
        return;
      }
      ref.read(debugProvider.notifier).log('CourseLeave', 'Submitted leave');
      state = state.copyWith(isSubmitting: false);
      await loadList(silent: true);
    } catch (_) {
      if (ref.mounted) {
        state = state.copyWith(isSubmitting: false);
      }
      rethrow;
    }
  }

  /// Deletes a pending/cancellable leave application.
  Future<void> deleteLeave(String id) async {
    await _runWithSession(
      (session, service) => service.deleteLeave(session, id: id),
    );
    await loadList(silent: true);
  }

  /// Manually ends an approved ongoing leave early (手动销假).
  Future<void> resumeLeave(String id) async {
    await _runWithSession((session, service) async {
      final applicant =
          state.applicant ?? await service.fetchApplicantInfo(session);
      if (ref.mounted && state.applicant == null) {
        state = state.copyWith(applicant: applicant);
      }
      await service.resumeLeave(session, id: id, userSid: applicant.userSid);
    });
    await loadList(silent: true);
  }

  Future<T> _runWithSession<T>(
    Future<T> Function(CjglSession session, CourseLeaveService service) action,
  ) async {
    final cjgl = CjglClient(ref.read(casClientProvider));
    final service = CourseLeaveService(cjgl);
    var session = await _ensureSession(cjgl);
    try {
      return await action(session, service);
    } on CasSessionExpiredException {
      session = await _acquireFreshSession(cjgl);
      if (ref.mounted) {
        state = state.copyWith(session: session);
      }
      return action(session, service);
    }
  }

  Future<CjglSession> _ensureSession(CjglClient cjgl) async {
    final existing = state.session;
    if (existing != null && !existing.isExpiredAt(DateTime.now())) {
      return existing;
    }
    final fresh = await _acquireFreshSession(cjgl);
    if (ref.mounted) {
      state = state.copyWith(session: fresh);
    }
    return fresh;
  }

  Future<CjglSession> _acquireFreshSession(CjglClient cjgl) async {
    final sso = await ref
        .read(casAuthProvider.notifier)
        .openServiceSession(cjgl.ssoServiceUrl(target: '/leave/student'));
    final session = CjglSession.fromRedirectUri(sso.initialAuth.finalUrl);
    if (session == null) {
      throw const CasException('未能换取请假系统登录令牌');
    }
    return session;
  }
}
