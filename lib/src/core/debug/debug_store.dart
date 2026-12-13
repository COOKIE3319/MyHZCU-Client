import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../auth/cas_http.dart';
import '../auth/cas_models.dart';

const _developerModeKey = 'debug.developer_mode';
const _debugConfigKey = 'debug.config';
const debugPreferenceKeys = {_developerModeKey, _debugConfigKey};

/// Runtime-adjustable configuration exposed inside the Developer Mode overlay.
class DebugConfig {
  const DebugConfig({
    this.unlockTapCount = 10,
    this.unlockHintStartTap = 5,
    this.casLoginUrl = CasServices.casLoginUrl,
    this.portalOrigin = 'http://my.hzcu.edu.cn',
    this.httpTimeoutSeconds = 15,
    this.tgtLifetimeHours = 8,
    this.bubbleOpacity = 0.9,
  });

  /// Total consecutive taps on 「版本号」 required to enable Developer Mode (6–30).
  final int unlockTapCount;

  /// Tap index at which countdown hints start appearing (0 = never show hints;
  /// default 5 with unlockTapCount 10 shows hints on taps 5..9, i.e. last 5).
  final int unlockHintStartTap;

  final String casLoginUrl;
  final String portalOrigin;
  final int httpTimeoutSeconds;
  final int tgtLifetimeHours;
  final double bubbleOpacity;

  Duration get httpTimeout => Duration(seconds: httpTimeoutSeconds);
  Duration get tgtLifetime => Duration(hours: tgtLifetimeHours);

  String get portalEntryUrl {
    final base = portalOrigin.endsWith('/')
        ? portalOrigin.substring(0, portalOrigin.length - 1)
        : portalOrigin;
    return '$base/pc/index.html';
  }

  DebugConfig copyWith({
    int? unlockTapCount,
    int? unlockHintStartTap,
    String? casLoginUrl,
    String? portalOrigin,
    int? httpTimeoutSeconds,
    int? tgtLifetimeHours,
    double? bubbleOpacity,
  }) {
    final nextTapCount = (unlockTapCount ?? this.unlockTapCount).clamp(6, 30);
    final nextHintStart = (unlockHintStartTap ?? this.unlockHintStartTap).clamp(
      0,
      nextTapCount,
    );
    return DebugConfig(
      unlockTapCount: nextTapCount,
      unlockHintStartTap: nextHintStart,
      casLoginUrl: casLoginUrl ?? this.casLoginUrl,
      portalOrigin: portalOrigin ?? this.portalOrigin,
      httpTimeoutSeconds: (httpTimeoutSeconds ?? this.httpTimeoutSeconds).clamp(
        3,
        60,
      ),
      tgtLifetimeHours: (tgtLifetimeHours ?? this.tgtLifetimeHours).clamp(
        1,
        24,
      ),
      bubbleOpacity: (bubbleOpacity ?? this.bubbleOpacity).clamp(0.3, 1.0),
    );
  }

  Map<String, Object?> toJson() => {
    'unlockTapCount': unlockTapCount,
    'unlockHintStartTap': unlockHintStartTap,
    'casLoginUrl': casLoginUrl,
    'portalOrigin': portalOrigin,
    'httpTimeoutSeconds': httpTimeoutSeconds,
    'tgtLifetimeHours': tgtLifetimeHours,
    'bubbleOpacity': bubbleOpacity,
  };

  String encode() => jsonEncode(toJson());

  static DebugConfig decodeOrDefault(String? raw) {
    if (raw == null || raw.isEmpty) {
      return const DebugConfig();
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return const DebugConfig();
      }
      final base = const DebugConfig();
      return base.copyWith(
        unlockTapCount: decoded['unlockTapCount'] is int
            ? decoded['unlockTapCount'] as int
            : null,
        unlockHintStartTap: decoded['unlockHintStartTap'] is int
            ? decoded['unlockHintStartTap'] as int
            : null,
        casLoginUrl: decoded['casLoginUrl'] is String
            ? decoded['casLoginUrl'] as String
            : null,
        portalOrigin: decoded['portalOrigin'] is String
            ? decoded['portalOrigin'] as String
            : null,
        httpTimeoutSeconds: decoded['httpTimeoutSeconds'] is int
            ? decoded['httpTimeoutSeconds'] as int
            : null,
        tgtLifetimeHours: decoded['tgtLifetimeHours'] is int
            ? decoded['tgtLifetimeHours'] as int
            : null,
        bubbleOpacity: decoded['bubbleOpacity'] is num
            ? (decoded['bubbleOpacity'] as num).toDouble()
            : null,
      );
    } catch (_) {
      return const DebugConfig();
    }
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is DebugConfig &&
            other.unlockTapCount == unlockTapCount &&
            other.unlockHintStartTap == unlockHintStartTap &&
            other.casLoginUrl == casLoginUrl &&
            other.portalOrigin == portalOrigin &&
            other.httpTimeoutSeconds == httpTimeoutSeconds &&
            other.tgtLifetimeHours == tgtLifetimeHours &&
            other.bubbleOpacity == bubbleOpacity;
  }

  @override
  int get hashCode => Object.hash(
    unlockTapCount,
    unlockHintStartTap,
    casLoginUrl,
    portalOrigin,
    httpTimeoutSeconds,
    tgtLifetimeHours,
    bubbleOpacity,
  );
}

class DebugNetworkRecord {
  const DebugNetworkRecord({
    required this.id,
    required this.timestamp,
    required this.method,
    required this.url,
    required this.durationMs,
    this.statusCode,
    this.requestHeaders = const {},
    this.requestBody,
    this.responseHeaders = const {},
    this.responseBody,
    this.error,
  });

  final int id;
  final DateTime timestamp;
  final String method;
  final String url;
  final int durationMs;
  final int? statusCode;
  final Map<String, String> requestHeaders;
  final String? requestBody;
  final Map<String, String> responseHeaders;
  final String? responseBody;
  final String? error;

  bool get isSuccess =>
      error == null && statusCode != null && statusCode! < 400;
}

class DebugLogEntry {
  const DebugLogEntry({
    required this.timestamp,
    required this.tag,
    required this.message,
  });

  final DateTime timestamp;
  final String tag;
  final String message;
}

class DebugState {
  const DebugState({
    this.developerMode = false,
    this.panelOpen = false,
    this.config = const DebugConfig(),
    this.networkRecords = const [],
    this.logs = const [],
  });

  final bool developerMode;
  final bool panelOpen;
  final DebugConfig config;
  final List<DebugNetworkRecord> networkRecords;
  final List<DebugLogEntry> logs;

  DebugState copyWith({
    bool? developerMode,
    bool? panelOpen,
    DebugConfig? config,
    List<DebugNetworkRecord>? networkRecords,
    List<DebugLogEntry>? logs,
  }) {
    return DebugState(
      developerMode: developerMode ?? this.developerMode,
      panelOpen: panelOpen ?? this.panelOpen,
      config: config ?? this.config,
      networkRecords: networkRecords ?? this.networkRecords,
      logs: logs ?? this.logs,
    );
  }
}

final debugProvider = NotifierProvider<DebugController, DebugState>(
  DebugController.new,
);

class DebugController extends Notifier<DebugState> {
  static const _maxNetworkRecords = 80;
  static const _maxLogs = 160;
  int _nextRecordId = 1;

  @override
  DebugState build() {
    final prefs = ref.watch(appearancePreferencesProvider);
    final enabled = prefs?.getBool(_developerModeKey) ?? false;
    final config = DebugConfig.decodeOrDefault(
      prefs?.getString(_debugConfigKey),
    );
    return DebugState(developerMode: enabled, config: config);
  }

  Future<void> setDeveloperMode(bool enabled) async {
    state = state.copyWith(
      developerMode: enabled,
      panelOpen: enabled ? state.panelOpen : false,
    );
    await _saveBool(_developerModeKey, enabled);
  }

  Future<void> updateConfig(DebugConfig config) async {
    state = state.copyWith(config: config);
    await _saveString(_debugConfigKey, config.encode());
  }

  Future<void> resetConfig() async {
    const defaults = DebugConfig();
    state = state.copyWith(config: defaults);
    await _saveString(_debugConfigKey, defaults.encode());
  }

  void openPanel() {
    if (!state.developerMode) {
      return;
    }
    state = state.copyWith(panelOpen: true);
  }

  void closePanel() {
    state = state.copyWith(panelOpen: false);
  }

  void togglePanel() {
    if (!state.developerMode) {
      return;
    }
    state = state.copyWith(panelOpen: !state.panelOpen);
  }

  void recordNetwork({
    required String method,
    required String url,
    required int durationMs,
    int? statusCode,
    Map<String, String> requestHeaders = const {},
    String? requestBody,
    Map<String, String> responseHeaders = const {},
    String? responseBody,
    String? error,
  }) {
    final record = DebugNetworkRecord(
      id: _nextRecordId++,
      timestamp: DateTime.now(),
      method: method,
      url: url,
      durationMs: durationMs,
      statusCode: statusCode,
      requestHeaders: requestHeaders,
      requestBody: _sanitizeRequestBody(requestBody),
      responseHeaders: responseHeaders,
      responseBody: _truncateBody(responseBody),
      error: error,
    );
    final updated = [record, ...state.networkRecords];
    if (updated.length > _maxNetworkRecords) {
      updated.removeRange(_maxNetworkRecords, updated.length);
    }
    state = state.copyWith(networkRecords: updated);
  }

  void log(String tag, String message) {
    final entry = DebugLogEntry(
      timestamp: DateTime.now(),
      tag: tag,
      message: message,
    );
    final updated = [entry, ...state.logs];
    if (updated.length > _maxLogs) {
      updated.removeRange(_maxLogs, updated.length);
    }
    state = state.copyWith(logs: updated);
  }

  void clearNetwork() {
    state = state.copyWith(networkRecords: const []);
  }

  void clearLogs() {
    state = state.copyWith(logs: const []);
  }

  void clearAll() {
    state = state.copyWith(networkRecords: const [], logs: const []);
  }

  Future<void> _saveBool(String key, bool value) async {
    try {
      await ref.read(appearancePreferencesProvider)?.setBool(key, value);
    } catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack),
      );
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

  static String? _sanitizeRequestBody(String? body) {
    if (body == null || body.isEmpty) {
      return body;
    }
    return body.replaceAll(RegExp(r'(password=)[^&]*'), r'$1***');
  }

  static String? _truncateBody(String? body) {
    if (body == null || body.length <= 20000) {
      return body;
    }
    return '${body.substring(0, 20000)}\n... (truncated ${body.length} chars)';
  }
}

/// Wraps any [CasHttpTransport] to capture request/response metadata into
/// [DebugController] for the in-app floating debugger.
class ObservingCasHttpTransport implements CasHttpTransport {
  ObservingCasHttpTransport({required this.inner, required this.onRecord});

  final CasHttpTransport inner;
  final void Function({
    required String method,
    required String url,
    required int durationMs,
    int? statusCode,
    Map<String, String> requestHeaders,
    String? requestBody,
    Map<String, String> responseHeaders,
    String? responseBody,
    String? error,
  })
  onRecord;

  @override
  bool get isSupported => inner.isSupported;

  @override
  Future<CasHttpResponse> send(CasHttpRequest request) async {
    final watch = Stopwatch()..start();
    try {
      final response = await inner.send(request);
      watch.stop();
      final allHeaders = <String, String>{
        ...response.headers,
        if (response.setCookies.isNotEmpty)
          'set-cookie': response.setCookies.join('\n'),
      };
      onRecord(
        method: request.method,
        url: request.uri.toString(),
        durationMs: watch.elapsedMilliseconds,
        statusCode: response.statusCode,
        requestHeaders: request.headers,
        requestBody: request.body,
        responseHeaders: allHeaders,
        responseBody: response.body,
      );
      return response;
    } catch (exc) {
      watch.stop();
      onRecord(
        method: request.method,
        url: request.uri.toString(),
        durationMs: watch.elapsedMilliseconds,
        requestHeaders: request.headers,
        requestBody: request.body,
        error: exc.toString(),
      );
      rethrow;
    }
  }

  @override
  void close() => inner.close();
}
