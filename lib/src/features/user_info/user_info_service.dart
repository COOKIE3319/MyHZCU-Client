import '../../core/auth/cas_models.dart';
import '../../core/cjgl/cjgl_client.dart';
import '../../core/profile/student_profile.dart';
import 'user_info_models.dart';

/// API service for 「我的信息」 backed by `cjh52.hzcu.edu.cn/dapi/v2/...`.
class UserInfoService {
  const UserInfoService(this._cjgl);

  final CjglClient _cjgl;

  static const _myPortraitPath =
      '/dapi/v2/model/student_portrait_service/get_my_portrait';
  static const _userByTokenPath =
      '/dapi/v2/relationship/relationship_service/get_user_by_token';
  static const _editTimePeriodPath =
      '/dapi/v2/model/student_portrait_edit_service/get_edit_time_period';
  static const _userEditInfoPath =
      '/dapi/v2/model/student_portrait_edit_service/get_user_edit_info';
  static const _saveEditInfoPath =
      '/dapi/v2/model/student_portrait_edit_service/save_user_edit_info_with_time_limit';

  /// Fetches both `get_my_portrait` and `get_user_by_token` and merges them
  /// into a complete [PortraitDocument] + shared [StudentProfile].
  Future<PortraitDocument> fetchPortrait(CjglSession session) async {
    final results = await Future.wait<Object?>([
      _cjgl.postApi(_myPortraitPath, session: session),
      _cjgl
          .postApi(_userByTokenPath, session: session)
          .catchError((Object _) => null),
    ]);

    final portraitRaw = results[0];
    if (portraitRaw is! Map) {
      throw const CasException('未能获取个人信息');
    }
    final pdata = Map<String, Object?>.from(portraitRaw);
    final userRaw = results[1] is Map
        ? Map<String, Object?>.from(results[1] as Map)
        : const <String, Object?>{};

    final sections = <PortraitSection>[];
    final portraitRoot = pdata['portrait'];
    if (portraitRoot is List) {
      for (final rootItem in portraitRoot) {
        if (rootItem is! Map) {
          continue;
        }
        final children = rootItem['children'];
        if (children is List) {
          for (final sec in children) {
            if (sec is Map) {
              final parsed = PortraitSection.fromApi(
                Map<String, Object?>.from(sec),
              );
              if (parsed != null) {
                sections.add(parsed);
              }
            }
          }
        }
      }
    }

    String findFieldValue(String code) {
      for (final sec in sections) {
        for (final f in sec.fields) {
          if (f.code == code && !f.isTable && f.stringValue.isNotEmpty) {
            return f.stringValue;
          }
        }
      }
      return '';
    }

    final userObj = userRaw['user'] is Map
        ? Map<String, Object?>.from(userRaw['user'] as Map)
        : const <String, Object?>{};
    final buildingObj = userRaw['building'] is Map
        ? Map<String, Object?>.from(userRaw['building'] as Map)
        : const <String, Object?>{};
    final roomObj = userRaw['room'] is Map
        ? Map<String, Object?>.from(userRaw['room'] as Map)
        : const <String, Object?>{};

    final genderFromPortrait = findFieldValue('gender');
    final genderFromToken = _normalizeGender(_str(userObj['gender']));
    final dormBuilding = findFieldValue('dormBuildingName').isNotEmpty
        ? findFieldValue('dormBuildingName')
        : _str(buildingObj['buildingName']);
    final dormRoom = _str(roomObj['roomName']).isNotEmpty
        ? _str(roomObj['roomName'])
        : findFieldValue('dormName');
    final dormBed = _str(roomObj['bed']);

    final profile = StudentProfile(
      uid: _firstNonEmpty([_str(pdata['uid']), _str(userObj['sid'])]),
      studentId: _firstNonEmpty([
        _str(pdata['studentDefinedNo']),
        _str(userObj['userDefinedNo']),
        _str(userObj['userNo']),
      ]),
      name: _firstNonEmpty([_str(pdata['name']), _str(userObj['name'])]),
      gender: _firstNonEmpty([genderFromPortrait, genderFromToken]),
      phone: _firstNonEmpty([_str(pdata['phone']), _str(userObj['phone'])]),
      college: _firstNonEmpty([
        _str(pdata['college']),
        _nestedStr(userRaw['college'], 'name'),
      ]),
      specialty: _firstNonEmpty([
        _str(pdata['specialty']),
        _nestedStr(userRaw['specialty'], 'name'),
      ]),
      grade: _firstNonEmpty([
        _str(pdata['grade']),
        _nestedStr(userRaw['grade'], 'value'),
      ]),
      clazz: _firstNonEmpty([
        _str(pdata['clazz']),
        _nestedStr(userRaw['clazz'], 'clazz'),
      ]),
      educationalSystem: _str(pdata['educationalSystem']),
      teacher: _str(pdata['teacher']),
      counselor: _str(pdata['counselor']),
      dormBuilding: dormBuilding,
      dormRoom: dormRoom,
      dormBed: dormBed,
      dormCounselor: findFieldValue('dormCounselor'),
      photoPath: _firstNonEmpty([
        _str(pdata['photo']),
        _str(userObj['photo']),
        _str(userObj['header']),
      ]),
      schoolRollStatus: _str(userObj['schoolRollStatus']),
      stuType: _str(userObj['stuType']),
      atSchool: userObj['atSchool'] is bool
          ? userObj['atSchool'] as bool
          : null,
      updatedAt: DateTime.now(),
    );

    return PortraitDocument(
      profile: profile,
      sections: sections,
      portraitCode: _str(pdata['portraitCode']).isEmpty
          ? 'studentPortrait'
          : _str(pdata['portraitCode']),
      portraitName: _str(pdata['portraitName']).isEmpty
          ? '学生画像'
          : _str(pdata['portraitName']),
      portraitRemark: _str(pdata['portraitRemark']),
    );
  }

  Future<EditTimePeriod> fetchEditTimePeriod(CjglSession session) async {
    final data = await _cjgl.postApi(_editTimePeriodPath, session: session);
    return EditTimePeriod.fromApi(data);
  }

  Future<EditablePortraitForm> fetchEditableForm(
    CjglSession session, {
    required String uid,
  }) async {
    final data = await _cjgl.postApi(
      _userEditInfoPath,
      session: session,
      body: {
        'scenesCode': 'studentPortraitEdit',
        'bizCode': 'studentPortraitEdit',
        'uid': uid,
      },
    );
    if (data is! Map) {
      throw const CasException('未能获取可编辑字段');
    }
    return EditablePortraitForm.fromApi(Map<String, Object?>.from(data));
  }

  Future<void> saveEditableForm(
    CjglSession session,
    EditablePortraitForm form,
  ) async {
    await _cjgl.postApi(
      _saveEditInfoPath,
      session: session,
      body: form.toSavePayload(),
    );
  }

  static String _normalizeGender(String raw) {
    return switch (raw.toLowerCase()) {
      'boy' || 'male' || 'm' || '1' || '男' => '男',
      'girl' || 'female' || 'f' || '2' || '女' => '女',
      _ => raw,
    };
  }

  static String _firstNonEmpty(List<String> candidates) {
    for (final c in candidates) {
      if (c.isNotEmpty) {
        return c;
      }
    }
    return '';
  }

  static String _nestedStr(Object? obj, String key) {
    if (obj is Map) {
      return _str(obj[key]);
    }
    return '';
  }

  static String _str(Object? value) {
    if (value is String) {
      return value.trim();
    }
    if (value != null) {
      return '$value'.trim();
    }
    return '';
  }
}
