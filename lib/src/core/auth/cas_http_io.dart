import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'cas_http.dart';
import 'cas_models.dart';

CasHttpTransport createPlatformCasHttpTransport() => _IoCasHttpTransport();

class _IoCasHttpTransport implements CasHttpTransport {
  _IoCasHttpTransport() : _client = HttpClient();

  final HttpClient _client;

  @override
  bool get isSupported => true;

  @override
  Future<CasHttpResponse> send(CasHttpRequest request) async {
    try {
      final httpRequest = await _client
          .openUrl(request.method, request.uri)
          .timeout(request.timeout);
      httpRequest.followRedirects = false;

      request.headers.forEach((key, value) {
        httpRequest.headers.set(key, value);
      });

      if (request.bodyBytes != null) {
        final bytes = request.bodyBytes!;
        httpRequest.contentLength = bytes.length;
        httpRequest.add(bytes);
      } else if (request.body != null) {
        final bytes = utf8.encode(request.body!);
        httpRequest.contentLength = bytes.length;
        httpRequest.add(bytes);
      }

      final response = await httpRequest.close().timeout(request.timeout);
      final bytes = await response
          .fold<List<int>>(<int>[], (acc, chunk) => acc..addAll(chunk))
          .timeout(request.timeout);
      final body = utf8.decode(bytes, allowMalformed: true);

      final headers = <String, String>{};
      final setCookies = <String>[];
      response.headers.forEach((name, values) {
        final lower = name.toLowerCase();
        if (lower == HttpHeaders.setCookieHeader) {
          setCookies.addAll(values);
        } else if (values.isNotEmpty) {
          headers[lower] = values.join(', ');
        }
      });

      return CasHttpResponse(
        statusCode: response.statusCode,
        uri: request.uri,
        headers: headers,
        body: body,
        setCookies: setCookies,
      );
    } on TimeoutException catch (exc) {
      throw CasNetworkException('请求统一身份认证超时，请检查校园网或网络连接。', exc);
    } on SocketException catch (exc) {
      throw CasNetworkException('无法连接到校园认证服务器，请检查网络连接。', exc);
    } on HttpException catch (exc) {
      throw CasNetworkException('HTTP 请求失败：${exc.message}', exc);
    } catch (exc) {
      throw CasNetworkException('网络请求异常：$exc', exc);
    }
  }

  @override
  void close() {
    _client.close(force: true);
  }
}
