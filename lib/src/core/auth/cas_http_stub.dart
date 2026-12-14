import 'cas_http.dart';
import 'cas_models.dart';

CasHttpTransport createPlatformCasHttpTransport() => _StubCasHttpTransport();

class _StubCasHttpTransport implements CasHttpTransport {
  @override
  bool get isSupported => false;

  @override
  Future<CasHttpResponse> send(CasHttpRequest request) {
    return Future<CasHttpResponse>.error(
      const CasUnsupportedPlatformException(
        '浏览器 Web 端受同源策略限制，无法直连校园统一身份认证。请使用手机或桌面端客户端，或待服务端代理接口上线后使用。',
      ),
    );
  }

  @override
  void close() {}
}
