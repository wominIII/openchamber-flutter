import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'api.dart';
import 'relay/endpoint.dart';

class Machine {
  factory Machine(
    String address, {
    String label = '',
    String token = '',
    Map<String, String> headers = const {},
    String? serverId,
    RelayEndpoint? relay,
    List<String> directUrls = const [],
  }) {
    final useRelay = relay != null && address == relay.address;
    final url = useRelay ? address : normalizeUrl(address);
    if (relay != null &&
        (headers.isNotEmpty ||
            (serverId != null && serverId != relay.serverId))) {
      throw const FormatException();
    }
    final routes = <String>{
      if (!useRelay) url,
      ...directUrls.map(normalizeUrl),
    };
    final name = label.trim().isNotEmpty
        ? label.trim()
        : useRelay
        ? 'OpenChamber'
        : Uri.parse(url).authority;
    return Machine._(
      url,
      name,
      token,
      proxyHeaders(headers),
      serverId ?? relay?.serverId,
      relay,
      List.unmodifiable(routes),
    );
  }
  Machine._(
    this.url,
    this.label,
    this.token,
    this.headers,
    this.serverId,
    this.relay,
    this.directUrls,
  );
  final String url, label, token;
  final String? serverId;
  final Map<String, String> headers;
  final RelayEndpoint? relay;
  final List<String> directUrls;
  bool get viaRelay => url == relay?.address;
  bool sameMachine(Machine? other) =>
      other != null &&
      (url == other.url ||
          (serverId != null &&
              serverId == other.serverId &&
              (relay != null || other.relay != null)));
  factory Machine.fromJson(Map<String, dynamic> json) => Machine(
    json['url'],
    label: json['label'],
    token: json['token'] ?? '',
    headers: Map<String, String>.from(json['headers'] ?? {}),
    serverId: json['serverId'],
    relay: json['relay'] == null ? null : RelayEndpoint.fromJson(json['relay']),
    directUrls: List<String>.from(json['directUrls'] ?? const []),
  );
  Map<String, dynamic> toJson() => {
    'url': url,
    'label': label,
    'token': token,
    'headers': headers,
    'serverId': serverId,
    if (relay != null) 'relay': relay!.toJson(),
    if (directUrls.isNotEmpty) 'directUrls': directUrls,
  };
  Machine authenticated(String key, {String? id, String? name}) => Machine(
    url,
    label: name ?? label,
    token: key,
    headers: headers,
    serverId: id ?? serverId,
    relay: relay,
    directUrls: directUrls,
  );
  Machine route(String address) => Machine(
    address,
    label: label,
    token: token,
    headers: headers,
    serverId: serverId,
    relay: relay,
    directUrls: directUrls,
  );

  // A host can move to a new LAN address. Only learn LAN candidates from the
  // pinned server, retain existing HTTPS tunnels, and never replace the key.
  Machine withCandidates(Object? report) {
    if (relay == null ||
        report is! Map ||
        report['serverId'] != relay!.serverId) {
      return this;
    }
    final entries = report['candidates'];
    if (entries is! List) return this;
    final updated = <String>{};
    for (final entry in entries) {
      if (entry is! Map || entry['type'] != 'lan') continue;
      final raw = entry['url'];
      if (raw is! String ||
          !RegExp('^https?://', caseSensitive: false).hasMatch(raw)) {
        continue;
      }
      try {
        updated.add(normalizeUrl(raw));
      } on FormatException {
        continue;
      }
    }
    if (updated.isEmpty) return this;
    updated.addAll(directUrls.where((url) => url.startsWith('https://')));
    if (updated.join('\n') == directUrls.join('\n')) return this;
    return Machine(
      viaRelay || updated.contains(url) ? url : updated.first,
      label: label,
      token: token,
      serverId: serverId,
      relay: relay,
      directUrls: updated.toList(),
    );
  }

  OcApi open() => viaRelay
      ? OcApi.relay(relay!, token: token)
      : OcApi(url, token: token, headers: headers, fallback: relay);
}

class MachineStore {
  static const _storage = FlutterSecureStorage();
  static const _key = 'oc.machines.v1';
  Future<List<Machine>> read() async {
    final raw = await _storage.read(key: _key);
    if (raw == null) return [];
    return (jsonDecode(raw) as List).map((m) => Machine.fromJson(m)).toList();
  }

  Future<void> write(List<Machine> machines) => _storage.write(
    key: _key,
    value: jsonEncode(machines.map((m) => m.toJson()).toList()),
  );
  Future<String> deviceId() async {
    const key = 'oc.device';
    final old = await _storage.read(key: key);
    if (old != null) return old;
    final random = Random.secure();
    final id = base64Url.encode(List.generate(24, (_) => random.nextInt(256)));
    await _storage.write(key: key, value: id);
    return id;
  }
}

class Pairing {
  const Pairing(this.candidates, {this.id, this.secret, this.label});
  final List<Machine> candidates;
  final String? id, secret, label;

  factory Pairing.parse(String code) {
    try {
      return Pairing._parse(code);
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException();
    }
  }

  factory Pairing._parse(String code) {
    final value = code.trim();
    if (value.length > 32768) throw const FormatException();
    final uri = Uri.parse(value);
    if (uri.scheme == 'http' || uri.scheme == 'https') {
      return Pairing([Machine(value)]);
    }
    if (uri.scheme != 'openchamber' || uri.host != 'connect') {
      throw const FormatException();
    }
    final q = uri.queryParametersAll;
    String? single(String key) => q[key]?.single;
    String? id, secret, label, identity;
    final links = <({String url, double priority})>[];
    void direct(String url, [num? priority]) {
      if (!RegExp('^https?://', caseSensitive: false).hasMatch(url) ||
          priority?.isFinite == false) {
        throw const FormatException();
      }
      links.add((
        url: normalizeUrl(url),
        priority: priority?.toDouble() ?? 100,
      ));
    }

    Map<String, String> headers = {};
    DateTime? expiry;
    RelayEndpoint? relay;
    if (single('v') == '3') {
      if (q.keys.any(
        (key) =>
            !const {'v', 'i', 's', 'n', 'e', 'f', 'l', 't', 'r'}.contains(key),
      )) {
        throw const FormatException();
      }
      id = single('i');
      secret = single('s');
      label = single('n');
      final time = single('e');
      if (time != null) {
        expiry = DateTime.fromMillisecondsSinceEpoch(
          int.parse(time, radix: 36),
        );
      }
      for (final key in ['l', 't']) {
        for (final item in q[key] ?? const <String>[]) {
          final match = RegExp(r'^(-?\d+(?:\.\d+)?)!').firstMatch(item);
          direct(
            item.substring(match?.end ?? 0),
            match == null ? null : double.parse(match[1]!),
          );
        }
      }
      if (q.containsKey('r')) {
        relay = RelayEndpoint.compact(single('r')!);
        identity = relay.serverId;
      }
    } else if (single('v') == '2') {
      final raw = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(single('p') ?? ''))),
      );
      if (raw is! Map || raw['v'] != 2) throw const FormatException();
      id = raw['pairingId'];
      secret = raw['secret'];
      label = raw['label'];
      identity = raw['serverId'];
      if (raw['expiresAt'] != null) expiry = DateTime.parse(raw['expiresAt']);
      for (final c in raw['candidates'] as List) {
        if (c['type'] == 'lan' || c['type'] == 'tunnel') {
          direct(c['url'], c['priority']);
        }
        if (c['type'] == 'relay') {
          if (relay != null) throw const FormatException();
          relay = RelayEndpoint.fromJson(c);
          identity ??= relay.serverId;
          if (identity != relay.serverId) throw const FormatException();
        }
      }
      if (raw['headers'] != null) {
        if (links.length != 1 || relay != null) throw const FormatException();
        headers = proxyHeaders(Map<String, String>.from(raw['headers']));
      }
    } else {
      throw const FormatException();
    }
    if (id == null || id.isEmpty || secret == null || secret.isEmpty) {
      throw const FormatException();
    }
    if (expiry != null && !expiry.isAfter(DateTime.now())) {
      throw const FormatException('expired');
    }
    if (links.isEmpty && relay == null) throw const FormatException();
    links.sort((a, b) {
      final order = a.priority.compareTo(b.priority);
      if (order != 0) return order;
      int rank(String url) => url.startsWith('https://') ? 0 : 1;
      return rank(a.url).compareTo(rank(b.url));
    });
    final directUrls = links.map((item) => item.url).toSet().toList();
    return Pairing(
      [
        for (final url in [...directUrls, if (relay != null) relay.address])
          Machine(
            url,
            label: label ?? '',
            headers: headers,
            serverId: identity,
            relay: relay,
            directUrls: directUrls,
          ),
      ],
      id: id,
      secret: secret,
      label: label,
    );
  }
}

class NeedsPassword implements Exception {
  const NeedsPassword(this.machine);
  final Machine machine;
}

class Connector {
  Connector(this.store);
  final MachineStore store;
  Future<Map<String, String>> _device() async => {
    'clientLabel': 'OpenChamber Mobile',
    'clientKind': 'mobile',
    'devicePlatform': 'android',
    'dedupeKey': 'mobile:${await store.deviceId()}',
  };
  Future<Machine> connect(
    Machine target, {
    String? password,
    Pairing? pairing,
  }) async {
    final session = await establish(
      target,
      password: password,
      pairing: pairing,
    );
    session.api.close();
    return session.machine;
  }

  Future<({Machine machine, OcApi api})> establish(
    Machine target, {
    String? password,
    Pairing? pairing,
  }) async {
    final routes =
        pairing?.candidates ??
        [
          for (final url in target.directUrls) target.route(url),
          if (target.relay != null) target.route(target.relay!.address),
        ];
    final (:machine, :api) = await _probe(routes);
    // Authenticate only the winning route. In particular, never spend a
    // one-shot pairing secret twice after an ambiguous network error.
    try {
      api.authenticated(machine.token);
      final result = await _authenticate(api, machine, password, pairing);
      api.authenticated(result.token, fallback: result.relay);
      return (machine: result, api: api);
    } catch (_) {
      api.close();
      rethrow;
    }
  }

  Future<({Machine machine, OcApi api})> _probe(List<Machine> routes) async {
    if (routes.isEmpty) throw const ApiException(503);
    final winner = Completer<({Machine machine, OcApi api})>();
    final pending = <OcApi>{};
    final direct = routes.where((r) => !r.viaRelay).toList();
    final relay = routes.where((r) => r.viaRelay).firstOrNull;
    var remaining = direct.length + (relay == null ? 0 : 1);
    Object? relayError;
    Future<void> probe(Machine route) async {
      OcApi? client;
      try {
        client = route.viaRelay
            ? OcApi.relay(route.relay!)
            : OcApi(route.url, headers: route.headers);
        pending.add(client);
        final timeout = route.viaRelay
            ? 15000
            : routes.length > 1
            ? 2500
            : 8000;
        final health = await client
            .get('/health')
            .timeout(Duration(milliseconds: timeout));
        if (health is! Map) throw const ApiException(502);
        final id = health['serverId'] as String?;
        if (route.serverId != null &&
            route.serverId != id &&
            !(route.viaRelay && id == null)) {
          throw const ApiException(409);
        }
        if (winner.isCompleted) return;
        final verified = route.authenticated(route.token, id: id);
        pending.remove(client);
        winner.complete((machine: verified, api: client));
      } catch (e, stack) {
        if (route.viaRelay) relayError = e;
        if (--remaining == 0 && !winner.isCompleted) {
          winner.completeError(relayError ?? e, stack);
        }
      } finally {
        if (client != null && pending.remove(client)) client.close();
      }
    }

    // Match the mobile client's head start without serially waiting for every
    // stale LAN address. No broker connection on a fast home network.
    Timer? timer;
    var started = false;
    void startRelay() {
      if (relay == null || winner.isCompleted || started) return;
      started = true;
      unawaited(probe(relay));
    }

    Future<void> tryDirect() async {
      for (final candidate in direct) {
        if (winner.isCompleted) return;
        await probe(candidate);
      }
      startRelay();
    }

    if (relay != null && direct.isNotEmpty) {
      timer = Timer(const Duration(milliseconds: 1500), startRelay);
    }
    unawaited(tryDirect());
    try {
      return await winner.future;
    } finally {
      timer?.cancel();
      for (final client in pending) {
        client.close();
      }
      pending.clear();
    }
  }

  Future<Machine> _authenticate(
    OcApi client,
    Machine verified,
    String? password,
    Pairing? pairing,
  ) async {
    if (pairing?.id != null || password != null) {
      final redeem = pairing?.id != null;
      final credentials = await client.post(
        redeem ? '/api/client-auth/pairing/redeem' : '/auth/session',
        body: {
          ...await _device(),
          if (redeem) ...{
            'deviceName': 'OpenChamber Mobile',
            'pairingId': pairing!.id,
            'secret': pairing.secret,
          } else ...{
            'password': password,
            'trustDevice': true,
            'issueClientToken': true,
          },
        },
      );
      final token = credentials?['clientToken'];
      if (token is! String || token.trim().isEmpty) {
        throw const ApiException(401);
      }
      return verified.authenticated(
        token,
        name: redeem && pairing!.label == null
            ? credentials?['server']?['label']
            : null,
      );
    }
    try {
      final response = await client.get('/auth/session');
      if (response is! Map ||
          !(response['disabled'] == true ||
              response['authenticated'] == true)) {
        throw NeedsPassword(verified);
      }
    } on ApiException catch (e) {
      if (e.status == 401 || e.status == 403) {
        throw NeedsPassword(verified.authenticated(''));
      }
      if (e.status != 404) rethrow;
    }
    return verified;
  }

  Future<Machine> scan(Pairing pairing) async {
    return connect(pairing.candidates.first, pairing: pairing);
  }
}
