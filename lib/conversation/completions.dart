part of '../conversation.dart';

class _Completion {
  const _Completion(
    this.prefix,
    this.name,
    this.icon, {
    this.description = '',
    this.id,
    this.path,
  });
  final String prefix;
  final String name;
  final String icon;
  final String description;
  final String? id;
  final String? path;
}

class _Completions extends StatefulWidget {
  const _Completions({
    required this.chat,
    required this.draft,
    required this.controller,
    required this.maxHeight,
    required this.onSelect,
  });
  final ChatState chat;
  final _Draft draft;
  final TextEditingController controller;
  final double maxHeight;
  final VoidCallback onSelect;

  @override
  State<_Completions> createState() => _CompletionsState();
}

class _CompletionsState extends State<_Completions> {
  Timer? _debounce;
  int _revision = 0;
  int _start = 0;
  int _end = 0;
  List<_Completion> _matches = [];
  final _catalog = <String, List<Json>>{};
  String _token = '';
  String? _scopePath;
  String? _failure;
  bool _waiting = false;
  ChatState get chat => widget.chat;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_parse);
    _parse();
  }

  @override
  void didUpdateWidget(_Completions oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_scopePath != chat.directory) _parse();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    widget.controller.removeListener(_parse);
    super.dispose();
  }

  void _parse() {
    final value = widget.controller.value;
    final selection = value.selection;
    final pos =
        selection.isValid &&
            selection.isCollapsed &&
            value.composing.isCollapsed
        ? selection.end
        : 0;
    final before = value.text.substring(0, pos);
    final match = RegExp(r'(?:^|\s)([/@$][^\s/@$]*)$').firstMatch(before);
    String token = match?[1] ?? '';
    if (token.startsWith('/') && token.length != before.length) token = '';
    if (_scopePath != chat.directory) {
      _catalog.clear();
      _scopePath = chat.directory;
    } else if (token == _token && _end == pos) {
      return;
    }
    _debounce?.cancel();
    _start = pos - token.length;
    _end = pos;
    final revision = ++_revision;
    setState(() {
      _token = token;
      _waiting = token.isNotEmpty;
      _matches = [];
      _failure = null;
    });
    if (token.isEmpty) return;
    _debounce = Timer(
      const Duration(milliseconds: 120),
      () => _query(token, revision),
    );
  }

  Future<void> _query(String token, int revision) async {
    final prefix = token[0];
    final term = token.substring(1).toLowerCase();
    final items = <_Completion>[];
    bool current() =>
        mounted && revision == _revision && _scopePath == chat.directory;
    try {
      if (prefix == '@') {
        for (final a in chat.agents) {
          if (str(a['name']).toLowerCase().contains(term)) {
            items.add(
              _Completion(
                prefix,
                str(a['name']),
                'ai-agent',
                description: str(a['description']),
              ),
            );
          }
        }
        if (items.isNotEmpty && current()) {
          setState(() => _matches = [...items]);
        }
        final response = jsonMap(
          dataOf(
            await chat.api.get(
              '/api/fs/search',
              query: {..._scope(chat), 'query': term, 'limit': '22'},
            ),
          ),
        );
        if (!current()) return;
        for (final f in rowsOf(response['files'])) {
          if (str(f['path']).isEmpty) continue;
          items.add(
            _Completion(
              prefix,
              str(f['relativePath'], str(f['name'])),
              'file',
              path: str(f['path']),
            ),
          );
        }
      } else {
        final command = prefix == '/';
        if (command) {
          for (final entry in _presets.entries) {
            if (entry.key == 'summary' && chat.sessionId == null) continue;
            final label = entry.value.label(context);
            if ('${entry.key} $label'.toLowerCase().contains(term)) {
              items.add(
                _Completion(
                  prefix,
                  entry.key,
                  entry.value.icon,
                  description: label,
                ),
              );
            }
          }
          if (items.isNotEmpty && current()) {
            setState(() => _matches = [...items]);
          }
        }
        final rows =
            _catalog[prefix] ??
            rowsOf(
              dataOf(
                await chat.api.get(
                  command ? '/api/command' : '/api/skill',
                  query: _scope(chat),
                ),
              ),
            );
        if (!current()) return;
        _catalog[prefix] = rows;
        for (final row in rows) {
          final name = str(row['name'], str(row['id']));
          if (name.isEmpty || command && _presets.containsKey(name)) continue;
          if (command) widget.draft.commands.add(name);
          if (!command) widget.draft.skills[name] = str(row['id'], name);
          if (!'$name ${str(row['description'])}'.toLowerCase().contains(
            term,
          )) {
            continue;
          }
          items.add(
            _Completion(
              prefix,
              name,
              command ? 'slash-commands-2' : 'book-open',
              description: str(row['description']),
              id: str(row['id'], name),
            ),
          );
        }
      }
    } catch (error) {
      if (current() && items.isEmpty) _failure = '$error';
    }
    if (current()) {
      setState(() {
        _waiting = false;
        _matches = items;
      });
    }
  }

  void _choose(_Completion entry) {
    final editor = widget.controller;
    if (_end > editor.text.length ||
        editor.text.substring(_start, _end) != _token) {
      return;
    }
    if (entry.prefix == '@') {
      if (entry.path != null) {
        final path = entry.path!;
        final url = Uri.file(
          path,
          windows: path.contains('\\') || RegExp(r'^[a-zA-Z]:/').hasMatch(path),
        ).toString();
        if (!widget.draft.files.any((f) => f['url'] == url)) {
          widget.draft.files.add({
            'type': 'file',
            'filename': _nameOf(path),
            'url': url,
            'mime': _mime(path),
          });
        }
      } else {
        widget.draft.mentions.add(entry.name);
      }
    }
    final replacement = '${entry.prefix}${entry.name} ';
    editor.value = TextEditingValue(
      text: editor.text.replaceRange(_start, _end, replacement),
      selection: TextSelection.collapsed(offset: _start + replacement.length),
    );
    widget.onSelect();
  }

  @override
  Widget build(BuildContext context) {
    final c = oc(context);
    if (_token.isEmpty || _waiting && _matches.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: DecoratedBox(
        decoration: _raised(context, radius: 12),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: widget.maxHeight),
          child: _matches.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    _failure ?? tr(context, '没有匹配结果', 'No matches'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: c.muted, fontSize: 13),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(5),
                  primary: false,
                  shrinkWrap: true,
                  itemCount: _matches.length,
                  itemBuilder: (context, i) {
                    final entry = _matches[i];
                    return _ChoiceRow(
                      item: _Choice(
                        entry,
                        '${entry.prefix}${entry.name}',
                        detail: entry.description,
                        icon: entry.icon,
                      ),
                      onTap: () => _choose(entry),
                    );
                  },
                ),
        ),
      ),
    );
  }
}

Future<String> _chatDirectory(ChatState chat) async {
  final home = jsonMap(dataOf(await chat.api.get('/api/fs/home')));
  var root = str(home['chatsRoot']);
  if (root.isEmpty && str(home['home']).isNotEmpty) {
    root = '${home['home']}/.config/openchamber/chats';
  }
  if (root.isEmpty) throw const FormatException('Missing chatsRoot');
  final date = DateTime.now().toIso8601String().substring(0, 10);
  final random = math.Random.secure();
  final id = List.generate(
    16,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
  final path =
      '${root.replaceAll('\\', '/').replaceFirst(RegExp(r'/$'), '')}/$date/session-$id';
  await chat.api.post('/api/fs/mkdir', body: {'path': path});
  return path;
}

String _contextId() {
  const chars =
      '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz';
  final random = math.Random.secure();
  final timestamp =
      (DateTime.now().millisecondsSinceEpoch * 4096 + 1) & 0xffffffffffff;
  return 'msg_${timestamp.toRadixString(16).padLeft(12, '0')}${List.generate(14, (_) => chars[random.nextInt(chars.length)]).join()}';
}

/// Default prompts use ChatState's optimistic message and reconciliation. Commands,
/// queues and structured mentions have extra fields on the OpenCode 2.x wire.
Future<bool> _submit(
  ChatState chat,
  _Draft draft,
  String text,
  List<Json> files,
  bool queue,
  bool Function() mounted,
  ValueChanged<String> onCreated,
) async {
  var path = chat.directory;
  var sid = chat.sessionId;
  bool current() =>
      mounted() && chat.sessionId == sid && chat.directory == path;
  final armed = draft.goalArmed;
  final match = armed
      ? null
      : RegExp(r'^/([^\s]+)(?:\s+([\s\S]*))?$').firstMatch(text.trim());
  final name = match?[1]?.toLowerCase();
  final preset = name == 'summary' && sid == null ? null : _presets[name];
  final command =
      preset == null && match != null && draft.commands.contains(match[1]);
  final skills = [
    for (final e in draft.skills.entries)
      if (RegExp(
        '(?:^|\\s)\\\$${RegExp.escape(e.key)}(?=\\s|\$)',
      ).hasMatch(text))
        {'id': e.value},
  ];
  final agents = [
    for (final name in draft.mentions)
      for (final found in RegExp(
        '(?:^|\\s)(@${RegExp.escape(name)})(?=\\s|\$)',
      ).allMatches(text))
        {
          'name': name,
          'mention': {
            'start': found.end - found[1]!.length,
            'end': found.end,
            'text': found[1],
          },
        },
  ];
  final customPrompt =
      armed ||
      queue ||
      command ||
      skills.isNotEmpty ||
      agents.isNotEmpty ||
      preset != null;
  final create =
      sid == null &&
      (customPrompt ||
          draft.lead ||
          draft.permissionMode != null ||
          _unscoped(path));
  final model = <String, dynamic>{
    if (chat.providerId.isNotEmpty &&
        chat.modelId.isNotEmpty &&
        chat.providerId != 'auto' &&
        chat.modelId != 'auto') ...{
      'providerID': chat.providerId,
      'id': chat.modelId,
      if (chat.variant.isNotEmpty && chat.variant != 'default')
        'variant': chat.variant,
    },
  };
  final agent = str(
    chat.agents.where((a) => a['name'] == chat.agent).firstOrNull?['id'],
    chat.agent,
  );
  final prompt = preset == null
      ? null
      : await _presetPrompt(chat, preset, match?[2]?.trim() ?? '');
  if (!current()) return false;
  if (create) {
    final location = _unscoped(path) ? await _chatDirectory(chat) : path;
    if (!current()) return false;
    final created = jsonMap(
      dataOf(
        await chat.api.post(
          '/api/session',
          query: {'directory': location},
          body: {
            'location': {'directory': location},
            if (agent.isNotEmpty) 'agent': agent,
            if (model.isNotEmpty) 'model': model,
            if (draft.lead || draft.permissionMode != null)
              'metadata': {
                if (draft.lead)
                  'openchamber': {
                    'lead': {'at': DateTime.now().millisecondsSinceEpoch},
                  },
                if (draft.permissionMode != null)
                  'permissions': {'mode': draft.permissionMode},
              },
          },
        ),
      ),
    );
    if (!current()) return false;
    sid = str(created['id']);
    if (sid.isEmpty) throw const FormatException('Missing session id');
    onCreated(sid);
    path = location;
    await chat.selectSession(sid, path);
    if (!current() || chat.error != null) return false;
  }
  if (!customPrompt) {
    await chat.send(text, files: files);
    return chat.error == null && (sid == null || current());
  }
  if (sid == null || !current()) return false;
  final session = '/api/session/${Uri.encodeComponent(sid)}';
  final scope = _scope(chat);
  if (!create) {
    final active = chat.sessions.where((s) => s['id'] == sid).firstOrNull;
    if (model.isNotEmpty && !mapEquals(model, jsonMap(active?['model']))) {
      await chat.api.post(
        '$session/model',
        query: scope,
        body: {'model': model},
      );
      if (!current()) return false;
    }
    if (agent.isNotEmpty && agent != active?['agent']) {
      await chat.api.post(
        '$session/agent',
        query: scope,
        body: {'agent': agent},
      );
      if (!current()) return false;
    }
  }
  if (armed) {
    if (!await _activateGoal(chat, sid, text, current)) return false;
    draft.goalArmed = false;
    if (!current()) return false;
  }
  if (armed || prompt != null && prompt.instructions.trim().isNotEmpty) {
    await chat.api.post(
      '$session/synthetic',
      query: scope,
      body: {
        'id': _contextId(),
        'text': armed ? _goalIntro : prompt!.instructions,
        'resume': false,
        if (queue) 'delivery': 'queue',
      },
    );
    if (!current()) return false;
  }
  await chat.submitCustomPrompt(
    '$session/${command ? 'command' : 'prompt'}',
    query: scope,
    body: {
      if (command) 'name': match[1],
      'text': command ? (match[2] ?? '') : prompt?.text ?? text,
      if (!command && skills.isNotEmpty) 'skills': skills,
      if (!command && agents.isNotEmpty) 'agents': agents,
      if (queue) 'delivery': 'queue',
      if (files.isNotEmpty)
        'files': [
          for (final f in files) {'uri': f['url'], 'name': f['filename']},
        ],
    },
  );
  if (current()) unawaited(queue ? chat.refreshQueue() : chat.refresh());
  return true;
}
