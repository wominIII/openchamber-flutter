part of 'transport.dart';

// Private Relay v1. A connection owns exactly one of these in its wire isolate.
// Only the public hello is retransmitted. Reconnecting creates fresh keys.
final class _RelayCipher {
  _RelayCipher(this.hello, this._sendKey, this._receiveKey, this._ivPrefix);

  final String hello;
  final KeyParameter _sendKey, _receiveKey;
  final Uint8List _ivPrefix;
  int _sent = 0, _received = 0;

  static String _encode(List<int> bytes) =>
      base64Url.encode(bytes).replaceAll('=', '');

  static Uint8List _coordinate(Object? value) {
    if (value is! String || !RegExp(r'^[\w-]{43}$').hasMatch(value)) {
      throw const FormatException();
    }
    final bytes = base64Url.decode('$value=');
    if (bytes.length != 32 || _encode(bytes) != value) {
      throw const FormatException();
    }
    return bytes;
  }

  static ECPublicKey _import(
    ECDomainParameters domain,
    Map<String, dynamic> jwk,
  ) {
    if (jwk['kty'] != 'EC' || jwk['crv'] != 'P-256') {
      throw const FormatException();
    }
    final x = _coordinate(jwk['x']);
    final y = _coordinate(jwk['y']);
    // PointyCastle's compressed decoder validates the point on P-256. Check
    // the full Y coordinate as well, since a compressed point only carries its parity.
    final point = domain.curve.decodePoint([2 | (y.last & 1), ...x]);
    if (point == null ||
        point.isInfinity ||
        _encode(point.getEncoded(false).sublist(33)) != jwk['y']) {
      throw const FormatException();
    }
    return ECPublicKey(point, domain);
  }

  factory _RelayCipher.create(Map<String, dynamic> hostJwk) {
    final domain = ECCurve_prime256v1();
    final host = _import(domain, hostJwk);
    final random = Random.secure();
    final seed = Uint8List(32);
    for (var i = 0; i < seed.length; i++) {
      seed[i] = random.nextInt(256);
    }
    final rng = FortunaRandom()..seed(KeyParameter(seed));
    final generator = ECKeyGenerator()
      ..init(ParametersWithRandom(ECKeyGeneratorParameters(domain), rng));
    final pair = generator.generateKeyPair();
    final public = pair.publicKey.Q!.getEncoded(false);
    final nonce = rng.nextBytes(16);
    // No batch or flowControl flags. Each WebSocket message holds one frame.
    final hello = jsonEncode({
      't': 'hello',
      'v': 1,
      'clientPubJwk': {
        'kty': 'EC',
        'crv': 'P-256',
        'x': _encode(public.sublist(1, 33)),
        'y': _encode(public.sublist(33)),
      },
      'nonce': _encode(nonce),
    });
    final agreement = ECDHBasicAgreement()..init(pair.privateKey);
    var value = agreement.calculateAgreement(host);
    // WebCrypto deriveBits(..., 256) includes all leading zero bytes.
    final secret = Uint8List(32);
    for (var i = secret.length - 1; i >= 0; i--) {
      secret[i] = value.toUnsigned(8).toInt();
      value >>= 8;
    }
    final keys = Uint8List(64);
    final hkdf = HKDFKeyDerivator(SHA256Digest())
      ..init(
        HkdfParameters(
          secret,
          keys.length,
          nonce,
          utf8.encode('openchamber-relay-v1'),
        ),
      );
    hkdf.deriveKey(null, 0, keys, 0);
    secret.fillRange(0, secret.length, 0);
    final result = _RelayCipher(
      hello,
      KeyParameter(keys.sublist(0, 32)),
      KeyParameter(keys.sublist(32)),
      rng.nextBytes(4),
    );
    keys.fillRange(0, keys.length, 0);
    return result;
  }

  Uint8List _gcm(bool encrypt, Uint8List iv, Uint8List input) {
    final key = encrypt ? _sendKey : _receiveKey;
    final cipher = GCMBlockCipher(AESEngine())
      ..init(encrypt, AEADParameters(key, 128, iv, Uint8List(0)));
    return cipher.process(input);
  }

  Uint8List encrypt(Uint8List plaintext) {
    if (plaintext.length > _maxPlaintext || _sent == 0x7fffffffffffffff) {
      throw const FormatException();
    }
    final packet = Uint8List(13 + plaintext.length + 16)..[0] = 1;
    packet.setAll(1, _ivPrefix);
    ByteData.sublistView(packet).setUint64(5, ++_sent);
    final iv = Uint8List.sublistView(packet, 1, 13);
    packet.setAll(13, _gcm(true, iv, plaintext));
    return packet;
  }

  Uint8List decrypt(Uint8List packet) {
    if (packet.length < 29 ||
        packet.length > _maxPlaintext + 29 ||
        packet[0] != 1) {
      throw const FormatException();
    }
    final counter = ByteData.sublistView(packet).getUint64(5);
    if (counter <= 0 || counter != _received + 1) throw const FormatException();
    final iv = Uint8List.sublistView(packet, 1, 13);
    final plaintext = _gcm(false, iv, Uint8List.sublistView(packet, 13));
    _received = counter;
    return plaintext;
  }
}
