import 'dart:convert';

import '../../core/profile/student_profile.dart';

/// A single display item inside a portrait section (either scalar text or table).
class PortraitField {
  const PortraitField({
    required this.code,
    required this.name,
    required this.isTable,
    this.stringValue = '',
    this.tableHeaders = const {},
    this.tableRows = const [],
  });

  final String code;
  final String name;
  final bool isTable;
  final String stringValue;
  final Map<String, String> tableHeaders;
  final List<Map<String, String>> tableRows;

  bool get hasValue =>
      isTable ? tableRows.isNotEmpty : stringValue.trim().isNotEmpty;

  Map<String, Object?> toJson() => {
    'code': code,
    'name': name,
    'isTable': isTable,
    'stringValue': stringValue,
    'tableHeaders': tableHeaders,
    'tableRows': tableRows,
  };

  static PortraitField? fromApi(Map<String, Object?> map) {
    final name = _str(map['name']);
    final code = _str(map['code']);
    if (name.isEmpty && code.isEmpty) {
      return null;
    }
    final type = _str(map['type']);
    final content = map['content'] is Map
        ? Map<String, Object?>.from(map['content'] as Map)
        : null;
    final contentType = _str(content?['type']);

    if (type == 'table' || contentType == 'table') {
      final headers = _parseHeaders(content?['header']);
      final rows = _parseTableRows(content?['dataList'], headers);
      return PortraitField(
        code: code,
        name: name,
        isTable: true,
        tableHeaders: headers,
        tableRows: rows,
      );
    }

    final val = _str(content?['string']);
    return PortraitField(
      code: code,
      name: name,
      isTable: false,
      stringValue: val,
    );
  }

  static PortraitField? fromCacheJson(Map<String, Object?> map) {
    final name = _str(map['name']);
    final code = _str(map['code']);
    if (name.isEmpty && code.isEmpty) {
      return null;
    }
    final isTable = map['isTable'] == true;
    final headers = _parseHeaders(map['tableHeaders']);
    final rows = _parseTableRows(map['tableRows'], headers);
    return PortraitField(
      code: code,
      name: name,
      isTable: isTable,
      stringValue: _str(map['stringValue']),
      tableHeaders: headers,
      tableRows: rows,
    );
  }
}

/// A logical section in `get_my_portrait` (e.g. 基础信息, 详细信息, 获奖信息).
class PortraitSection {
  const PortraitSection({required this.name, required this.fields});

  final String name;
  final List<PortraitField> fields;

  bool get isSingleTableSection => fields.length == 1 && fields.first.isTable;

  int get nonEmptyCount {
    if (isSingleTableSection) {
      return fields.first.tableRows.length;
    }
    var count = 0;
    for (final f in fields) {
      if (f.isTable) {
        count += f.tableRows.length;
      } else if (f.hasValue) {
        count++;
      }
    }
    return count;
  }

  Map<String, Object?> toJson() => {
    'name': name,
    'fields': [for (final f in fields) f.toJson()],
  };

  static PortraitSection? fromApi(Map<String, Object?> map) {
    final name = _str(map['name']);
    if (name.isEmpty) {
      return null;
    }
    final rawChildren = map['children'];
    final fields = <PortraitField>[];
    if (rawChildren is List) {
      for (final item in rawChildren) {
        if (item is Map) {
          final parsed = PortraitField.fromApi(Map<String, Object?>.from(item));
          if (parsed != null) {
            fields.add(parsed);
          }
        }
      }
    }
    return PortraitSection(name: name, fields: fields);
  }

  static PortraitSection? fromCacheJson(Map<String, Object?> map) {
    final name = _str(map['name']);
    if (name.isEmpty) {
      return null;
    }
    final rawFields = map['fields'];
    final fields = <PortraitField>[];
    if (rawFields is List) {
      for (final item in rawFields) {
        if (item is Map) {
          final parsed = PortraitField.fromCacheJson(
            Map<String, Object?>.from(item),
          );
          if (parsed != null) {
            fields.add(parsed);
          }
        }
      }
    }
    return PortraitSection(name: name, fields: fields);
  }
}

/// Complete student portrait document: core [StudentProfile] + categorized sections.
class PortraitDocument {
  const PortraitDocument({
    required this.profile,
    required this.sections,
    this.portraitCode = 'studentPortrait',
    this.portraitName = '学生画像',
    this.portraitRemark = '',
  });

  final StudentProfile profile;
  final List<PortraitSection> sections;
  final String portraitCode;
  final String portraitName;
  final String portraitRemark;

  Map<String, Object?> toJson() => {
    'profile': profile.toJson(),
    'portraitCode': portraitCode,
    'portraitName': portraitName,
    'portraitRemark': portraitRemark,
    'sections': [for (final s in sections) s.toJson()],
  };

  String encode() => jsonEncode(toJson());

  static PortraitDocument? tryDecode(String? raw) {
    if (raw == null || raw.isEmpty) {
      return null;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return null;
      }
      final map = Map<String, Object?>.from(decoded);
      final profileRaw = map['profile'];
      final profile = profileRaw is Map
          ? StudentProfile.tryDecode(jsonEncode(profileRaw))
          : null;
      if (profile == null) {
        return null;
      }
      final sections = <PortraitSection>[];
      final rawSections = map['sections'];
      if (rawSections is List) {
        for (final item in rawSections) {
          if (item is Map) {
            final parsed = PortraitSection.fromCacheJson(
              Map<String, Object?>.from(item),
            );
            if (parsed != null) {
              sections.add(parsed);
            }
          }
        }
      }
      return PortraitDocument(
        profile: profile,
        sections: sections,
        portraitCode: _str(map['portraitCode']).isEmpty
            ? 'studentPortrait'
            : _str(map['portraitCode']),
        portraitName: _str(map['portraitName']).isEmpty
            ? '学生画像'
            : _str(map['portraitName']),
        portraitRemark: _str(map['portraitRemark']),
      );
    } catch (_) {
      return null;
    }
  }
}

/// Active time window during which students may edit their portrait info.
class EditTimePeriod {
  const EditTimePeriod({this.startTime, this.endTime});

  final DateTime? startTime;
  final DateTime? endTime;

  bool isOpenAt(DateTime now) {
    if (startTime != null && now.isBefore(startTime!)) {
      return false;
    }
    if (endTime != null && now.isAfter(endTime!)) {
      return false;
    }
    return true;
  }

  static EditTimePeriod fromApi(Object? data) {
    if (data is! Map) {
      return const EditTimePeriod();
    }
    final startMs = data['startTime'];
    final endMs = data['endTime'];
    return EditTimePeriod(
      startTime: startMs is num
          ? DateTime.fromMillisecondsSinceEpoch(startMs.toInt())
          : null,
      endTime: endMs is num
          ? DateTime.fromMillisecondsSinceEpoch(endMs.toInt())
          : null,
    );
  }
}

enum EditableFieldKind { text, select, table }

/// One editable field returned by `get_user_edit_info`.
class EditablePortraitField {
  const EditablePortraitField({
    required this.code,
    required this.name,
    required this.kind,
    required this.required,
    this.options = const [],
    this.stringValue = '',
    this.tableHeaders = const {},
    this.tableRows = const [],
  });

  final String code;
  final String name;
  final EditableFieldKind kind;
  final bool required;
  final List<String> options;
  final String stringValue;
  final Map<String, String> tableHeaders;
  final List<Map<String, String>> tableRows;

  EditablePortraitField copyWith({
    String? stringValue,
    List<Map<String, String>>? tableRows,
  }) {
    return EditablePortraitField(
      code: code,
      name: name,
      kind: kind,
      required: required,
      options: options,
      stringValue: stringValue ?? this.stringValue,
      tableHeaders: tableHeaders,
      tableRows: tableRows ?? this.tableRows,
    );
  }

  Map<String, Object?> toSaveEntry() {
    if (kind == EditableFieldKind.table) {
      return {'type': 'table', 'header': tableHeaders, 'dataList': tableRows};
    }
    return {'type': 'string', 'string': stringValue};
  }
}

/// Complete editable form payload for `studentPortraitEdit`.
class EditablePortraitForm {
  const EditablePortraitForm({
    required this.uid,
    required this.name,
    required this.studentDefinedNo,
    required this.portraitCode,
    required this.portraitName,
    required this.portraitRemark,
    required this.fields,
  });

  final String uid;
  final String name;
  final String studentDefinedNo;
  final String portraitCode;
  final String portraitName;
  final String portraitRemark;
  final List<EditablePortraitField> fields;

  Map<String, Object?> toSavePayload() {
    final info = <String, Object?>{};
    for (final field in fields) {
      info[field.code] = field.toSaveEntry();
    }
    return {
      'uid': uid,
      'name': name,
      'studentDefinedNo': studentDefinedNo,
      'portraitCode': portraitCode,
      'portraitName': portraitName,
      'portraitRemark': portraitRemark,
      'scenesCode': 'studentPortraitEdit',
      'bizCode': 'studentPortraitEdit',
      'info': info,
    };
  }

  static EditablePortraitForm fromApi(Map<String, Object?> data) {
    final fields = <EditablePortraitField>[];
    final children = data['children'];
    if (children is List) {
      for (final raw in children) {
        if (raw is! Map) {
          continue;
        }
        final item = Map<String, Object?>.from(raw);
        final code = _str(item['code']);
        final name = _str(item['name']);
        final type = _str(item['type']);
        if (code.isEmpty || type == 'picture') {
          continue;
        }
        final editProps = item['editProperties'] is Map
            ? Map<String, Object?>.from(item['editProperties'] as Map)
            : const <String, Object?>{};
        final required = _str(editProps['editPermissionType']) == 'required';
        final content = item['content'] is Map
            ? Map<String, Object?>.from(item['content'] as Map)
            : const <String, Object?>{};

        if (type == 'table') {
          final headers = _parseHeaders(
            content['header'] ?? editProps['headerOfTable'],
          );
          final rows = _parseTableRows(content['dataList'], headers);
          fields.add(
            EditablePortraitField(
              code: code,
              name: name,
              kind: EditableFieldKind.table,
              required: required,
              tableHeaders: headers,
              tableRows: rows,
            ),
          );
        } else if (_str(editProps['fillInType']) == 'choose') {
          final rawOpts = editProps['options'];
          final options = <String>[
            if (rawOpts is List)
              for (final o in rawOpts)
                if (_str(o).isNotEmpty) _str(o),
          ];
          fields.add(
            EditablePortraitField(
              code: code,
              name: name,
              kind: EditableFieldKind.select,
              required: required,
              options: options,
              stringValue: _str(content['string']),
            ),
          );
        } else {
          fields.add(
            EditablePortraitField(
              code: code,
              name: name,
              kind: EditableFieldKind.text,
              required: required,
              stringValue: _str(content['string']),
            ),
          );
        }
      }
    }

    return EditablePortraitForm(
      uid: _str(data['uid']),
      name: _str(data['name']),
      studentDefinedNo: _str(data['studentDefinedNo']),
      portraitCode: _str(data['portraitCode']).isEmpty
          ? 'studentPortrait'
          : _str(data['portraitCode']),
      portraitName: _str(data['portraitName']).isEmpty
          ? '学生画像'
          : _str(data['portraitName']),
      portraitRemark: _str(data['portraitRemark']),
      fields: fields,
    );
  }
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

Map<String, String> _parseHeaders(Object? raw) {
  final out = <String, String>{};
  if (raw is Map) {
    for (final entry in raw.entries) {
      final k = _str(entry.key);
      final v = _str(entry.value);
      if (k.isNotEmpty && v.isNotEmpty) {
        out[k] = v;
      }
    }
  }
  return out;
}

List<Map<String, String>> _parseTableRows(
  Object? raw,
  Map<String, String> headers,
) {
  final rows = <Map<String, String>>[];
  if (raw is! List) {
    return rows;
  }
  for (final item in raw) {
    if (item is! Map) {
      continue;
    }
    final row = <String, String>{};
    var hasAnyVisibleValue = false;
    for (final entry in item.entries) {
      final k = _str(entry.key);
      final v = _str(entry.value);
      if (k.isNotEmpty) {
        row[k] = v;
        if ((headers.isEmpty || headers.containsKey(k)) && v.isNotEmpty) {
          hasAnyVisibleValue = true;
        }
      }
    }
    if (hasAnyVisibleValue) {
      rows.add(row);
    }
  }
  return rows;
}
