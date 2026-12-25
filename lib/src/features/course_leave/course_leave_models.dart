import 'dart:typed_data';

/// Summary item returned by `get_my_apply_ask_for_leave_base_list`.
class LeaveRecordSummary {
  const LeaveRecordSummary({
    required this.id,
    required this.wfdId,
    required this.title,
    required this.courseName,
    required this.leaveType,
    required this.state,
    required this.stateName,
    required this.status,
    required this.statusName,
    required this.flowCode,
    required this.flowName,
    required this.flowStateCode,
    required this.flowStateName,
    this.createTime,
    this.className = '',
    this.collegeName = '',
  });

  final String id;
  final String wfdId;
  final String title;
  final String courseName;
  final String leaveType;
  final String state;
  final String stateName;
  final String status;
  final String statusName;
  final String flowCode;
  final String flowName;
  final String flowStateCode;
  final String flowStateName;
  final DateTime? createTime;
  final String className;
  final String collegeName;

  static const batchFlowCode = 'askForLeaveBatchForZucc';

  bool get isBatch => flowCode == batchFlowCode;
  bool get isCancelledStatus => status == 'cancelled';
  bool get isApproved => state == 'agreed' || flowStateCode == 'ended';
  bool get isRejected => state == 'rejected' || state == 'refused';
  bool get isPending =>
      !isRejected &&
      (flowStateCode == 'running' ||
          flowStateCode == 'approving' ||
          state == 'approving' ||
          stateName.contains('审核中') ||
          stateName.contains('待审核'));

  String get displayTitle =>
      title.isNotEmpty ? title : (courseName.isNotEmpty ? courseName : '课程请假');

  static LeaveRecordSummary? tryFromApi(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final map = Map<String, Object?>.from(raw);
    final id = _str(map['id']);
    if (id.isEmpty) {
      return null;
    }
    return LeaveRecordSummary(
      id: id,
      wfdId: _str(map['wfdId']),
      title: _str(map['title']),
      courseName: _str(map['courseName']),
      leaveType: _str(map['leaveType']),
      state: _str(map['state']),
      stateName: _firstNonEmpty([
        _str(map['stateName']),
        _str(map['flowStateName']),
      ]),
      status: _str(map['status']),
      statusName: _str(map['statusName']),
      flowCode: _str(map['flowCode']),
      flowName: _str(map['flowName']),
      flowStateCode: _str(map['flowStateCode']),
      flowStateName: _str(map['flowStateName']),
      createTime: parseLeaveDateTime(map['createTime']),
      className: _str(map['className']),
      collegeName: _str(map['collegeName']),
    );
  }
}

/// Paginated response wrapper for `get_my_apply_ask_for_leave_base_list`.
class LeaveRecordPage {
  const LeaveRecordPage({
    required this.records,
    required this.pageNum,
    required this.pageSize,
    required this.total,
  });

  final List<LeaveRecordSummary> records;
  final int pageNum;
  final int pageSize;
  final int total;

  bool get hasMore => records.length >= pageSize;
}

/// Approval workflow timeline node from `find_flow_all_approve_data`.
class LeaveFlowNode {
  const LeaveFlowNode({
    required this.id,
    required this.code,
    required this.name,
    required this.executors,
    this.startTime,
    this.finishTime,
    this.result = '',
    this.remark = '',
  });

  final String id;
  final String code;
  final String name;
  final List<String> executors;
  final DateTime? startTime;
  final DateTime? finishTime;
  final String result;
  final String remark;

  bool get isFinished => finishTime != null || result.isNotEmpty;

  static LeaveFlowNode? tryFromApi(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final map = Map<String, Object?>.from(raw);
    final executors = <String>[];
    final rawExec = map['executors'];
    if (rawExec is List) {
      for (final item in rawExec) {
        if (item is Map) {
          final uname = _str(item['username']);
          if (uname.isNotEmpty) {
            executors.add(uname);
          }
        }
      }
    }
    return LeaveFlowNode(
      id: _str(map['id']),
      code: _str(map['code']),
      name: _str(map['name']),
      executors: executors,
      startTime: parseLeaveDateTime(map['startTime']),
      finishTime: parseLeaveDateTime(map['finishTime']),
      result: _str(map['result']),
      remark: _str(map['remark']),
    );
  }
}

/// Full leave record detail returned by `get_ask_for_leave_detail`.
class LeaveRecordDetail {
  const LeaveRecordDetail({
    required this.id,
    required this.wfdId,
    required this.flowCode,
    required this.status,
    required this.courseName,
    required this.userName,
    required this.leaveType,
    required this.reason,
    required this.canCancel,
    required this.askForLeaveFlowType,
    required this.askForLeaveFlowTypeName,
    required this.approveStateName,
    this.beginTime,
    this.endTime,
    this.pictureVoucher = '',
    this.natureCode = '',
    this.clazzName = '',
    this.batchFileToken = '',
    this.flowNodes = const [],
  });

  final String id;
  final String wfdId;
  final String flowCode;
  final String status;
  final String courseName;
  final String userName;
  final String leaveType;
  final String reason;
  final bool canCancel;
  final String askForLeaveFlowType;
  final String askForLeaveFlowTypeName;
  final String approveStateName;
  final DateTime? beginTime;
  final DateTime? endTime;
  final String pictureVoucher;
  final String natureCode;
  final String clazzName;
  final String batchFileToken;
  final List<LeaveFlowNode> flowNodes;

  bool get isBatch => flowCode == LeaveRecordSummary.batchFlowCode;

  /// Matches `LeaveStudentDetails` manual resumption condition:
  /// `askForLeaveFlowType == 'ended' && status != 'cancelled' && !isBatch && now in [beginTime, endTime]`.
  bool canManualResumeAt(DateTime now) {
    if (isBatch || status == 'cancelled' || askForLeaveFlowType != 'ended') {
      return false;
    }
    if (beginTime == null || endTime == null) {
      return false;
    }
    return !now.isBefore(beginTime!) && !now.isAfter(endTime!);
  }

  LeaveRecordDetail copyWith({List<LeaveFlowNode>? flowNodes}) {
    return LeaveRecordDetail(
      id: id,
      wfdId: wfdId,
      flowCode: flowCode,
      status: status,
      courseName: courseName,
      userName: userName,
      leaveType: leaveType,
      reason: reason,
      canCancel: canCancel,
      askForLeaveFlowType: askForLeaveFlowType,
      askForLeaveFlowTypeName: askForLeaveFlowTypeName,
      approveStateName: approveStateName,
      beginTime: beginTime,
      endTime: endTime,
      pictureVoucher: pictureVoucher,
      natureCode: natureCode,
      clazzName: clazzName,
      batchFileToken: batchFileToken,
      flowNodes: flowNodes ?? this.flowNodes,
    );
  }

  static LeaveRecordDetail fromApi(
    Map<String, Object?> map, {
    required String fallbackId,
    required String flowCode,
    required String status,
  }) {
    return LeaveRecordDetail(
      id: _firstNonEmpty([_str(map['id']), fallbackId]),
      wfdId: _str(map['wfdId']),
      flowCode: flowCode,
      status: status,
      courseName: _str(map['courseName']),
      userName: _str(map['userName']),
      leaveType: _str(map['leaveType']),
      reason: _str(map['reason']),
      canCancel: map['cancel'] == true,
      askForLeaveFlowType: _str(map['askForLeaveFlowType']),
      askForLeaveFlowTypeName: _str(map['askForLeaveFlowTypeName']),
      approveStateName: _str(map['approveStateName']),
      beginTime: parseLeaveDateTime(map['beginTime']),
      endTime: parseLeaveDateTime(map['endTime']),
      pictureVoucher: _str(map['pictureVoucher']),
      natureCode: _str(map['natureCode']),
      clazzName: _str(map['clazzName']),
      batchFileToken: _str(map['batchFileToken']),
    );
  }
}

/// Course nature option returned by `get_course_nature_list`
/// (e.g. `S200006` 文化课 / `S200007` 实践教育).
class CourseNatureOption {
  const CourseNatureOption({
    required this.code,
    required this.content,
    this.rank = 0,
  });

  final String code;
  final String content;
  final int rank;

  /// Per `CourseChosen` (`m = l === "S200007"`), 实践教育 only allows picking 1 course.
  bool get isSingleSelect => code == 'S200007';

  static CourseNatureOption? tryFromApi(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final map = Map<String, Object?>.from(raw);
    final code = _str(map['code']);
    final content = _str(map['content']);
    if (code.isEmpty || content.isEmpty) {
      return null;
    }
    final rankRaw = map['rank'];
    return CourseNatureOption(
      code: code,
      content: content,
      rank: rankRaw is num ? rankRaw.toInt() : 0,
    );
  }
}

class LeaveTeacherInfo {
  const LeaveTeacherInfo({required this.teaName, this.teaUserDefinedNo});

  final String teaName;
  final String? teaUserDefinedNo;

  Map<String, Object?> toSubmitJson() => {
    'teaName': teaName,
    if (teaUserDefinedNo != null && teaUserDefinedNo!.isNotEmpty)
      'teaUserDefinedNO': teaUserDefinedNo,
  };
}

/// Enrolled or manually-entered course selected for leave submission.
class LeaveCourseOption {
  const LeaveCourseOption({
    required this.cid,
    required this.className,
    required this.teaName,
    this.teachers = const [],
    this.collegeName = '',
    this.natureCode = '',
    this.isManual = false,
  });

  final String cid;
  final String className;
  final String teaName;
  final List<LeaveTeacherInfo> teachers;
  final String collegeName;
  final String natureCode;
  final bool isManual;

  String get displayLabel =>
      teaName.isNotEmpty ? '$className - $teaName' : className;

  Map<String, Object?> toSubmitJson() {
    final teacherList = teachers.isNotEmpty
        ? teachers.map((t) => t.toSubmitJson()).toList()
        : (teaName.isNotEmpty
              ? [LeaveTeacherInfo(teaName: teaName).toSubmitJson()]
              : <Map<String, Object?>>[]);
    return {
      'courseSid': isManual ? '' : (int.tryParse(cid) ?? cid),
      'name': className,
      'teachers': teacherList,
    };
  }

  static LeaveCourseOption? tryFromApi(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final map = Map<String, Object?>.from(raw);
    final cid = _str(map['cid']);
    final className = _str(map['className']);
    if (cid.isEmpty || className.isEmpty) {
      return null;
    }
    final teachers = <LeaveTeacherInfo>[];
    final rawTeachers = map['teacherInfoList'];
    if (rawTeachers is List) {
      for (final item in rawTeachers) {
        if (item is Map) {
          final name = _str(item['teaName']);
          final no = _str(item['teaUserDefinedNO']);
          if (name.isNotEmpty) {
            teachers.add(
              LeaveTeacherInfo(
                teaName: name,
                teaUserDefinedNo: no.isEmpty ? null : no,
              ),
            );
          }
        }
      }
    }
    final teaName = _firstNonEmpty([
      _str(map['teaName']),
      if (teachers.isNotEmpty) teachers.map((t) => t.teaName).join('、'),
    ]);
    return LeaveCourseOption(
      cid: cid,
      className: className,
      teaName: teaName,
      teachers: teachers,
      collegeName: _str(map['collegeName']),
      natureCode: _str(map['natureCode']),
    );
  }
}

/// Student applicant metadata from `get_user_by_token` required by `submit_audit`.
class LeaveApplicantInfo {
  const LeaveApplicantInfo({
    required this.userSid,
    required this.userDefinedNo,
    required this.userName,
    required this.classId,
    required this.className,
    required this.tel,
  });

  final String userSid;
  final String userDefinedNo;
  final String userName;
  final String classId;
  final String className;
  final String tel;

  static LeaveApplicantInfo? tryFromUserByToken(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final map = Map<String, Object?>.from(raw);
    final userObj = map['user'] is Map
        ? Map<String, Object?>.from(map['user'] as Map)
        : const <String, Object?>{};
    final clazzObj = map['clazz'] is Map
        ? Map<String, Object?>.from(map['clazz'] as Map)
        : const <String, Object?>{};
    final sid = _str(userObj['sid']);
    if (sid.isEmpty) {
      return null;
    }
    return LeaveApplicantInfo(
      userSid: sid,
      userDefinedNo: _firstNonEmpty([
        _str(userObj['userDefinedNo']),
        _str(userObj['userNo']),
      ]),
      userName: _str(userObj['name']),
      classId: _str(clazzObj['sid']),
      className: _str(clazzObj['clazz']),
      tel: _str(userObj['phone']),
    );
  }
}

/// Local voucher image selected by the user before upload to `/oss/multi_upload`.
class LeaveVoucherFile {
  const LeaveVoucherFile({
    required this.filename,
    required this.bytes,
    this.mimeType = 'image/jpeg',
  });

  final String filename;
  final Uint8List bytes;
  final String mimeType;
}

/// Complete payload sent to `/dapi/v2/school_manager/ask_for_leave_for_zucc_service/submit_audit`.
class LeaveSubmitRequest {
  const LeaveSubmitRequest({
    required this.applicant,
    required this.beginTime,
    required this.endTime,
    required this.leaveType,
    required this.reason,
    required this.courses,
    required this.natureCode,
    this.pictureVoucher,
    this.createTime,
  });

  final LeaveApplicantInfo applicant;
  final DateTime beginTime;
  final DateTime endTime;
  final String leaveType;
  final String reason;
  final List<LeaveCourseOption> courses;
  final String natureCode;
  final String? pictureVoucher;
  final DateTime? createTime;

  Map<String, Object?> toApiBody() {
    final startFloor = DateTime(
      beginTime.year,
      beginTime.month,
      beginTime.day,
      beginTime.hour,
      beginTime.minute,
    );
    final endFloor = DateTime(
      endTime.year,
      endTime.month,
      endTime.day,
      endTime.hour,
      endTime.minute,
    );
    final items = <String, Object?>{
      'userSid': applicant.userSid,
      'userDefinedNo': applicant.userDefinedNo,
      'userName': applicant.userName,
      'classId': applicant.classId,
      'className': applicant.className,
      'tel': applicant.tel,
      'beginTime': startFloor.millisecondsSinceEpoch,
      'endTime': endFloor.millisecondsSinceEpoch,
      if (pictureVoucher != null && pictureVoucher!.isNotEmpty)
        'pictureVoucher': pictureVoucher,
      'reason': reason.trim(),
      'courseList': courses.map((c) => c.toSubmitJson()).toList(),
      'leaveType': leaveType,
      'parentsTel': '',
      'createTime': (createTime ?? DateTime.now()).millisecondsSinceEpoch,
      'natureCode': natureCode,
    };
    return {'items': items};
  }
}

/// Parses either `"YYYY-MM-DD HH:mm:ss"`, ISO-8601 strings, or epoch millis.
DateTime? parseLeaveDateTime(Object? raw) {
  if (raw == null) {
    return null;
  }
  if (raw is num) {
    return DateTime.fromMillisecondsSinceEpoch(raw.toInt());
  }
  if (raw is String) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return null;
    }
    final normalized = trimmed.contains(' ') && !trimmed.contains('T')
        ? trimmed.replaceFirst(' ', 'T')
        : trimmed;
    return DateTime.tryParse(normalized)?.toLocal();
  }
  return null;
}

String formatLeaveDateTime(DateTime? dt) {
  if (dt == null) {
    return '暂无';
  }
  final y = dt.year.toString().padLeft(4, '0');
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  final hh = dt.hour.toString().padLeft(2, '0');
  final mm = dt.minute.toString().padLeft(2, '0');
  return '$y-$m-$d $hh:$mm';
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
