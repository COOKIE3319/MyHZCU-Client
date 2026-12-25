import 'dart:convert';

import '../auth/cas_client.dart';
import '../auth/cas_http.dart';
import '../auth/cas_models.dart';
import 'jw_models.dart';

/// Reusable ZFSoft 教务系统 (`https://ijw.hzcu.edu.cn`) protocol client backed
/// by a CAS-authenticated [CasServiceSession].
///
/// Mirrors the verified endpoints from `饼干教务` (`zfn_api.py`), intentionally
/// excluding any automated course-sniping logic.
class JwClient {
  const JwClient({this.baseOrigin = defaultBaseOrigin});

  final String baseOrigin;

  static const defaultBaseOrigin = 'https://ijw.hzcu.edu.cn';
  static const ssoEntryUrl = '$defaultBaseOrigin/sso/ddlogin';

  Map<String, String> get _ajaxHeaders => {
    'Referer': '$baseOrigin/xtgl/index_initMenu.html',
    'X-Requested-With': 'XMLHttpRequest',
    'Accept': 'application/json, text/javascript, */*; q=0.01',
  };

  Map<String, String> get _formHeaders => {
    ..._ajaxHeaders,
    'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
  };

  /// Queries exam arrangements for [term] (`year == 0` queries all years).
  Future<List<JwExamItem>> fetchExams(
    CasServiceSession session, {
    required JwAcademicTerm term,
  }) async {
    final uri = Uri.parse(
      '$baseOrigin/kwgl/kscx_cxXsksxxIndex.html?doType=query&gnmkdm=N358105',
    );
    final resp = await session.post(
      uri,
      headers: _formHeaders,
      body: _encodeForm({
        'xnm': term.xnm,
        'xqm': term.xqm,
        '_search': 'false',
        'nd': '${DateTime.now().millisecondsSinceEpoch}',
        'queryModel.showCount': '500',
        'queryModel.currentPage': '1',
        'queryModel.sortName': '',
        'queryModel.sortOrder': 'asc',
        'time': '0',
      }),
    );
    final decoded = _decodeJsonMap(resp);
    final items = decoded['items'];
    if (items is! List) {
      return const [];
    }
    return items.map(JwExamItem.tryFromApi).whereType<JwExamItem>().toList();
  }

  /// Queries course grades for [term] (`year == 0` queries all years).
  Future<List<JwGradeItem>> fetchGrades(
    CasServiceSession session, {
    required JwAcademicTerm term,
  }) async {
    final uri = Uri.parse(
      '$baseOrigin/cjcx/cjcx_cxXsgrcj.html?doType=query&gnmkdm=N305005',
    );
    final resp = await session.post(
      uri,
      headers: _formHeaders,
      body: _encodeForm({
        'xnm': term.xnm,
        'xqm': term.xqm,
        '_search': 'false',
        'nd': '${DateTime.now().millisecondsSinceEpoch}',
        'queryModel.showCount': '500',
        'queryModel.currentPage': '1',
        'queryModel.sortName': '',
        'queryModel.sortOrder': 'asc',
        'time': '0',
      }),
    );
    final decoded = _decodeJsonMap(resp);
    final items = decoded['items'];
    if (items is! List) {
      return const [];
    }
    return items.map(JwGradeItem.tryFromApi).whereType<JwGradeItem>().toList();
  }

  /// Fetches score breakdown (平时/期中/期末) from `cjcx/cjcx_cxCjxqGjh.html`.
  Future<List<JwGradeBreakdownRow>> fetchGradeBreakdown(
    CasServiceSession session, {
    required JwGradeItem item,
  }) async {
    if (item.jxbId.isEmpty || item.year == 0) {
      return const [];
    }
    final term = JwAcademicTerm(year: item.year, term: item.term);
    final uri = Uri.parse(
      '$baseOrigin/cjcx/cjcx_cxCjxqGjh.html?gnmkdm=N305005',
    );
    final resp = await session.post(
      uri,
      headers: _formHeaders,
      body: _encodeForm({
        'jxb_id': item.jxbId,
        'xnm': term.xnm,
        'xqm': term.xqm,
        'kcmc': item.title,
      }),
    );
    _checkHtmlResponse(resp);
    return parseGradeBreakdownHtml(resp.body);
  }

  /// Fetches the current course selection window, round, hidden form fields,
  /// and available block tabs from `xsxk/zzxkyzb_cxZzxkYzbIndex.html`.
  Future<JwSelectionIndex> fetchSelectionIndex(
    CasServiceSession session,
  ) async {
    final uri = Uri.parse(
      '$baseOrigin/xsxk/zzxkyzb_cxZzxkYzbIndex.html'
      '?doType=details&gnmkdm=N253512&layout=default',
    );
    final resp = await session.get(uri, headers: _ajaxHeaders);
    _checkHtmlResponse(resp);
    return parseSelectionIndexHtml(resp.body);
  }

  /// Fetches paginated courses and their teaching classes for [blockCode].
  Future<JwSelectionBlockPage> fetchSelectionBlockCourses(
    CasServiceSession session, {
    required JwSelectionIndex index,
    required String blockCode,
    int page = 1,
    int pageSize = 10,
    JwSelectionFilters filters = const JwSelectionFilters(),
  }) async {
    final block = index.blocks.cast<JwSelectionBlock?>().firstWhere(
      (b) => b!.code == blockCode,
      orElse: () => null,
    );
    if (block == null) {
      throw const CasException('当前选课阶段未开放该板块');
    }

    final headData = Map<String, String>.from(index.headData)
      ..addAll({
        'kklxdm': block.code,
        'kklxmc': block.label,
        'xkkz_id': block.xkkzId,
        'njdm_id': block.njdmId.isNotEmpty
            ? block.njdmId
            : (index.headData['njdm_id'] ?? ''),
        'zyh_id': block.zyhId.isNotEmpty
            ? block.zyhId
            : (index.headData['zyh_id'] ?? ''),
        'xkkz_xh': block.xkkzXh,
      });

    // Step 1: Load block display HTML to merge block-specific hidden fields.
    final displayUri = Uri.parse(
      '$baseOrigin/xsxk/zzxkyzb_cxZzxkYzbDisplay.html?gnmkdm=N253512',
    );
    final displayResp = await session.post(
      displayUri,
      headers: _formHeaders,
      body: _encodeForm({
        'xkkz_id': headData['xkkz_id'] ?? '',
        'xszxzt': headData['xszxzt'] ?? '1',
        'kklxdm': block.code,
        'njdm_id': headData['njdm_id'] ?? '',
        'zyh_id': headData['zyh_id'] ?? '',
        'kspage': '0',
        'jspage': '0',
      }),
    );
    _checkHtmlResponse(displayResp);
    headData.addAll(_parseHiddenInputs(displayResp.body));
    headData['kklxdm'] = block.code;
    headData['xkkz_id'] = block.xkkzId;

    // Step 2: Query course summary list (`tmpList`).
    final kspage = (page - 1) * pageSize + 1;
    final jspage = page * pageSize;
    final filterFields = filters.toFormFields();
    final partData = _buildSelectionRequestData(
      headData,
      extra: {
        'kklxdm': block.code,
        'xkkz_id': block.xkkzId,
        'xkxnm': headData['xkxnm'] ?? '${index.year}',
        'xkxqm':
            headData['xkxqm'] ??
            JwAcademicTerm(year: index.year, term: index.term).xqm,
        'kspage': '$kspage',
        'jspage': '$jspage',
        ...filterFields,
      },
    );
    final partUri = Uri.parse(
      '$baseOrigin/xsxk/zzxkyzb_cxZzxkYzbPartDisplay.html?gnmkdm=N253512',
    );
    final partResp = await session.post(
      partUri,
      headers: _formHeaders,
      body: _encodeForm(partData),
    );
    final partJson = _decodeJsonMap(partResp);
    final rawTmpList = partJson['tmpList'];
    if (rawTmpList is! List || rawTmpList.isEmpty) {
      return JwSelectionBlockPage(
        blockCode: block.code,
        page: page,
        pageSize: pageSize,
        hasMore: false,
        courses: const [],
      );
    }

    final uniqueCourses = <Map<String, Object?>>[];
    final seenCourseKeys = <String>{};
    for (final raw in rawTmpList) {
      if (raw is! Map) {
        continue;
      }
      final map = Map<String, Object?>.from(raw);
      final key =
          '${map['kch_id'] ?? ''}|${map['cxbj'] ?? '0'}|${map['fxbj'] ?? '0'}';
      if (seenCourseKeys.add(key)) {
        uniqueCourses.add(map);
      }
    }

    // Step 3: Fetch teaching classes for each unique course.
    final jxbUri = Uri.parse(
      '$baseOrigin/xsxk/zzxkyzbjk_cxJxbWithKchZzxkYzb.html?gnmkdm=N253512',
    );
    final results = <JwSelectionCourse>[];
    final seenClassKeys = <String>{};

    for (final course in uniqueCourses) {
      final jxbData = _buildSelectionRequestData(
        headData,
        extra: {
          'kklxdm': block.code,
          'xkkz_id': block.xkkzId,
          'xkxnm': headData['xkxnm'] ?? '${index.year}',
          'xkxqm':
              headData['xkxqm'] ??
              JwAcademicTerm(year: index.year, term: index.term).xqm,
          'kch_id': '${course['kch_id'] ?? ''}',
          'cxbj': '${course['cxbj'] ?? '0'}',
          'fxbj': '${course['fxbj'] ?? '0'}',
          ...filterFields,
        },
      );
      final jxbResp = await session.post(
        jxbUri,
        headers: _formHeaders,
        body: _encodeForm(jxbData),
      );
      final jxbList = _decodeJsonList(jxbResp);
      for (final rawClass in jxbList) {
        if (rawClass is! Map) {
          continue;
        }
        final merged = <String, Object?>{
          ...course,
          ...Map<String, Object?>.from(rawClass),
        };
        final classKey =
            '${merged['kch_id'] ?? merged['kch'] ?? ''}|'
            '${merged['do_jxb_id'] ?? ''}|${merged['jxb_id'] ?? ''}';
        if (!seenClassKeys.add(classKey)) {
          continue;
        }
        results.add(
          JwSelectionCourse.fromMergedApi(
            merged,
            headData: headData,
            blockCode: block.code,
          ),
        );
      }
    }

    return JwSelectionBlockPage(
      blockCode: block.code,
      page: page,
      pageSize: pageSize,
      hasMore: rawTmpList.length >= pageSize,
      courses: results,
    );
  }

  /// Queries already-selected courses for [term] (`zzxkyzb_cxZzxkYzbChoosedDisplay`).
  Future<List<JwSelectedCourse>> fetchSelectedCourses(
    CasServiceSession session, {
    required JwAcademicTerm term,
  }) async {
    final uri = Uri.parse(
      '$baseOrigin/xsxk/zzxkyzb_cxZzxkYzbChoosedDisplay.html?gnmkdm=N253512',
    );
    final resp = await session.post(
      uri,
      headers: _formHeaders,
      body: _encodeForm({'xkxnm': term.xnm, 'xkxqm': term.xqm}),
    );
    final rawList = _decodeJsonList(resp);
    return rawList
        .map(
          (e) =>
              JwSelectedCourse.tryFromApi(e, year: term.year, term: term.term),
        )
        .whereType<JwSelectedCourse>()
        .toList();
  }

  /// Queries the student's semester schedule from ZFSoft for the occupancy grid.
  Future<List<JwOccupancyCourse>> fetchOccupancySchedule(
    CasServiceSession session, {
    required JwAcademicTerm term,
  }) async {
    final uri = Uri.parse('$baseOrigin/kbcx/xskbcx_cxXsKb.html?gnmkdm=N2151');
    final resp = await session.post(
      uri,
      headers: _formHeaders,
      body: _encodeForm({'xnm': term.xnm, 'xqm': term.xqm}),
    );
    final decoded = _decodeJsonMap(resp);
    final kbList = decoded['kbList'];
    if (kbList is! List) {
      return const [];
    }
    return kbList
        .map(JwOccupancyCourse.tryFromApi)
        .whereType<JwOccupancyCourse>()
        .toList();
  }

  /// Submits a manual single-course selection request.
  Future<String> selectCourse(
    CasServiceSession session, {
    required String studentId,
    required JwSelectionCourse course,
  }) async {
    final uri = Uri.parse(
      '$baseOrigin/xsxk/zzxkyzbjk_xkBcZyZzxkYzb.html?gnmkdm=N253512',
    );
    final njdm = studentId.length >= 2 ? studentId.substring(0, 2) : '';
    final zyh = studentId.length >= 6 ? studentId.substring(2, 6) : '';
    final fields = <String, String>{
      'jxb_ids': course.doId,
      'kch_id': course.courseId,
      'qz': '0',
      'rwlx': course.rwlx.isNotEmpty ? course.rwlx : '1',
      'rlkz': '0',
      'rlzlkz': '0',
      'sxbj': '1',
      'xxkbj': '0',
      'cxbj': course.cxbj.isNotEmpty ? course.cxbj : '0',
      'xkkz_id': course.xkkzId,
      'xklc': course.xklc,
      'xkxnm': '${course.year}',
      'xkxqm': course.termCode,
      'njdm_id': njdm,
      'zyh_id': zyh,
      'kklxdm': course.kklxdm,
      if (course.classId.isNotEmpty) 'jxb_id': course.classId,
      if (course.jxbzls.isNotEmpty) 'jxbzls': course.jxbzls,
    };
    final resp = await session.post(
      uri,
      headers: _formHeaders,
      body: _encodeForm(fields),
    );
    final decoded = _decodeJsonMap(resp);
    final flag = '${decoded['flag'] ?? ''}';
    if (flag == '1') {
      return '选课成功';
    }
    final msg = '${decoded['msg'] ?? ''}'.trim();
    throw CasException(msg.isNotEmpty ? msg : '选课失败');
  }

  /// Submits a manual course drop/cancel request.
  Future<String> cancelCourse(
    CasServiceSession session, {
    required String doId,
    required String courseId,
    required JwAcademicTerm term,
  }) async {
    final uri = Uri.parse(
      '$baseOrigin/xsxk/zzxkyzb_tuikBcZzxkYzb.html?gnmkdm=N253512',
    );
    final resp = await session.post(
      uri,
      headers: _formHeaders,
      body: _encodeForm({
        'jxb_ids': doId,
        'kch_id': courseId,
        'xkxnm': term.xnm,
        'xkxqm': term.xqm,
      }),
    );
    _checkHtmlResponse(resp);
    final body = resp.body.trim();
    if (RegExp(r'\b1\b').hasMatch(body) || body.contains('"1"')) {
      return '退课成功';
    }
    throw CasException(body.isNotEmpty && body.length < 80 ? body : '退课失败');
  }

  /// Parses `xsxk/zzxkyzb_cxZzxkYzbIndex.html` into a [JwSelectionIndex].
  static JwSelectionIndex parseSelectionIndexHtml(
    String html, {
    DateTime? fallbackNow,
  }) {
    final headData = _parseHiddenInputs(html);
    final blocks = <JwSelectionBlock>[];

    final tabRegex = RegExp(
      r'''<a\b[^>]*role=["']tab["'][^>]*>([\s\S]*?)</a>''',
      caseSensitive: false,
    );
    for (final match in tabRegex.allMatches(html)) {
      final tag = match.group(0)!;
      final label = _stripHtml(match.group(1) ?? '');
      final onclickValue = _extractAttr(tag, 'onclick');
      if (onclickValue == null || onclickValue.isEmpty) {
        continue;
      }
      final args = RegExp(r'''['"]([^'"]*)['"]''')
          .allMatches(onclickValue)
          .map((m) => m.group(1)!.trim())
          .toList();
      if (args.length >= 2 && RegExp(r'^\d{2}$').hasMatch(args[0])) {
        blocks.add(
          JwSelectionBlock(
            code: args[0],
            label: label.isNotEmpty ? label : args[0],
            xkkzId: args[1],
            njdmId: args.length > 2 ? args[2] : (headData['njdm_id'] ?? ''),
            zyhId: args.length > 3 ? args[3] : (headData['zyh_id'] ?? ''),
            xkkzXh: args.length > 4 ? args[4] : '',
          ),
        );
      }
    }

    String? closedNotice;
    if (blocks.isEmpty) {
      final nodataMatch = RegExp(
        r'''<div\b[^>]*class=["'][^"']*\bnodata\b[^"']*["'][^>]*>([\s\S]*?)</div>''',
        caseSensitive: false,
      ).firstMatch(html);
      if (nodataMatch != null) {
        final msg = _stripHtml(nodataMatch.group(1) ?? '');
        if (msg.isNotEmpty) {
          closedNotice = msg;
        }
      }
      closedNotice ??= '当前不属于选课阶段或暂无开放板块';
    }

    final h5Text = RegExp(r'<h5[^>]*>([\s\S]*?)</h5>', caseSensitive: false)
        .allMatches(html)
        .map((m) => _stripHtml(m.group(1) ?? ''))
        .join(' ')
        .replaceAll(RegExp(r'\s+'), '');
    final periodMatch = RegExp(r'(\d{4})[-—]\d{4}学年(?:第)?([12])学期')
        .firstMatch(h5Text);
    if (periodMatch != null) {
      headData['xkxnm'] = periodMatch.group(1)!;
      headData['xkxqm'] = periodMatch.group(2) == '1' ? '3' : '12';
    }
    final roundMatch = RegExp(r'第(\d+)轮').firstMatch(h5Text);
    final round = roundMatch?.group(1) ?? (headData['xklc'] ?? '');

    final fallback = JwAcademicTerm.defaultSelectionForDate(
      fallbackNow ?? DateTime.now(),
    );
    final parsedYear = int.tryParse(headData['xkxnm'] ?? '');
    final parsedTerm = JwAcademicTerm.termFromCode(headData['xkxqm']);
    final hasExplicitTerm = parsedYear != null && parsedTerm > 0;

    return JwSelectionIndex(
      year: parsedYear ?? fallback.year,
      term: parsedTerm > 0 ? parsedTerm : fallback.term,
      round: round,
      headData: headData,
      blocks: blocks,
      closedNotice: closedNotice,
      hasExplicitTerm: hasExplicitTerm,
    );
  }

  /// Parses score breakdown rows from `cjcx/cjcx_cxCjxqGjh.html`.
  static List<JwGradeBreakdownRow> parseGradeBreakdownHtml(String html) {
    final rows = <JwGradeBreakdownRow>[];
    final tbodyMatch = RegExp(
      r'<tbody[^>]*>([\s\S]*?)</tbody>',
      caseSensitive: false,
    ).firstMatch(html);
    final scope = tbodyMatch?.group(1) ?? html;
    final trRegex = RegExp(r'<tr[^>]*>([\s\S]*?)</tr>', caseSensitive: false);
    final tdRegex = RegExp(r'<td[^>]*>([\s\S]*?)</td>', caseSensitive: false);
    for (final tr in trRegex.allMatches(scope)) {
      final cells = tdRegex
          .allMatches(tr.group(1) ?? '')
          .map((m) => _stripHtml(m.group(1) ?? ''))
          .toList();
      if (cells.length >= 3) {
        final name = cells[0];
        if (name.isEmpty || name == '成绩分项') {
          continue;
        }
        rows.add(
          JwGradeBreakdownRow(name: name, ratio: cells[1], score: cells[2]),
        );
      }
    }
    return rows;
  }

  static Map<String, String> _parseHiddenInputs(String html) {
    final map = <String, String>{};
    final inputRegex = RegExp(r'<input\b[^>]*>', caseSensitive: false);
    for (final match in inputRegex.allMatches(html)) {
      final tag = match.group(0)!;
      final type = _extractAttr(tag, 'type')?.toLowerCase();
      if (type != 'hidden') {
        continue;
      }
      final name = _extractAttr(tag, 'name') ?? _extractAttr(tag, 'id');
      if (name != null && name.isNotEmpty) {
        map[name] = _extractAttr(tag, 'value') ?? '';
      }
    }
    return map;
  }

  static Map<String, String> _buildSelectionRequestData(
    Map<String, String> headData, {
    Map<String, String> extra = const {},
  }) {
    const keys = [
      'rwlx',
      'xklc',
      'xkly',
      'bklx_id',
      'sfkkjyxdxnxq',
      'kzkcgs',
      'xqh_id',
      'jg_id',
      'jg_id_1',
      'njdm_id_1',
      'zyh_id_1',
      'gnjkxdnj',
      'zyh_id',
      'zyfx_id',
      'njdm_id',
      'bh_id',
      'bjgkczxbbjwcx',
      'xbm',
      'xslbdm',
      'mzm',
      'xz',
      'ccdm',
      'xsbj',
      'sfkknj',
      'sfkkzy',
      'kzybkxy',
      'sfznkx',
      'zdkxms',
      'sfkxq',
      'bhbcyxkjxb',
      'sfkcfx',
      'bbhzxjxb',
      'kkbk',
      'kkbkdj',
      'bklbkcj',
      'sfkgbcx',
      'sfrxtgkcxd',
      'xkkz_xh',
      'tykczgxdcs',
      'xkxnm',
      'xkxqm',
      'kklxdm',
      'zxgbxkkg',
      'xkkz_id',
      'rlkz',
      'cdrlkz',
      'xkzgbj',
      'xkxskcgskg',
      'rlzlkz',
      'jxbzcxskg',
      'cxbj',
      'fxbj',
      'txbsfrl',
    ];
    final data = <String, String>{};
    for (final key in keys) {
      final value = headData[key];
      if (value != null) {
        data[key] = value;
      }
    }
    if (headData['jxbzbkg'] == '1') {
      data['jxbzb'] = headData['jxbzb'] ?? '';
    }
    if (headData['jxbzhkg'] == '1') {
      data['zh'] = headData['zh'] ?? '';
    }
    data.addAll(extra);
    if (!data.containsKey('jg_id') && headData.containsKey('jg_id_1')) {
      data['jg_id'] = headData['jg_id_1']!;
    }
    return data;
  }

  static void _checkHtmlResponse(CasHttpResponse resp) {
    if (resp.statusCode == 429) {
      throw const CasException('教务查询受限，请稍后再试');
    }
    if (resp.statusCode == 401 || resp.statusCode == 403) {
      throw const CasSessionExpiredException('教务会话已过期');
    }
    if (resp.statusCode != 200) {
      throw CasNetworkException('教务系统响应异常（HTTP ${resp.statusCode}）');
    }
    if (_looksLikeJwLogin(resp.body)) {
      throw const CasSessionExpiredException('教务会话已过期');
    }
  }

  static Map<String, Object?> _decodeJsonMap(CasHttpResponse resp) {
    _checkHtmlResponse(resp);
    try {
      final decoded = jsonDecode(resp.body);
      if (decoded is Map) {
        return Map<String, Object?>.from(decoded);
      }
    } catch (_) {
      throw const CasException('教务系统返回格式异常');
    }
    throw const CasException('教务系统返回格式异常');
  }

  static List<Object?> _decodeJsonList(CasHttpResponse resp) {
    _checkHtmlResponse(resp);
    try {
      final decoded = jsonDecode(resp.body);
      if (decoded is List) {
        return decoded;
      }
    } catch (_) {
      throw const CasException('教务系统返回格式异常');
    }
    throw const CasException('教务系统返回格式异常');
  }

  static bool _looksLikeJwLogin(String body) {
    return body.contains('<h5>用户登录</h5>') ||
        body.contains('login_slogin.html') ||
        body.contains('id="fm1"');
  }

  static String _encodeForm(Map<String, String> fields) {
    return fields.entries
        .map(
          (e) =>
              '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}',
        )
        .join('&');
  }

  static String? _extractAttr(String tag, String attrName) {
    final m = RegExp(
      '''\\b$attrName\\s*=\\s*(?:"([^"]*)"|'([^']*)')''',
      caseSensitive: false,
    ).firstMatch(tag);
    if (m == null) {
      return null;
    }
    return m.group(1) ?? m.group(2);
  }

  static String _stripHtml(String raw) {
    return raw
        .replaceAll(RegExp(r'<[^>]*>'), '')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}
