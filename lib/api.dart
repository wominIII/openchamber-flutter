import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'relay/endpoint.dart';
import 'relay/transport.dart';

class ApiException implements Exception {
  const ApiException(this.status, [this.message = '']);
  final int status;
  final String message;
  @override
  String toString() =>
      message.isEmpty ? 'HTTP $status' : 'HTTP $status · $message';
}

String normalizeUrl(String raw) {
  final input = raw.trim();
  if (input.isEmpty || RegExp(r'[\s\\]').hasMatch(input)) {
    throw const FormatException();
  }
  final url = Uri.parse(input.contains('://') ? input : 'http://$input');
  if (!{'http', 'https'}.contains(url.scheme) ||
      url.host.isEmpty ||
      url.userInfo.isNotEmpty ||
      url.port < 1 ||
      url.port > 65535) {
    throw const FormatException();
  }
  return url
      .toString()
      .split(RegExp('[?#]'))
      .first
      .replaceFirst(RegExp(r'/+$'), '');
}

Map<String, String> proxyHeaders(Map<String, String> source) {
  final result = <String, String>{};
  for (final field in source.entries) {
    final name = field.key.trim().toLowerCase(), value = field.value.trim();
    if (value.isEmpty && name.isEmpty) continue;
    if (!RegExp(r"^[!#$%&'*+.^_`|~0-9a-z-]+$").hasMatch(name) ||
        !RegExp(r'^[\x20-\x7E\xA0-\xFF]+$').hasMatch(value) ||
        const {
          'host',
          'authorization',
          'connection',
          'transfer-encoding',
          'content-length',
          'upgrade',
          'proxy-authorization',
        }.contains(name)) {
      throw const FormatException('header');
    }
    result[name] = value;
  }
  return result;
}

dynamic _decode(String data) => jsonDecode(data);

class OcSocket {
  OcSocket._(this.stream, this.add, this.close, this._isOpen);
  final Stream<dynamic> stream;
  final void Function(dynamic) add;
  final Future<void> Function() close;
  final bool Function() _isOpen;
  bool get isOpen => _isOpen();
}

typedef _Response = ({int status, String? mime, Stream<List<int>> body});

/// Owns one endpoint. A switch disposes its event stream and all open requests.
class OcApi {
  OcApi(
    String url, {
    String token = '',
    Map<String, String> headers = const {},
    RelayEndpoint? fallback,
  }) : baseUrl = normalizeUrl(url),
       _token = token,
       _fallback = fallback,
       headers = proxyHeaders(headers);
  OcApi.relay(RelayEndpoint route, {String token = ''})
    : baseUrl = route.address,
      _token = token,
      headers = const {},
      _relay = _transport(route);

  static RelayTransport _transport(RelayEndpoint route) => RelayTransport(
    relayUrl: route.url,
    serverId: route.serverId,
    hostEncPubJwk: route.publicKey,
    grant: route.grant,
  );
  final String baseUrl;
  String _token;
  String get token => _token;
  RelayEndpoint? _fallback;
  RelayTransport? _relay;
  bool get viaRelay => _relay != null;

  /// Adopt the authenticated tunnel instead of opening a second connection
  /// immediately after pairing. A direct endpoint must pass the identity probe
  /// before a saved token is attached or a relay fallback becomes available.
  void authenticated(String token, {RelayEndpoint? fallback}) {
    _token = token;
    if (!viaRelay && headers.isEmpty) _fallback = fallback;
  }

  final Map<String, String> headers;
  final HttpClient _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 8)
    ..idleTimeout = const Duration(seconds: 25);
  bool _closed = false;
  final _sockets = <WebSocket>{};
  Uri _uri(String path, Map<String, String>? query) {
    if (!path.startsWith('/') || path.startsWith('//')) {
      throw const FormatException('path');
    }
    final url = Uri.parse(viaRelay ? path : '$baseUrl$path');
    return query == null || query.isEmpty
        ? url
        : url.replace(queryParameters: {...url.queryParameters, ...query});
  }

  Map<String, String> _auth(String path, Map<String, String>? query) {
    final directory = query?['directory'];
    return {
      ...headers,
      if (token.isNotEmpty && path != '/health')
        'authorization': 'Bearer $token',
      if (directory != null && directory.isNotEmpty) ...{
        'x-opencode-directory': Uri.encodeComponent(directory),
        'x-opencode-directory-encoding': 'uri',
      },
    };
  }

  Future<_Response> _open(
    String method,
    String path,
    Map<String, String>? query,
    Object? data, {
    bool stream = false,
  }) async {
    if (_closed) throw const ApiException(0, 'Disconnected');
    if (!viaRelay) {
      try {
        return await _direct(method, path, query, data, stream);
      } catch (e) {
        // A read can move from Wi-Fi to the pinned relay. Never replay a write.
        if (_closed ||
            _fallback == null ||
            method != 'GET' ||
            !(e is SocketException ||
                e is HttpException ||
                e is TimeoutException)) {
          rethrow;
        }
        _relay ??= _transport(_fallback!);
      }
    }
    final response = await _relay!.request(
      method,
      _uri(path, query).toString(),
      headers: {
        ..._auth(path, query),
        'accept': stream
            ? 'text/event-stream'
            : 'application/json, text/plain, */*',
        if (stream) 'cache-control': 'no-cache',
        if (data != null) 'content-type': 'application/json; charset=utf-8',
      },
      body: data == null ? null : utf8.encode(jsonEncode(data)),
      timeout: Duration(seconds: path.startsWith('/api/') ? 45 : 15),
    );
    final mime = response.headers.entries
        .where((h) => h.key.toLowerCase() == 'content-type')
        .firstOrNull
        ?.value
        .split(';')
        .first
        .trim()
        .toLowerCase();
    return (status: response.statusCode, mime: mime, body: response.body);
  }

  Future<_Response> _direct(
    String method,
    String path,
    Map<String, String>? query,
    Object? data,
    bool stream,
  ) async {
    final request = await _client.openUrl(method, _uri(path, query));
    request.followRedirects = false;
    _auth(path, query).forEach(request.headers.set);
    request.headers.set(
      'accept',
      stream ? 'text/event-stream' : 'application/json, text/plain, */*',
    );
    if (stream) request.headers.set('cache-control', 'no-cache');
    if (data != null) {
      request.headers.contentType = ContentType.json;
      request.add(utf8.encode(jsonEncode(data)));
    }
    final response = await request.close().timeout(
      Duration(seconds: path.startsWith('/api/') ? 45 : 8),
      onTimeout: () {
        request.abort();
        throw TimeoutException('Connection timeout');
      },
    );
    return (
      status: response.statusCode,
      mime: response.headers.contentType?.mimeType,
      body: response,
    );
  }

  Future<dynamic> _call(
    String method,
    String path,
    Map<String, String>? query,
    Object? data,
  ) async {
    final res = await _open(method, path, query, data);
    final text = await res.body
        .transform(utf8.decoder)
        .timeout(
          Duration(
            seconds: path.startsWith('/api/')
                ? 45
                : viaRelay
                ? 15
                : 8,
          ),
        )
        .join();
    if (res.status < 200 || res.status >= 300) {
      throw ApiException(res.status);
    }
    if (path == '/api/fs/read' && res.mime == 'text/plain') {
      return text;
    }
    if (text.trim().isEmpty) return null;
    if (res.mime == 'text/html') {
      throw const ApiException(502, 'Expected OpenChamber API');
    }
    if (res.mime?.contains('json') == true ||
        text.startsWith('{') ||
        text.startsWith('[')) {
      return text.length < 65536
          ? jsonDecode(text)
          : await compute(_decode, text);
    }
    return text;
  }

  Future<dynamic> get(String path, {Map<String, String>? query}) =>
      _call('GET', path, query, null);
  Future<dynamic> post(
    String path, {
    Object? body,
    Map<String, String>? query,
  }) => _call('POST', path, query, body);
  Future<dynamic> put(
    String path, {
    Object? body,
    Map<String, String>? query,
  }) => _call('PUT', path, query, body);
  Future<dynamic> patch(
    String path, {
    Object? body,
    Map<String, String>? query,
  }) => _call('PATCH', path, query, body);
  Future<dynamic> delete(
    String path, {
    Object? body,
    Map<String, String>? query,
  }) => _call('DELETE', path, query, body);

  Stream<String> events(String path, {Map<String, String>? query}) async* {
    final response = await _open('GET', path, query, null, stream: true);
    if (response.status != 200 || response.mime != 'text/event-stream') {
      await response.body.listen(null).cancel();
      throw ApiException(response.status, 'Invalid event stream');
    }
    final data = <String>[];
    await for (final line
        in response.body
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .timeout(const Duration(seconds: 70))) {
      if (line.isEmpty && data.isNotEmpty) {
        yield data.join('\n');
        data.clear();
      } else if (line.startsWith('data:')) {
        data.add(line.substring(line.startsWith('data: ') ? 6 : 5));
      }
    }
    if (data.isNotEmpty) yield data.join('\n');
  }

  Future<OcSocket> socket(String path, {Map<String, String>? query}) async {
    if (_closed) throw const ApiException(0, 'Disconnected');
    if (viaRelay) {
      // WS open frames cannot carry arbitrary headers. As on the official
      // client, use only a short-lived URL ticket inside the encrypted tunnel.
      final ticket = await post('/auth/url-token');
      final value = ticket is Map ? ticket['token'] : null;
      if (value is! String || value.isEmpty) throw const ApiException(401);
      final uri = _uri(path, {...?query, 'oc_url_token': value});
      final ws = await _relay!.socket(uri.toString());
      return OcSocket._(ws.stream, ws.add, ws.close, () => ws.isOpen);
    }
    final u = _uri(path, query);
    final ws = await WebSocket.connect(
      u.replace(scheme: u.scheme == 'https' ? 'wss' : 'ws').toString(),
      headers: _auth(path, query),
      customClient: _client,
    );
    if (_closed) {
      await ws.close();
      throw const ApiException(0, 'Disconnected');
    }
    _sockets.add(ws);
    ws.done.then(
      (_) => _sockets.remove(ws),
      onError: (Object _) => _sockets.remove(ws),
    );
    return OcSocket._(ws, ws.add, () async {
      await ws.close();
    }, () => ws.readyState == WebSocket.open);
  }

  void close() {
    if (_closed) return;
    _closed = true;
    for (final ws in _sockets) {
      unawaited(ws.close());
    }
    _sockets.clear();
    _relay?.close();
    _client.close(force: true);
  }
}
