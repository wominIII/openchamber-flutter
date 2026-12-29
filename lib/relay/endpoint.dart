import 'dart:convert';

import 'package:pointycastle/ecc/curves/secp256r1.dart';

/// The host identity is pinned by the QR. Only the host public key, never a
/// pairing secret or an ephemeral session key, belongs in the saved route.
class RelayEndpoint {
  const RelayEndpoint._(this.url, this.serverId, this.publicKey, this.grant);

  static const defaultUrl = 'wss://relay.openchamber.dev/ws';
  final String url, serverId;
  final Map<String, String> publicKey;
  final String? grant;
  String get address => 'relay://$serverId';

  factory RelayEndpoint.compact(String value) {
    final fields = value.split('~');
    if (fields.length < 2) throw const FormatException();
    final key = fields[1];
    final priority = fields.elementAtOrNull(2) ?? '';
    if (priority.isNotEmpty &&
        !RegExp(r'^-?\d+(?:\.\d+)?$').hasMatch(priority)) {
      throw const FormatException();
    }
    final parts = key.split('.');
    final jwk = parts.length == 3 && parts.first == 'u'
        ? _validateKey(parts[1], parts[2])
        : _expand(_decode(key, 33));
    return RelayEndpoint._checked(
      fields.skip(4).join('~'),
      fields[0],
      jwk,
      fields.elementAtOrNull(3),
    );
  }

  factory RelayEndpoint.fromJson(Map json) {
    final key = json['hostEncPubJwk'];
    if (key is! Map ||
        key['kty'] != 'EC' ||
        key['crv'] != 'P-256' ||
        key['x'] is! String ||
        key['y'] is! String ||
        json['serverId'] is! String ||
        json['relayUrl'] is! String) {
      throw const FormatException();
    }
    return RelayEndpoint._checked(
      json['relayUrl'],
      json['serverId'],
      _validateKey(key['x'], key['y']),
      json['grant'],
    );
  }

  factory RelayEndpoint._checked(
    String raw,
    String id,
    Map<String, String> key,
    String? grant,
  ) {
    final url = raw.isEmpty ? defaultUrl : raw;
    final uri = Uri.parse(url);
    if (!RegExp(r'^[A-Za-z0-9_-]{1,256}$').hasMatch(id) ||
        !{'ws', 'wss'}.contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment ||
        uri.port > 65535 ||
        (uri.hasPort && uri.port == 0)) {
      throw const FormatException();
    }
    return RelayEndpoint._(
      url,
      id,
      Map.unmodifiable(key),
      grant == null || grant.isEmpty ? null : grant,
    );
  }

  static List<int> _decode(String value, int length) {
    if (!RegExp(r'^[A-Za-z0-9_-]{43,44}$').hasMatch(value)) {
      throw const FormatException();
    }
    final bytes = base64Url.decode(base64Url.normalize(value));
    if (bytes.length != length) throw const FormatException();
    return bytes;
  }

  static Map<String, String> _validateKey(String x, String y) {
    final xBytes = _decode(x, 32), yBytes = _decode(y, 32);
    final key = _expand([yBytes.last.isOdd ? 3 : 2, ...xBytes]);
    if (key['x'] != x || key['y'] != y) throw const FormatException();
    return key;
  }

  static final _curve = ECCurve_secp256r1().curve;
  static Map<String, String> _expand(List<int> bytes) {
    if (bytes.first != 2 && bytes.first != 3) throw const FormatException();
    try {
      final point = _curve.decodePoint(bytes);
      if (point == null || point.isInfinity) throw const FormatException();
      final full = point.getEncoded(false);
      String component(int start) =>
          base64Url.encode(full.sublist(start, start + 32)).replaceAll('=', '');
      if (full.length != 65 ||
          component(1) !=
              base64Url.encode(bytes.sublist(1)).replaceAll('=', '')) {
        throw const FormatException();
      }
      return {
        'kty': 'EC',
        'crv': 'P-256',
        'x': component(1),
        'y': component(33),
      };
    } catch (_) {
      throw const FormatException('Invalid relay public key');
    }
  }

  Map<String, dynamic> toJson() => {
    'relayUrl': url,
    'serverId': serverId,
    'hostEncPubJwk': publicKey,
  };
}
