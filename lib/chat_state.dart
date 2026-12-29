import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'api.dart';
import 'data/chat_wire.dart';

class ChatState extends ChangeNotifier {
  ChatState(this.api);

  final OcApi api;
  String directory = '';
  String? sessionId;
  String title = '新会话';
  String? error;
  bool loading = false;
  bool busy = false;
  List<Json> sessions = [];
  List<Json> projects = [];
  List<Json> messages = [];
  List<Json> queued = [];
  int _queueRevision = 0;
  List<Json> models = [];
  List<Json> agents = [];
  List<Json> permissions = [];
  List<Json> questions = [];
  String agent = '';
  String modelId = '';
  String providerId = '';
  String variant = '';
  List<String> variants = [];

  bool _closed = false;
  bool _legacy = false;
  int _selection = 0;
  int _catalogRevision = 0;
  int _choiceRevision = 0;
  bool _choiceDirty = false;
  int _statusRevision = 0;
  int _messageRevision = 0;
  int _requestRevision = 0;
  int _sessionRevision = 0;
  int _listLoad = 0;
  final _messageChanges = <String, int>{};
  final _requestChanges = <String, int>{};
  final _sessionChanges = <String, int>{};
  bool _sending = false;
  int _sendSerial = 0;
  DateTime? _sentAt;
  Object? _previousMessageId;
  String? _olderCursor;
  String? _sessionCursor;
  List<Json> _nodes = [];
  List<Json> _localProjects = [];
  bool _moreHistory = false;
  bool _moreSessions = false;
  Future<void>? _initializing;
  Timer? _repair;
  Timer? _repairList;
  Timer? _reconnect;
  Timer? _poll;
  bool _repairing = false;
  bool _repairAgain = false;
  StreamSubscription<dynamic>? _wire;
  OcSocket? _socket;
  String? _lastEvent;
  bool _everConnected = false;
  bool _reconnecting = false;
  bool _sseOnly = false;
  final _seen = <String>{};
  final _random = Random.secure();

  /// Older transcript pages are prepended in chronological order.
  bool get hasOlderMessages => _olderCursor != null;
  bool get hasMoreSessions => _sessionCursor != null;
  bool get sending => _sending;
  bool get locallyStarted => _sentAt != null;
  bool get reconnecting => _reconnecting;
  Json? get localTaskMessage {
    if (!locallyStarted) return null;
    final latest = messages.lastOrNull;
    final info = latest?['info'];
    return info is Map && info['id'] != _previousMessageId ? latest : null;
  }

  List<Json> get nodes => List.unmodifiable(_nodes);

  String _route(String id, [String suffix = '']) =>
      '/api/session/${Uri.encodeComponent(id)}$suffix';
  String _encoded(String id) => Uri.encodeComponent(id);
  Map<String, String> _query(
    String path, [
    Map<String, String> add = const {},
  ]) => {if (path.isNotEmpty) 'directory': path, ...add};

  void _notify() {
    if (!_closed) notifyListeners();
  }

  void _failed(String operation, Object failure) {
    if (_closed) return;
    error = '$operation：$failure';
    _notify();
  }

  Future<T?> _optional<T>(Future<T> Function() read) async {
    try {
      return await read();
    } catch (_) {
      return null;
    }
  }

  bool _missing(Object failure) {
    // OcApi transports may have distinct exception types (e.g. direct vs relay).
    final text = failure.toString().toLowerCase();
    return RegExp(r'\b(404|405|501)\b').hasMatch(text) ||
        text.contains('not found') ||
        text.contains('not implemented');
  }

  Future<void> init() => _initializing ??= _initialize();

  Future<void> _initialize() async {
    unawaited(_connect());
    _poll ??= Timer.periodic(const Duration(seconds: 8), (_) {
      if (busy || _wire == null) {
        _scheduleRepair();
      } else if (locallyStarted && sessionId != null) {
        // A command may return without starting a run or emitting an idle event.
        // Verify ownership before a later desktop run can inherit its capsule.
        unawaited(_readBusy(sessionId!, directory, _selection));
      }
    });
    await refresh();
  }

  Future<void> refresh() async {
    if (_closed) return;
    error = null;
    loading = true;
    final selection = _selection;
    _notify();
    try {
      final settings = _optional(
        () => api.get('/api/config/settings', query: {'surface': 'mobile'}),
      );
      final location = _optional(() => api.get('/api/location'));
      await _readSessions();
      final prefs = jsonMap(dataOf(await settings));
      final configured = rowsOf(prefs['projects']);
      _localProjects =
          (configured.isNotEmpty
                  ? configured
                  : rowsOf(
                      dataOf(
                        await _optional<dynamic>(() => api.get('/api/project')),
                      ),
                    ))
              .map(normalizeProject)
              .where(
                (project) => project['path'] != '' && project['path'] != '/',
              )
              .toList();
      _projectList();
      if (_selection != selection || _closed) return;
      if (directory.isEmpty) {
        final active = _localProjects.where(
          (p) => p['id'] == prefs['activeProjectId'],
        );
        final initialDirectory = active.isNotEmpty
            ? str(active.first['path'])
            : directoryOf(jsonMap(dataOf(await location)));
        if (_selection != selection || _closed) return;
        directory = initialDirectory;
        if (directory.isEmpty && projects.isNotEmpty) {
          directory = str(projects.first['path']);
        }
      }
      final id = sessionId;
      await Future.wait([
        _loadCatalog(directory),
        if (id != null) _loadSelected(id, directory, selection, first: false),
      ]);
    } catch (failure) {
      if (_selection == selection) _failed('刷新失败', failure);
    } finally {
      if (_selection == selection) {
        loading = false;
        _notify();
      }
    }
  }

  void _projectList() {
    final unique = <String, Json>{};
    for (final entry in _localProjects) {
      unique[str(entry['path'])] = entry;
    }
    for (final node in _nodes) {
      for (final record in rowsOf(node['projects'])) {
        final project = normalizeProject(record, nodeId: str(node['id']));
        if (str(project['path']).isNotEmpty) {
          unique[str(project['path'])] = project;
        }
      }
    }
    projects = unique.values.toList();
  }

  Future<void> _readSessions({bool more = false}) async {
    if (_closed) return;
    final token = ++_listLoad;
    final revision = _sessionRevision;
    final requested = more ? _sessionCursor : null;
    final response = await api.get(
      '/api/session',
      query: {
        'limit': '100',
        if (requested != null) 'cursor': requested else 'order': 'desc',
      },
    );
    if (_closed || token != _listLoad) return;
    final data = dataOf(response);
    if (data is! List) throw const FormatException('无法读取会话列表');
    _legacy = response is List;
    final seenBefore = {for (final entry in sessions) str(entry['id']): entry};
    final merged = <String, Json>{
      if (more) ...seenBefore,
      for (final raw in rowsOf(data))
        if (str(raw['id']).isNotEmpty &&
            (_sessionChanges[raw['id']] ?? 0) <= revision)
          str(raw['id']): normalizeSession(raw),
      if (!more)
        for (final entry in seenBefore.entries)
          if ((_sessionChanges[entry.key] ?? 0) > revision)
            entry.key: entry.value,
    };
    final cursor = nextCursor(response);
    _sessionCursor = cursor == requested ? null : cursor;
    final envelope = jsonMap(response);
    if (envelope.containsKey('nodes')) {
      _nodes = rowsOf(envelope['nodes']);
      _projectList();
    }
    _setSessions(merged.values);
    _notify();
  }

  Future<void> loadMoreSessions() async {
    if (_closed || _sessionCursor == null || _moreSessions) return;
    _moreSessions = true;
    error = null;
    try {
      await _readSessions(more: true);
    } catch (failure) {
      _failed('加载更多会话失败', failure);
    } finally {
      _moreSessions = false;
    }
  }

  void _setSessions(Iterable<Json> entries) {
    sessions = entries.toList()
      ..sort(
        (a, b) => millis(
          jsonMap(b['time'])['updated'],
        ).compareTo(millis(jsonMap(a['time'])['updated'])),
      );
  }

  Json _knownSession(String id) =>
      sessions.where((entry) => entry['id'] == id).firstOrNull ?? {};

  void _upsertSession(String id, Json patch) {
    if (id.isEmpty) return;
    final old = _knownSession(id);
    final merged = normalizeSession({
      ...old,
      ...patch,
      'id': id,
      'directory': directoryOf(patch, directoryOf(old)),
      'time': {...jsonMap(old['time']), ...jsonMap(patch['time'])},
    });
    _sessionChanges[id] = ++_sessionRevision;
    _setSessions([...sessions.where((entry) => entry['id'] != id), merged]);
    if (id == sessionId) title = str(merged['title'], title);
    _notify();
  }

  void _resetSelection(String? id, String path) {
    _selection++;
    _sending = false;
    _sentAt = null;
    _choiceDirty = false;
    sessionId = id;
    directory = path;
    title = '新会话';
    error = null;
    busy = false;
    messages = [];
    queued = [];
    _queueRevision++;
    permissions = [];
    questions = [];
    _messageChanges.clear();
    _requestChanges.clear();
    _olderCursor = null;
    _moreHistory = false;
  }

  @override
  void dispose() {
    _closed = true;
    _repair?.cancel();
    _repairList?.cancel();
    _reconnect?.cancel();
    _poll?.cancel();
    unawaited(_wire?.cancel());
    unawaited(_socket?.close());
    super.dispose();
  }

  Future<void> selectSession(String id, String directory) async {
    if (_closed || id.isEmpty) return;
    final previousDirectory = this.directory;
    final known = _knownSession(id);
    _resetSelection(
      id,
      directory.isEmpty ? directoryOf(known, previousDirectory) : directory,
    );
    final selection = _selection;
    title = str(known['title'], title);
    _applySessionChoices(known, clear: true);
    loading = true;
    _notify();
    try {
      await Future.wait([
        _loadSelected(id, this.directory, selection, first: true),
        _loadCatalog(this.directory),
      ]);
    } catch (failure) {
      if (_active(selection, id)) _failed('加载会话失败', failure);
    } finally {
      if (_active(selection, id)) {
        loading = false;
        _notify();
      }
    }
  }

  void newChat([String? directory]) {
    if (_closed) return;
    final path = directory ?? this.directory;
    final changed = path != this.directory;
    _resetSelection(null, path);
    loading = false;
    if (changed) {
      models = [];
      agents = [];
      _applySessionChoices({}, clear: true);
    }
    _notify();
    unawaited(_loadCatalog(path));
  }

  bool _active(int selection, String id) =>
      !_closed && selection == _selection && id == sessionId;

  Future<void> _loadSelected(
    String id,
    String path,
    int selection, {
    required bool first,
  }) async {
    final choiceVersion = _choiceRevision;
    final sessionVersion = _sessionChanges[id];
    if (first || queued.isNotEmpty) unawaited(refreshQueue());
    final infoRead = _optional(() => api.get(_route(id), query: _query(path)));
    await Future.wait([
      _readMessages(id, path, selection, first: first),
      _readPending(id, path, selection),
      _readBusy(id, path, selection),
      () async {
        final raw = jsonMap(dataOf(await infoRead));
        if (!_active(selection, id) || raw['id'] != id) return;
        if (_sessionChanges[id] != sessionVersion) return;
        _upsertSession(id, raw);
        final updatedDirectory = directoryOf(raw, path);
        final moved = updatedDirectory != directory;
        directory = updatedDirectory;
        if (!_choiceDirty && _choiceRevision == choiceVersion) {
          _applySessionChoices(raw);
        }
        if (moved) unawaited(_loadCatalog(updatedDirectory));
        _notify();
      }(),
    ]);
  }

  Future<void> refreshQueue() async {
    final id = sessionId;
    if (id == null || _legacy || _closed) return;
    final revision = ++_queueRevision;
    final result = dataOf(
      await _optional<dynamic>(
        () => api.get(_route(id, '/inbox'), query: _query(directory)),
      ),
    );
    if (_closed || revision != _queueRevision || result is! List) return;
    final previous = queued;
    queued = rowsOf(result)
        .where(
          (item) =>
              item['type'] == 'user' &&
              item['delivery'] == 'queue' &&
              str(item['id']).isNotEmpty,
        )
        .toList();
    if (previous.isNotEmpty || queued.isNotEmpty) _notify();
  }

  void _removeQueued(String id) {
    _queueRevision++;
    queued = queued.where((item) => item['id'] != id).toList();
  }

  Future<void> cancelQueued(String id) async {
    final sid = sessionId;
    final selection = _selection;
    if (sid == null || !queued.any((item) => item['id'] == id)) return;
    await api.delete(
      _route(sid, '/inbox/${_encoded(id)}'),
      query: _query(directory),
    );
    if (!_active(selection, sid)) return;
    _removeQueued(id);
    _notify();
  }

  Future<void> _readMessages(
    String id,
    String path,
    int selection, {
    bool first = false,
    bool older = false,
  }) async {
    final revision = _messageRevision;
    final requested = older ? _olderCursor : null;
    final response = await api.get(
      _route(id, '/message'),
      query: _query(path, {
        if (!_legacy) 'limit': '60',
        if (requested != null)
          'cursor': requested
        else if (!_legacy)
          'order': 'desc',
      }),
    );
    if (!_active(selection, id)) return;
    final data = dataOf(response);
    if (data is! List) throw const FormatException('无法读取历史消息');
    final merged = <String, Json>{
      if (!first)
        for (final entry in messages) str(jsonMap(entry['info'])['id']): entry,
    };
    for (final raw in rowsOf(data)) {
      final entry = normalizeMessage(raw, id);
      if (entry == null) continue;
      final mid = str(jsonMap(entry['info'])['id']);
      if ((_messageChanges[mid] ?? 0) <= revision) merged[mid] = entry;
    }
    if (first) {
      for (final entry in messages) {
        final mid = str(jsonMap(entry['info'])['id']);
        if ((_messageChanges[mid] ?? 0) > revision) merged[mid] = entry;
      }
    }
    if (first || older || _olderCursor == null && revision == 0) {
      final cursor = nextCursor(response);
      _olderCursor = cursor == requested || data.isEmpty ? null : cursor;
    }
    _setMessages(merged.values);
    _notify();
  }

  Future<void> loadOlderMessages() async {
    final id = sessionId;
    if (_closed || id == null || _olderCursor == null || _moreHistory) return;
    _moreHistory = true;
    final selection = _selection;
    error = null;
    try {
      await _readMessages(id, directory, selection, older: true);
    } catch (failure) {
      if (_active(selection, id)) _failed('加载更早的消息失败', failure);
    } finally {
      if (_active(selection, id)) _moreHistory = false;
    }
  }

  void _setMessages(Iterable<Json> entries) {
    messages = entries.toList()
      ..sort((a, b) {
        final ai = jsonMap(a['info']);
        final bi = jsonMap(b['info']);
        final byTime = millis(
          jsonMap(ai['time'])['created'],
        ).compareTo(millis(jsonMap(bi['time'])['created']));
        if (byTime != 0) return byTime;
        if (ai['role'] == 'user' && bi['role'] == 'assistant') return -1;
        if (ai['role'] == 'assistant' && bi['role'] == 'user') return 1;
        return str(ai['id']).compareTo(str(bi['id']));
      });
  }

  int _messageIndex(String id) =>
      messages.lastIndexWhere((entry) => entry['info']?['id'] == id);

  Json _knownMessage(String id) {
    final index = _messageIndex(id);
    return index < 0 ? {} : messages[index];
  }

  void _upsertMessage(String id, {Json info = const {}, List<Json>? parts}) {
    if (id.isEmpty || sessionId == null) return;
    final index = _messageIndex(id);
    final previous = index < 0 ? <String, dynamic>{} : messages[index];
    final oldInfo = jsonMap(previous['info']);
    _messageChanges[id] = ++_messageRevision;
    final entry = <String, dynamic>{
      'info': {
        'role': 'assistant',
        'sessionID': sessionId,
        ...oldInfo,
        ...info,
        'id': id,
        'time': {...jsonMap(oldInfo['time']), ...jsonMap(info['time'])},
      },
      'parts': parts ?? rowsOf(previous['parts']),
    };
    // Text deltas don't affect order. Preserve the identity of every other
    // message and avoid sorting and copying their metadata on every token.
    if (index >= 0 && !info.containsKey('role') && !info.containsKey('time')) {
      messages = List<Json>.of(messages)..[index] = entry;
    } else {
      _setMessages([
        for (var i = 0; i < messages.length; i++)
          if (i != index) messages[i],
        entry,
      ]);
    }
    _notify();
  }

  void _part(
    String message,
    String part,
    Json patch, {
    String? delta,
    String field = 'text',
  }) {
    if (message.isEmpty || part.isEmpty) return;
    final parts = rowsOf(_knownMessage(message)['parts']);
    final index = parts.indexWhere((item) => item['id'] == part);
    final old = index < 0 ? <String, dynamic>{} : parts[index];
    final value = {
      ...old,
      ...patch,
      'id': part,
      'messageID': message,
      'sessionID': sessionId,
      if (delta != null) field: '${str(old[field])}$delta',
    };
    if (index < 0) {
      parts.add(value);
    } else {
      parts[index] = value;
    }
    _upsertMessage(message, parts: parts);
  }

  Future<void> _loadCatalog(String path) async {
    final token = ++_catalogRevision;
    try {
      final scoped = _query(path);
      final catalogPath = _legacy ? '/api/provider' : '/api/model';
      final providerRead = _optional(
        () => api.get('/api/provider', query: scoped),
      );
      final agentRead = api.get('/api/agent', query: scoped);
      final defaultRead = _legacy
          ? Future<dynamic>.value()
          : _optional(() => api.get('/api/model/default', query: scoped));
      final catalog = _legacy
          ? providerRead
          : _optional(() => api.get(catalogPath, query: scoped));
      final results = await Future.wait([
        catalog,
        providerRead,
        defaultRead,
        agentRead,
      ]);
      if (_closed || token != _catalogRevision || path != directory) return;
      final providerData = dataOf(results[1]);
      final providers = rowsOf(
        providerData is Map ? providerData['all'] : providerData,
      );
      final connected = jsonMap(providerData)['connected'];
      final providerNames = {
        for (final p in providers) str(p['id']): str(p['name']),
      };
      final mapped = <Json>[];
      final flat = dataOf(results[0]);
      if (!_legacy && flat is List) {
        for (final raw in rowsOf(flat)) {
          final provider = str(raw['providerID'], str(raw['providerId']));
          if (raw['enabled'] == false ||
              raw['type'] != null && raw['type'] != 'chat') {
            continue;
          }
          mapped.add(
            normalizeModel(raw, providerName: providerNames[provider] ?? ''),
          );
        }
      } else {
        var oldProviders = providers;
        if (oldProviders.isEmpty) {
          final response = await _optional(
            () => api.get('/api/config/providers', query: scoped),
          );
          final old = jsonMap(dataOf(response));
          oldProviders = rowsOf(old['providers']);
        }
        for (final p in oldProviders) {
          if (connected is List && !connected.contains(p['id'])) continue;
          final entries = p['models'];
          for (final item
              in entries is List
                  ? rowsOf(entries)
                  : jsonMap(entries).entries.map(
                      (entry) => {'id': entry.key, ...jsonMap(entry.value)},
                    )) {
            mapped.add(
              normalizeModel(
                item,
                providerId: str(p['id']),
                providerName: str(p['name']),
              ),
            );
          }
        }
      }
      if (_closed || token != _catalogRevision || path != directory) return;
      models = mapped
          .where((m) => m['id'] != '' && m['providerId'] != '')
          .toList();
      agents = rowsOf(dataOf(results[3]))
          .where((item) => item['hidden'] != true && item['mode'] != 'subagent')
          .map(normalizeAgent)
          .where((item) => item['name'] != '')
          .toList();
      if (agent.isEmpty) {
        agent = str(
          agents.where((item) => item['id'] == 'build').firstOrNull?['name'],
          str(agents.firstOrNull?['name']),
        );
      } else {
        agent = str(
          agents.where((item) => item['id'] == agent).firstOrNull?['name'],
          agent,
        );
      }
      if (providerId.isEmpty || modelId.isEmpty) {
        final def = jsonMap(dataOf(results[2]));
        providerId = str(
          def['providerID'],
          str(models.firstOrNull?['providerId']),
        );
        modelId = str(def['id'], str(models.firstOrNull?['id']));
      }
      _updateVariants();
      _notify();
    } catch (failure) {
      if (!_closed && token == _catalogRevision && path == directory) {
        _failed('加载模型或智能体失败', failure);
      }
    }
  }

  void _applySessionChoices(Json raw, {bool clear = false}) {
    final selectedAgent = str(raw['agent']);
    if (selectedAgent.isNotEmpty) {
      agent = str(
        agents
            .where((item) => item['id'] == selectedAgent)
            .firstOrNull?['name'],
        selectedAgent,
      );
    } else if (clear) {
      agent = '';
    }
    final model = jsonMap(raw['model']);
    if (model.isNotEmpty || clear) {
      modelId = str(model['id'], str(model['modelID']));
      providerId = str(model['providerID'], str(model['providerId']));
      variant = str(model['variant']);
      _updateVariants();
    }
  }

  void _updateVariants() {
    final selected = models
        .where((m) => m['id'] == modelId && m['providerId'] == providerId)
        .firstOrNull;
    variants =
        (selected?['variants'] as List?)?.whereType<String>().toList() ?? [];
  }

  void setAgent(String name) {
    if (_closed || name == agent) return;
    _choiceRevision++;
    _choiceDirty = true;
    agent = name;
    _notify();
  }

  void setModel(String providerId, String modelId) {
    if (_closed || (this.providerId == providerId && this.modelId == modelId)) {
      return;
    }
    _choiceRevision++;
    _choiceDirty = true;
    this.providerId = providerId;
    this.modelId = modelId;
    variant = '';
    _updateVariants();
    _notify();
  }

  void setVariant(String variant) {
    if (_closed ||
        (variant.isNotEmpty &&
            variant != 'default' &&
            !variants.contains(variant))) {
      return;
    }
    _choiceRevision++;
    _choiceDirty = true;
    this.variant = variant == 'default' ? '' : variant;
    _notify();
  }

  String _messageId() {
    const alphabet =
        '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz';
    final time =
        ((DateTime.now().millisecondsSinceEpoch * 4096) & 0xffffffffffff)
            .toRadixString(16)
            .padLeft(12, '0');
    return 'msg_$time${List.generate(14, (_) => alphabet[_random.nextInt(alphabet.length)]).join()}';
  }

  DateTime _markLocalPrompt() {
    // A command can start before its first message appears on the stream.
    _statusRevision++;
    _previousMessageId = jsonMap(messages.lastOrNull?['info'])['id'];
    return _sentAt = DateTime.now();
  }

  Future<void> send(String text, {List<Json> files = const []}) async {
    if (_closed ||
        _sending ||
        loading ||
        (text.trim().isEmpty && files.isEmpty)) {
      return;
    }
    final selection = _selection;
    final serial = ++_sendSerial;
    final choiceVersion = _choiceRevision;
    final path = directory;
    final scope = _query(path);
    final oldId = sessionId;
    final selectedAgent = str(
      agents.where((item) => item['name'] == agent).firstOrNull?['id'],
      agent,
    );
    final model = <String, dynamic>{
      'providerID': providerId,
      'id': modelId,
      if (variant.isNotEmpty && variant != 'default') 'variant': variant,
    };
    final hasModel =
        providerId.isNotEmpty &&
        modelId.isNotEmpty &&
        providerId != 'auto' &&
        modelId != 'auto';
    final messageId = _messageId();
    final parts = <Json>[
      if (text.trim().isNotEmpty) {'type': 'text', 'text': text},
      ...files.map(normalizeFile),
    ];
    var id = oldId;
    var submitted = false;
    bool current() =>
        !_closed && selection == _selection && serial == _sendSerial;
    _sending = true;
    error = null;
    // Start foreground sync before a potentially slow session or model change.
    _markLocalPrompt();
    busy = true;
    _notify();
    try {
      if (parts.any(
        (part) => part['type'] == 'file' && str(part['url']).isEmpty,
      )) {
        throw const FormatException('附件缺少内容');
      }
      if (id == null) {
        final raw = jsonMap(
          dataOf(
            await api.post(
              '/api/session',
              query: scope,
              body: {
                if (!_legacy && path.isNotEmpty)
                  'location': {'directory': path},
                if (!_legacy && selectedAgent.isNotEmpty)
                  'agent': selectedAgent,
                if (!_legacy && hasModel) 'model': model,
              },
            ),
          ),
        );
        id = str(raw['id']);
        if (id.isEmpty) throw const FormatException('服务器没有返回新会话');
        if (_closed) return;
        if (current()) sessionId = id;
        _upsertSession(id, {'directory': path, ...raw});
      } else if (!_legacy) {
        final known = _knownSession(id);
        final saved = jsonMap(known['model']);
        if (hasModel &&
            (model['id'] != saved['id'] ||
                model['providerID'] != saved['providerID'] ||
                str(model['variant']) != str(saved['variant']))) {
          await api.post(
            _route(id, '/model'),
            query: scope,
            body: {'model': model},
          );
          if (current()) _upsertSession(id, {'model': model});
        }
        if (!current()) return;
        if (selectedAgent.isNotEmpty && selectedAgent != known['agent']) {
          await api.post(
            _route(id, '/agent'),
            query: scope,
            body: {'agent': selectedAgent},
          );
          if (current()) _upsertSession(id, {'agent': selectedAgent});
        }
      }
      if (!current()) return;
      _sentAt = DateTime.now();
      final optimistic = normalizeMessage({
        'info': {
          'id': messageId,
          'role': 'user',
          'time': {'created': _sentAt!.millisecondsSinceEpoch},
        },
        'parts': parts,
      }, id)!;
      _upsertMessage(
        messageId,
        info: jsonMap(optimistic['info']),
        parts: rowsOf(optimistic['parts']),
      );
      if (_legacy) {
        await api.post(
          _route(id, '/prompt_async'),
          query: scope,
          body: {
            'messageID': messageId,
            'parts': [
              for (final part in parts)
                if (part['type'] == 'text')
                  {'type': 'text', 'text': part['text']}
                else
                  {
                    'type': 'file',
                    'mime': part['mime'],
                    'url': part['url'],
                    if (str(part['filename']).isNotEmpty)
                      'filename': part['filename'],
                  },
            ],
            if (selectedAgent.isNotEmpty) 'agent': selectedAgent,
            if (hasModel)
              'model': {'providerID': providerId, 'modelID': modelId},
            if (model.containsKey('variant')) 'variant': model['variant'],
          },
        );
      } else {
        await api.post(
          _route(id, '/prompt'),
          query: scope,
          body: {
            'id': messageId,
            'text': text,
            if (files.isNotEmpty)
              'files': [
                for (final part in parts.where(
                  (item) => item['type'] == 'file',
                ))
                  {
                    'uri': part['url'],
                    if (str(part['filename']).isNotEmpty)
                      'name': part['filename'],
                  },
              ],
          },
        );
      }
      submitted = true;
      if (current()) {
        if (choiceVersion == _choiceRevision) _choiceDirty = false;
        _scheduleRepair(delay: const Duration(milliseconds: 900));
      }
    } catch (failure) {
      if (current()) {
        if (id != null && _knownMessage(messageId).isNotEmpty) {
          messages = messages
              .where((entry) => jsonMap(entry['info'])['id'] != messageId)
              .toList();
        }
        _failed('发送失败', failure);
        if (id != null) _scheduleRepair();
      }
    } finally {
      if (current()) {
        _sending = false;
        if (!submitted) {
          _sentAt = null;
          busy = false;
        }
        _notify();
      }
    }
  }

  /// Commands and goals use the same local task lifetime as a regular prompt.
  /// A queued message must not reopen a dismissed activity or extend a run.
  Future<void> submitCustomPrompt(
    String route, {
    required Map<String, String> query,
    required Json body,
  }) async {
    if (body['delivery'] == 'queue') {
      await api.post(route, query: query, body: body);
      return;
    }
    // Some commands finish without starting a run. Only the server can mark
    // these busy, but remember the origin before the first event can arrive.
    final started = _markLocalPrompt();
    try {
      await api.post(route, query: query, body: body);
    } catch (_) {
      if (identical(_sentAt, started)) {
        _sentAt = null;
        _notify();
      }
      rethrow;
    }
  }

  Future<void> stop() async {
    if (_closed) return;
    final id = sessionId;
    final selection = _selection;
    _sendSerial++;
    _sending = false;
    error = null;
    if (id == null) {
      _sentAt = null;
      busy = false;
      _notify();
      return;
    }
    try {
      await api.post(
        _route(id, _legacy ? '/abort' : '/interrupt'),
        query: _query(directory),
      );
      if (!_active(selection, id)) return;
      _setBusy(false);
      _scheduleRepair();
    } catch (failure) {
      if (_active(selection, id)) _failed('停止失败', failure);
    }
  }

  Future<void> rename(String id, String title) async {
    if (_closed || title.trim().isEmpty) return;
    error = null;
    try {
      final raw = jsonMap(
        dataOf(
          await api.patch(
            _route(id),
            query: _query(
              directoryOf(_knownSession(id), id == sessionId ? directory : ''),
            ),
            body: {'title': title.trim()},
          ),
        ),
      );
      if (!_closed) _upsertSession(id, {'title': title.trim(), ...raw});
    } catch (failure) {
      _failed('重命名失败', failure);
    }
  }

  Future<void> archive(String id) async {
    if (_closed) return;
    final stamp = DateTime.now().millisecondsSinceEpoch;
    error = null;
    try {
      final raw = jsonMap(
        dataOf(
          await api.patch(
            _route(id),
            query: _query(
              directoryOf(_knownSession(id), id == sessionId ? directory : ''),
            ),
            body: _legacy
                ? {
                    'time': {'archived': stamp},
                  }
                : {'archived': true},
          ),
        ),
      );
      if (_closed) return;
      _upsertSession(id, {
        ...raw,
        'time': {'archived': stamp, ...jsonMap(raw['time'])},
      });
      if (sessionId == id) newChat();
    } catch (failure) {
      _failed('归档失败', failure);
    }
  }

  Future<void> _readBusy(String id, String path, int selection) async {
    final revision = _statusRevision;
    final response = await _optional(
      () => api.get(
        _legacy ? '/api/session/status' : '/api/session/active',
        query: _query(path),
      ),
    );
    if (response == null ||
        !_active(selection, id) ||
        revision != _statusRevision) {
      return;
    }
    final data = dataOf(response);
    final running = data is List
        ? data.any(
            (entry) =>
                entry == id ||
                jsonMap(entry)['id'] == id ||
                jsonMap(entry)['sessionID'] == id,
          )
        : const {
            'running',
            'busy',
            'retry',
          }.contains(jsonMap(jsonMap(data)[id])['type']);
    if (!running &&
        (_sending ||
            _sentAt != null &&
                DateTime.now().difference(_sentAt!) <
                    const Duration(seconds: 4))) {
      return;
    }
    _setBusy(running);
  }

  void _setBusy(bool value) {
    _statusRevision++;
    if (!value) _sentAt = null;
    if (busy == value) return;
    busy = value;
    _notify();
  }

  bool _belongs(Json request, String id, String path) {
    final owner = str(request['sessionID'], str(request['sessionId']));
    if (owner == 'global') {
      return path.isEmpty || directoryOf(request, path) == path;
    }
    // A selected parent can be blocked by a known subagent session.
    final visited = <String>{};
    var session = owner;
    while (session.isNotEmpty && visited.add(session)) {
      if (session == id) return true;
      session = str(_knownSession(session)['parentID']);
    }
    return false;
  }

  Future<void> _readPending(String id, String path, int selection) async {
    final revision = _requestRevision;
    final result = await Future.wait([
      _optional(
        () => api.get(
          _legacy ? '/api/permission' : '/api/permission/request',
          query: _query(path),
        ),
      ),
      _optional(
        () => api.get(
          _legacy ? '/api/question' : '/api/form',
          query: _query(path),
        ),
      ),
    ]);
    if (!_active(selection, id)) return;
    List<Json> reconcile(List<Json> old, List<Json> latest, String kind) {
      return [
        ...latest.where(
          (entry) =>
              _belongs(entry, id, path) &&
              (_requestChanges['$kind:${entry['id']}'] ?? 0) <= revision,
        ),
        ...old.where(
          (entry) => (_requestChanges['$kind:${entry['id']}'] ?? 0) > revision,
        ),
      ];
    }

    final p = dataOf(result[0]);
    final q = dataOf(result[1]);
    if (p is List) {
      permissions = reconcile(
        permissions,
        rowsOf(p)
            .map((row) => normalizePermission(row, path))
            .whereType<Json>()
            .toList(),
        'p',
      );
    }
    if (q is List) {
      questions = reconcile(
        questions,
        rowsOf(q)
            .map((row) => normalizeQuestion(row, path, form: !_legacy))
            .whereType<Json>()
            .toList(),
        'q',
      );
    }
    _notify();
  }

  void _changeRequest(bool question, String id, [Json? request]) {
    if (id.isEmpty) return;
    final prefix = question ? 'q' : 'p';
    _requestChanges['$prefix:$id'] = ++_requestRevision;
    final target = question ? questions : permissions;
    final updated = [...target.where((item) => item['id'] != id), ?request];
    if (question) {
      questions = updated;
    } else {
      permissions = updated;
    }
    _notify();
  }

  Future<void> replyPermission(String id, String reply) async {
    final request = permissions.where((item) => item['id'] == id).firstOrNull;
    final sid = str(request?['sessionID'], sessionId ?? '');
    if (_closed ||
        sid.isEmpty ||
        !const {'once', 'always', 'reject'}.contains(reply)) {
      return;
    }
    final selection = _selection;
    try {
      error = null;
      await api.post(
        _legacy
            ? '/api/permission/${_encoded(id)}/reply'
            : _route(sid, '/permission/${_encoded(id)}/reply'),
        query: _query(directoryOf(request ?? {}, directory)),
        body: {_legacy ? 'reply' : 'decision': reply},
      );
      if (!_closed && selection == _selection) _changeRequest(false, id);
    } catch (failure) {
      if (!_closed && selection == _selection) _failed('审批回复失败', failure);
    }
  }

  Future<void> replyQuestion(String id, List<List<String>> answers) =>
      _answerQuestion(id, answers);
  Future<void> rejectQuestion(String id) => _answerQuestion(id, null);

  Future<void> _answerQuestion(String id, List<List<String>>? answers) async {
    final request = questions.where((item) => item['id'] == id).firstOrNull;
    final sid = str(request?['sessionID'], sessionId ?? '');
    if (_closed || sid.isEmpty) return;
    final selection = _selection;
    final path = _query(directoryOf(request ?? {}, directory));
    try {
      error = null;
      if (request?['form'] == true) {
        final formPath = _route(sid, '/form/${_encoded(id)}');
        if (answers == null) {
          await api.delete(formPath, query: path);
        } else {
          await api.post(
            '$formPath/reply',
            query: path,
            body: {'answer': answerForm(request!, answers)},
          );
        }
      } else if (_legacy) {
        await api.post(
          '/api/question/${_encoded(id)}/${answers == null ? 'reject' : 'reply'}',
          query: path,
          body: answers == null ? null : {'answers': answers},
        );
      } else {
        throw const FormatException('问题已不在待回复列表中');
      }
      if (!_closed && selection == _selection) _changeRequest(true, id);
    } catch (failure) {
      if (!_closed && selection == _selection) _failed('问题回复失败', failure);
    }
  }

  Future<void> _connect() async {
    if (_closed) return;
    if (!_sseOnly) {
      // Closing an abandoned upgrade late prevents a leaked socket after dispose.
      final opening = Future<OcSocket>.sync(
        () => api.socket(
          '/api/global/event/ws',
          query: {'heartbeat': '15000', 'lastEventId': ?_lastEvent},
        ),
      );
      var abandoned = false;
      unawaited(
        opening.then<void>((socket) {
          if (abandoned || _closed) unawaited(socket.close());
        }, onError: (Object _, StackTrace _) {}),
      );
      try {
        final socket = await opening.timeout(
          Duration(seconds: api.viaRelay ? 15 : 4),
        );
        if (_closed) return;
        _socket = socket;
        _listen(socket.stream, websocket: true);
        return;
      } catch (failure) {
        abandoned = true;
        if (_missing(failure)) _sseOnly = true;
      }
    }
    if (_closed) return;
    try {
      _listen(api.events('/api/global/event'), websocket: false);
    } catch (_) {
      _streamDown(websocket: false);
    }
  }

  void _listen(Stream<dynamic> stream, {required bool websocket}) {
    _wire = stream
        .timeout(const Duration(seconds: 45))
        .listen(
          (message) {
            if (message is String) {
              _event(message);
            } else if (message is List<int>) {
              _event(utf8.decode(message, allowMalformed: true));
            }
          },
          cancelOnError: true,
          onError: (Object _) => _streamDown(websocket: websocket),
          onDone: () => _streamDown(websocket: websocket),
        );
  }

  void _streamDown({required bool websocket}) {
    if (_closed) return;
    _connectionLost(true);
    unawaited(_wire?.cancel());
    _wire = null;
    unawaited(_socket?.close());
    _socket = null;
    if (websocket) {
      _reconnect?.cancel();
      _reconnect = Timer(const Duration(seconds: 1), () {
        _reconnect = null;
        unawaited(_connect());
      });
    } else {
      _reconnect ??= Timer(const Duration(seconds: 3), () {
        _reconnect = null;
        unawaited(_connect());
      });
    }
    _scheduleRepair();
  }

  void _scheduleRepair({Duration delay = const Duration(milliseconds: 350)}) {
    if (_closed || sessionId == null || (_repair?.isActive ?? false)) return;
    _repair = Timer(delay, () {
      if (_repairing) {
        _repairAgain = true;
      } else {
        unawaited(_repairSelected());
      }
    });
  }

  Future<void> _repairSelected() async {
    final id = sessionId;
    if (id == null || _closed) return;
    _repairing = true;
    try {
      await _loadSelected(id, directory, _selection, first: false);
    } catch (_) {
      // A reconnect should never wipe the transcript or overwrite an operation
      // error. The user can explicitly refresh to see the network failure.
    } finally {
      _repairing = false;
      if (_repairAgain) {
        _repairAgain = false;
        _scheduleRepair();
      }
    }
  }

  void _scheduleList() {
    if (_closed || (_repairList?.isActive ?? false)) return;
    _repairList = Timer(const Duration(milliseconds: 600), () {
      unawaited(_optional(_readSessions));
    });
  }

  void _connectionLost(bool lost) {
    if (_reconnecting == lost) return;
    _reconnecting = lost;
    if (locallyStarted) _notify();
  }

  void _event(String text) {
    if (_closed) return;
    Json frame;
    try {
      frame = jsonMap(jsonDecode(text));
    } on FormatException {
      return;
    }
    _connectionLost(frame['type'] == 'upstream-unavailable');
    if (frame['type'] == 'ready') {
      final cursor = str(frame['cursor']);
      if (cursor.isNotEmpty) _lastEvent = cursor;
      if (_everConnected && frame['replayed'] != true ||
          frame['replayReset'] == true) {
        _scheduleRepair();
        _scheduleList();
      }
      _everConnected = true;
      return;
    }
    if (frame['type'] == 'upstream-unavailable') {
      _scheduleRepair();
      return;
    }
    final event = frame['payload'] is Map ? jsonMap(frame['payload']) : frame;
    final type = str(event['type']);
    if (type == 'server.connected') {
      if (_everConnected && frame['type'] != 'event') {
        _scheduleRepair();
        _scheduleList();
      }
      _everConnected = true;
      return;
    }
    final eventId = str(frame['eventId'], str(event['id']));
    if (eventId.isNotEmpty) {
      if (!_seen.add(eventId)) return;
      _lastEvent = eventId;
      if (_seen.length > 1024) _seen.remove(_seen.first);
    }
    final data = jsonMap(event['data'] ?? event['properties']);
    final info = jsonMap(data['info']);
    final part = jsonMap(data['part']);
    final form = jsonMap(data['form']);
    final sid = str(
      data['sessionID'],
      str(
        info['sessionID'],
        str(
          part['sessionID'],
          str(
            form['sessionID'],
            type.startsWith('session.') ? str(info['id']) : '',
          ),
        ),
      ),
    );
    final selected = sid.isNotEmpty && sid == sessionId;
    final path = str(frame['directory'], directoryOf(event, directoryOf(data)));
    final created = millis(event['created'] ?? data['started']);
    final time = created == 0 ? DateTime.now().millisecondsSinceEpoch : created;
    final mid = str(
      data['assistantMessageID'],
      str(data['messageID'], str(part['messageID'])),
    );
    switch (type) {
      case 'session.created':
      case 'session.updated':
        if (sid.isNotEmpty) {
          _upsertSession(
            sid,
            info.isEmpty
                ? {
                    ...data,
                    'time': {'created': time, 'updated': time},
                  }
                : info,
          );
        }
      case 'session.patched':
        if (_knownSession(sid).isNotEmpty) {
          _upsertSession(sid, jsonMap(data['patch']));
        }
      case 'session.renamed':
        if (_knownSession(sid).isNotEmpty) {
          _upsertSession(sid, {
            'title': data['title'],
            'time': {'updated': time},
          });
        }
      case 'session.archived':
      case 'session.unarchived':
        if (_knownSession(sid).isNotEmpty) {
          _upsertSession(sid, {
            'time': {
              'archived': type == 'session.archived' ? time : null,
              'updated': time,
            },
          });
        }
      case 'session.deleted':
        if (sid.isEmpty) return;
        _sessionChanges[sid] = ++_sessionRevision;
        sessions = sessions.where((entry) => entry['id'] != sid).toList();
        if (selected) newChat();
        _notify();
      case 'session.moved':
        if (_knownSession(sid).isNotEmpty) _upsertSession(sid, data);
        if (selected) {
          directory = directoryOf(data, directory);
          unawaited(_loadCatalog(directory));
          _scheduleRepair();
        }
      case 'session.model.selected':
      case 'session.agent.selected':
        if (_knownSession(sid).isNotEmpty) {
          _upsertSession(sid, {
            if (type == 'session.model.selected')
              'model': data['model']
            else
              'agent': data['agent'],
          });
        }
      case 'session.execution.started':
      case 'session.retry.scheduled':
        if (selected) _setBusy(true);
      case 'session.status':
      case 'openchamber:session-status':
        if (selected) {
          final direct = data['status'];
          final status = str(
            jsonMap(direct)['type'],
            str(direct, str(data['type'])),
          );
          if (const {'busy', 'retry', 'running'}.contains(status)) {
            _setBusy(true);
          }
          if (status == 'idle') {
            _setBusy(false);
            _scheduleRepair();
          }
        }
      case 'session.idle':
      case 'session.execution.succeeded':
      case 'session.execution.interrupted':
      case 'session.execution.failed':
      case 'session.error':
        if (!selected || data['reason'] == 'shutdown') return;
        _setBusy(false);
        if (type == 'session.execution.failed' || type == 'session.error') {
          final raw = jsonMap(data['error']);
          final message = str(
            raw['message'],
            str(jsonMap(raw['data'])['message'], str(raw['name'])),
          );
          if (message.isNotEmpty && raw['name'] != 'MessageAbortedError') {
            error = message;
            _notify();
          }
        }
        _scheduleRepair();
        if (_knownSession(sid).isNotEmpty) {
          _upsertSession(sid, {
            'time': {'updated': time},
          });
        }
      case 'session.inbox.delivery.changed':
        if (selected) unawaited(refreshQueue());
      case 'session.inbox.enqueued':
        if (!selected) return;
        final item = jsonMap(data['item']);
        final queueId = str(data['inboxID'], str(item['id']));
        if (item['type'] == 'user' &&
            item['delivery'] == 'queue' &&
            queueId.isNotEmpty) {
          _removeQueued(queueId);
          queued = [
            ...queued,
            {...item, 'id': queueId},
          ];
          _notify();
          return;
        }
        final payload = jsonMap(item['payload']);
        final message = normalizeMessage({
          ...payload,
          'id': str(data['inboxID'], str(item['id'])),
          'type': item['type'],
          'time': {'created': time},
        }, sid);
        if (message != null &&
            const {'user', 'synthetic'}.contains(item['type'])) {
          _upsertMessage(
            str(jsonMap(message['info'])['id']),
            info: jsonMap(message['info']),
            parts: rowsOf(message['parts']),
          );
        }
      case 'session.inbox.delivered':
        if (selected) {
          final id = str(data['inboxID']);
          final item = queued.where((row) => row['id'] == id).firstOrNull;
          _removeQueued(id);
          if (item != null) {
            final delivered = normalizeMessage({
              ...jsonMap(item['payload']),
              'id': id,
              'type': 'user',
              'time': {'created': time},
            }, sid);
            if (delivered != null && _knownMessage(id).isEmpty) {
              _upsertMessage(
                id,
                info: jsonMap(delivered['info']),
                parts: rowsOf(delivered['parts']),
              );
            } else {
              _notify();
            }
          } else if (_knownMessage(id).isNotEmpty) {
            _upsertMessage(
              id,
              info: {
                'time': {'created': time},
              },
            );
          }
          _scheduleRepair();
        }
      case 'message.updated':
        if (selected) _upsertMessage(str(info['id']), info: info);
      case 'session.inbox.cancelled':
      case 'message.removed':
        if (!selected) return;
        final id = str(data['inboxID'], mid);
        _removeQueued(id);
        _messageChanges[id] = ++_messageRevision;
        messages = messages
            .where((entry) => jsonMap(entry['info'])['id'] != id)
            .toList();
        _notify();
      case 'message.part.updated':
        if (selected) _part(mid, str(part['id']), part);
      case 'message.part.delta':
        if (selected) {
          _part(
            mid,
            str(data['partID']),
            const {},
            delta: str(data['delta']),
            field: str(data['field'], 'text'),
          );
        }
      case 'message.part.removed':
        if (selected && _knownMessage(mid).isNotEmpty) {
          _upsertMessage(
            mid,
            parts: rowsOf(
              _knownMessage(mid)['parts'],
            ).where((entry) => entry['id'] != data['partID']).toList(),
          );
        }
      case 'session.step.started':
        if (selected) {
          _setBusy(true);
          final model = jsonMap(data['model']);
          _upsertMessage(
            mid,
            info: {
              'role': 'assistant',
              'time': {'created': data['started'] ?? time},
              'agent': data['agent'],
              'modelID': model['id'],
              'providerID': model['providerID'],
            },
          );
        }
      case 'session.step.ended':
      case 'session.step.failed':
        if (selected) {
          _upsertMessage(
            mid,
            info: {
              'time': {'completed': time},
              'finish': data['finish'],
              if (data['error'] != null) 'error': data['error'],
            },
          );
        }
      case 'session.text.started':
      case 'session.text.delta':
      case 'session.text.ended':
      case 'session.reasoning.started':
      case 'session.reasoning.delta':
      case 'session.reasoning.ended':
        if (!selected || mid.isEmpty) return;
        final kind = type.split('.')[1];
        if (_knownMessage(mid).isEmpty) {
          _upsertMessage(
            mid,
            info: {
              'time': {'created': time},
            },
          );
        }
        _part(
          mid,
          '$mid:$kind:${data['ordinal'] ?? 0}',
          {
            'type': kind,
            if (type.endsWith('.ended') && data['text'] is String)
              'text': data['text'],
          },
          delta: type.endsWith('.delta') ? str(data['delta']) : null,
        );
      case 'session.tool.input.started':
      case 'session.tool.input.ended':
      case 'session.tool.called':
      case 'session.tool.success':
      case 'session.tool.failed':
        if (selected && str(data['id']).isNotEmpty && mid.isNotEmpty) {
          final call = str(data['id']);
          final previous =
              rowsOf(
                _knownMessage(mid)['parts'],
              ).where((item) => item['id'] == call).firstOrNull ??
              {};
          _part(
            mid,
            call,
            normalizeTool({
              'id': call,
              'name': str(data['name'], str(previous['tool'])),
              'state': {
                ...jsonMap(previous['state']),
                'status': switch (type) {
                  'session.tool.success' => 'completed',
                  'session.tool.failed' => 'error',
                  'session.tool.called' => 'running',
                  _ => 'pending',
                },
                if (data['input'] != null) 'input': data['input'],
                if (data['content'] != null) 'content': data['content'],
                if (data['error'] != null) 'error': data['error'],
              },
            }),
          );
        }
      case 'session.message.content.updated':
      case 'session.revert.committed':
        if (selected) _scheduleRepair();
      case 'permission.asked':
        final request = normalizePermission(
          data,
          path.isEmpty ? directory : path,
        );
        if (request != null &&
            sessionId != null &&
            _belongs(request, sessionId!, directory)) {
          _changeRequest(false, str(request['id']), request);
        }
      case 'permission.replied':
        final id = str(data['requestID'], str(data['id']));
        if (selected ||
            sid == 'global' ||
            permissions.any((item) => item['id'] == id)) {
          _changeRequest(false, id);
        }
      case 'form.created':
      case 'question.asked':
        final request = normalizeQuestion(
          type == 'form.created' ? form : data,
          path.isEmpty ? directory : path,
          form: type == 'form.created',
        );
        if (request != null &&
            sessionId != null &&
            _belongs(request, sessionId!, directory)) {
          _changeRequest(true, str(request['id']), request);
        }
      case 'form.replied':
      case 'form.cancelled':
      case 'form.settled':
      case 'question.replied':
      case 'question.rejected':
        final id = str(data['requestID'], str(data['formID'], str(data['id'])));
        if (selected ||
            sid == 'global' ||
            questions.any((item) => item['id'] == id)) {
          _changeRequest(true, id);
        }
      case 'project.updated':
      case 'openchamber:node-stream':
        _scheduleList();
        _scheduleRepair();
      case 'provider.updated':
      case 'model.updated':
      case 'agent.updated':
        if (path.isEmpty || path == directory) {
          unawaited(_loadCatalog(directory));
        }
    }
  }
}
