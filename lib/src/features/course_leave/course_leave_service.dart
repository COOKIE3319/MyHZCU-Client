import '../../core/auth/cas_models.dart';
import '../../core/cjgl/cjgl_client.dart';
import 'course_leave_models.dart';

/// API service for 「课程请假」 backed by `cjh52.hzcu.edu.cn/dapi/v2/...`.
class CourseLeaveService {
  const CourseLeaveService(this._cjgl);

  final CjglClient _cjgl;

  static const _userByTokenPath =
      '/dapi/v2/relationship/relationship_service/get_user_by_token';
  static const _myApplyListPath =
      '/dapi/v2/school_manager/ask_for_leave_base_service/get_my_apply_ask_for_leave_base_list';
  static const _zuccDetailPath =
      '/dapi/v2/school_manager/ask_for_leave_for_zucc_service/get_ask_for_leave_detail';
  static const _zuccBatchDetailPath =
      '/dapi/v2/school_manager/ask_for_leave_batch_for_zucc_service/get_ask_for_leave_detail';
  static const _flowApprovePath =
      '/dapi/v2/workflow/query_service/find_flow_all_approve_data';
  static const _constantValuePath =
      '/dapi/v2/assist/constant_service/get_value_by_code';
  static const _courseNatureListPath =
      '/dapi/v2/school_manager/class_service/get_course_nature_list';
  static const _classInfoByUidPath =
      '/dapi/v2/school_manager/class_service/get_class_info_by_uid';
  static const _submitAuditPath =
      '/dapi/v2/school_manager/ask_for_leave_for_zucc_service/submit_audit';
  static const _cancelLeavePath =
      '/dapi/v2/school_manager/ask_for_leave_for_zucc_service/cancel_ask_for_leave';
  static const _resumptionLeavePath =
      '/dapi/v2/school_manager/ask_for_leave_for_zucc_service/resumption_ask_for_leave';

  static const defaultLeaveTypes = <String>[
    '病假',
    '事假',
    '公假',
    '外出',
    '在校',
    '回家',
    '生理假',
    '丧假',
    '其他',
  ];

  String? resolveVoucherUrl(String? tokenOrPath) =>
      _cjgl.resolveAssetUrl(tokenOrPath);

  Future<LeaveApplicantInfo> fetchApplicantInfo(CjglSession session) async {
    final raw = await _cjgl.postApi(_userByTokenPath, session: session);
    final info = LeaveApplicantInfo.tryFromUserByToken(raw);
    if (info == null) {
      throw const CasException('未能获取学生请假身份信息');
    }
    return info;
  }

  Future<LeaveRecordPage> fetchMyLeaveList(
    CjglSession session, {
    int pageNum = 0,
    int pageSize = 20,
  }) async {
    final raw = await _cjgl.postApi(
      _myApplyListPath,
      session: session,
      body: {
        'properties': const <String, Object?>{},
        'pageNum': pageNum,
        'pageSize': pageSize,
      },
    );
    if (raw is! Map) {
      return LeaveRecordPage(
        records: const [],
        pageNum: pageNum,
        pageSize: pageSize,
        total: 0,
      );
    }
    final map = Map<String, Object?>.from(raw);
    final items = <LeaveRecordSummary>[];
    final listRaw = map['data'];
    if (listRaw is List) {
      for (final entry in listRaw) {
        final parsed = LeaveRecordSummary.tryFromApi(entry);
        if (parsed != null) {
          items.add(parsed);
        }
      }
    }
    final total = map['total'] is num
        ? (map['total'] as num).toInt()
        : items.length;
    return LeaveRecordPage(
      records: items,
      pageNum: pageNum,
      pageSize: pageSize,
      total: total,
    );
  }

  Future<LeaveRecordDetail> fetchLeaveDetail(
    CjglSession session, {
    required String id,
    required String flowCode,
    required String status,
  }) async {
    final path = flowCode == LeaveRecordSummary.batchFlowCode
        ? _zuccBatchDetailPath
        : _zuccDetailPath;
    final raw = await _cjgl.postApi(path, session: session, body: {'id': id});
    if (raw is! Map) {
      throw const CasException('该请假记录不存在');
    }
    var detail = LeaveRecordDetail.fromApi(
      Map<String, Object?>.from(raw),
      fallbackId: id,
      flowCode: flowCode,
      status: status,
    );
    if (detail.wfdId.isNotEmpty) {
      try {
        final nodes = await fetchFlowNodes(session, wfdId: detail.wfdId);
        detail = detail.copyWith(flowNodes: nodes);
      } catch (_) {
        // Keep detail readable even if workflow timeline lookup fails.
      }
    }
    return detail;
  }

  Future<List<LeaveFlowNode>> fetchFlowNodes(
    CjglSession session, {
    required String wfdId,
  }) async {
    final raw = await _cjgl.postApi(
      _flowApprovePath,
      session: session,
      body: {'wfdId': wfdId},
    );
    if (raw is! List) {
      return const [];
    }
    return raw
        .map(LeaveFlowNode.tryFromApi)
        .whereType<LeaveFlowNode>()
        .toList();
  }

  Future<List<String>> fetchLeaveTypes(CjglSession session) async {
    final raw = await _cjgl.postApi(
      _constantValuePath,
      session: session,
      body: {'code': 'leaveType', 'type': 'askForLeave:type'},
    );
    if (raw is! List) {
      return defaultLeaveTypes;
    }
    final list = raw
        .whereType<String>()
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty && e != '疫情请假')
        .toList();
    return list.isEmpty ? defaultLeaveTypes : list;
  }

  Future<bool> fetchAllowCompensatoryLeave(CjglSession session) async {
    final raw = await _cjgl.postApi(
      _constantValuePath,
      session: session,
      body: {'code': 'allowCompensatoryLeave', 'type': 'askForLeave:allow'},
    );
    if (raw is bool) {
      return raw;
    }
    if (raw is String) {
      return raw.toLowerCase() == 'true';
    }
    return false;
  }

  Future<List<CourseNatureOption>> fetchCourseNatures(
    CjglSession session,
  ) async {
    final raw = await _cjgl.postApi(_courseNatureListPath, session: session);
    if (raw is! List) {
      return const [];
    }
    final list = raw
        .map(CourseNatureOption.tryFromApi)
        .whereType<CourseNatureOption>()
        .toList();
    list.sort((a, b) => a.rank.compareTo(b.rank));
    return list;
  }

  Future<List<LeaveCourseOption>> fetchEnrolledCourses(
    CjglSession session, {
    required String uid,
    required String natureCode,
  }) async {
    final raw = await _cjgl.postApi(
      _classInfoByUidPath,
      session: session,
      body: {'uid': uid, 'state': 'open', 'nature': natureCode},
    );
    if (raw is! List) {
      return const [];
    }
    return raw
        .map(LeaveCourseOption.tryFromApi)
        .whereType<LeaveCourseOption>()
        .toList();
  }

  Future<String> uploadVoucher(
    CjglSession session,
    LeaveVoucherFile file,
  ) async {
    return _cjgl.uploadFile(
      session: session,
      filename: file.filename,
      bytes: file.bytes,
      mimeType: file.mimeType,
    );
  }

  Future<void> submitLeave(
    CjglSession session,
    LeaveSubmitRequest request,
  ) async {
    await _cjgl.postApi(
      _submitAuditPath,
      session: session,
      body: request.toApiBody(),
    );
  }

  Future<void> deleteLeave(CjglSession session, {required String id}) async {
    await _cjgl.postApi(_cancelLeavePath, session: session, body: {'id': id});
  }

  Future<void> resumeLeave(
    CjglSession session, {
    required String id,
    required String userSid,
  }) async {
    await _cjgl.postApi(
      _resumptionLeavePath,
      session: session,
      body: {'id': id, 'userSid': userSid},
    );
  }
}
