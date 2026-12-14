import 'dart:convert';

/// Known HZCU CAS endpoints and downstream service URLs.
final class CasServices {
  CasServices._();

  static const casLoginUrl = 'http://ca.hzcu.edu.cn/cas/login';
  static const myHzcuPortal = 'http://my.hzcu.edu.cn/pc/index.html';
}

/// Active CAS TGT session issued after authenticating against `ca.hzcu.edu.cn`.
class CasSession {
  const CasSession({
    required this.username,
    required this.tgcCookieName,
    required this.tgcValue,
    required this.issuedAt,
    required this.expiresAt,
  });

  final String username;
  final String tgcCookieName;
  final String tgcValue;
  final DateTime issuedAt;
  final DateTime expiresAt;

  bool get isExpired => isExpiredAt(DateTime.now());

  bool isExpiredAt(DateTime now) => !now.isBefore(expiresAt);

  Duration remainingAt(DateTime now) {
    final diff = expiresAt.difference(now);
    return diff.isNegative ? Duration.zero : diff;
  }

  String get cookieHeader => '$tgcCookieName=$tgcValue';

  Map<String, Object?> toJson() => {
    'username': username,
    'tgcCookieName': tgcCookieName,
    'tgcValue': tgcValue,
    'issuedAt': issuedAt.toUtc().toIso8601String(),
    'expiresAt': expiresAt.toUtc().toIso8601String(),
  };

  String encode() => jsonEncode(toJson());

  static CasSession? tryDecode(String? raw) {
    if (raw == null || raw.isEmpty) {
      return null;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, Object?>) {
        return null;
      }
      final username = decoded['username'];
      final tgcCookieName = decoded['tgcCookieName'];
      final tgcValue = decoded['tgcValue'];
      final issuedAtRaw = decoded['issuedAt'];
      final expiresAtRaw = decoded['expiresAt'];
      if (username is! String ||
          tgcCookieName is! String ||
          tgcValue is! String ||
          issuedAtRaw is! String ||
          expiresAtRaw is! String) {
        return null;
      }
      if (username.isEmpty || tgcCookieName.isEmpty || tgcValue.isEmpty) {
        return null;
      }
      return CasSession(
        username: username,
        tgcCookieName: tgcCookieName,
        tgcValue: tgcValue,
        issuedAt: DateTime.parse(issuedAtRaw).toLocal(),
        expiresAt: DateTime.parse(expiresAtRaw).toLocal(),
      );
    } catch (_) {
      return null;
    }
  }
}

/// Hidden fields and cipher key parsed from the CAS login HTML page.
class CasLoginPageContext {
  const CasLoginPageContext({
    required this.formAction,
    required this.aesKey,
    required this.lt,
    required this.execution,
    required this.eventId,
    required this.validTime,
  });

  final String formAction;
  final String aesKey;
  final String lt;
  final String execution;
  final String eventId;
  final String validTime;
}

/// A single-use CAS Service Ticket (`ST-...`) bound to a target service URL.
class CasServiceTicket {
  const CasServiceTicket({
    required this.serviceUrl,
    required this.ticket,
    required this.ticketUrl,
  });

  final String serviceUrl;
  final String ticket;
  final Uri ticketUrl;
}

/// Result of authenticating into CAS with username and password.
class CasLoginOutcome {
  const CasLoginOutcome({
    required this.session,
    required this.statusCode,
    required this.finalUrl,
    required this.cookies,
    this.serviceTicket,
  });

  final CasSession session;
  final int statusCode;
  final Uri finalUrl;
  final Map<String, String> cookies;
  final CasServiceTicket? serviceTicket;
}

/// Result of redeeming a Service Ticket on a target campus platform.
class CasServiceAuthResult {
  const CasServiceAuthResult({
    required this.ticket,
    required this.finalUrl,
    required this.statusCode,
    required this.body,
    required this.cookies,
  });

  final CasServiceTicket ticket;
  final Uri finalUrl;
  final int statusCode;
  final String body;
  final Map<String, String> cookies;
}

/// Base exception for CAS authentication and ticket exchange failures.
class CasException implements Exception {
  const CasException(this.message, [this.cause]);

  final String message;
  final Object? cause;

  @override
  String toString() => 'CasException: $message';
}

class CasNetworkException extends CasException {
  const CasNetworkException(super.message, [super.cause]);
}

class CasPageParseException extends CasException {
  const CasPageParseException(super.message, [super.cause]);
}

class CasAuthException extends CasException {
  const CasAuthException(super.message, [super.cause]);
}

class CasSessionExpiredException extends CasException {
  const CasSessionExpiredException(super.message, [super.cause]);
}

class CasUnsupportedPlatformException extends CasException {
  const CasUnsupportedPlatformException(super.message, [super.cause]);
}
