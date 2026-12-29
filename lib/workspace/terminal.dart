part of '../workspace.dart';

class _WorkTerminal extends StatefulWidget {
  const _WorkTerminal({
    required this.api,
    required this.directory,
    required this.visible,
  });
  final OcApi api;
  final String directory;
  final bool visible;

  @override
  State<_WorkTerminal> createState() => _WorkTerminalState();
}

class _TerminalTab {
  _TerminalTab({
    required this.id,
    this.running = true,
    this.interactive = true,
    required this.label,
  });
  final String id;
  final bool interactive;
  String label;
  bool running;
  bool ready = false;
  int sequence = -1;
  final terminal = xt.Terminal(maxLines: 5000);
  final controller = xt.TerminalController();
  final focus = FocusNode();

  void dispose() {
    controller.dispose();
    focus.dispose();
  }
}

class _WorkTerminalState extends State<_WorkTerminal> {
  final _tabs = <_TerminalTab>[];
  _TerminalTab? _active;
  OcSocket? _socket;
  StreamSubscription<dynamic>? _subscription;
  Timer? _resizeTimer, _ping, _reconnect;
  Object? _error;
  bool _loading = true, _busy = false, _connecting = false, _replaying = false;
  bool _ctrl = false, _alt = false;
  int _connectionId = 0, _cols = 80, _rows = 24;
  int _tabNumber = 0, _failures = 0;
  Map<String, String> get _query => {'directory': widget.directory};

  @override
  void initState() {
    super.initState();
    _list();
  }

  @override
  void didUpdateWidget(covariant _WorkTerminal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visible == widget.visible) return;
    if (widget.visible) {
      if (_active != null) unawaited(_connect());
    } else {
      _active?.focus.unfocus();
      _disconnect();
    }
  }

  @override
  void dispose() {
    _disconnect();
    for (final tab in _tabs) {
      tab.dispose();
    }
    super.dispose();
  }

  Future<void> _list() async {
    if (widget.directory.isEmpty) {
      setState(() => _loading = false);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final raw = _map(
        await widget.api.get(
          '/api/terminal/sessions',
          query: {..._query, 'cwd': widget.directory},
        ),
      );
      if (!mounted) return;
      final rows = raw['sessions'] is List
          ? (raw['sessions'] as List).whereType<Map>().map(_map).toList()
          : <_Row>[];
      setState(() {
        for (final row in rows) {
          final id = _text(row['sessionId']);
          if (id.isNotEmpty && !_tabs.any((tab) => tab.id == id)) {
            _tabs.add(
              _tab(
                id,
                running: row['status'] == 'running',
                interactive: row['mode'] != 'command',
              ),
            );
          }
        }
        _active ??= _tabs.firstOrNull;
        _loading = false;
      });
      if (_active != null) unawaited(_connect());
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error;
      });
    }
  }

  _TerminalTab _tab(String id, {bool running = true, bool interactive = true}) {
    final label = tr(context, '终端 ${++_tabNumber}', 'Terminal $_tabNumber');
    final tab = _TerminalTab(
      id: id,
      running: running,
      interactive: interactive,
      label: label,
    );
    tab.terminal.onOutput = (data) {
      if (_active == tab && tab.ready && tab.running && !_replaying) {
        _input(data);
      }
    };
    tab.terminal.onResize = (cols, rows, _, _) {
      if (_active != tab ||
          !widget.visible ||
          _replaying ||
          cols < 2 ||
          rows < 2) {
        return;
      }
      _cols = cols.clamp(2, 1000);
      _rows = rows.clamp(2, 500);
      _queueResize(tab);
    };
    return tab;
  }

  String _hex(Color color) =>
      '#${(color.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0')}';

  Map<String, dynamic> _settings() {
    final c = oc(context);
    return {
      'cwd': widget.directory,
      'cols': _cols,
      'rows': _rows,
      'themeMode': Theme.of(context).brightness.name,
      'terminalBackground': _hex(c.bg),
      'terminalForeground': _hex(c.fg),
    };
  }

  Future<void> _create() async {
    if (_busy || widget.directory.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = _map(
        await widget.api.post(
          '/api/terminal/create',
          query: _query,
          body: _settings(),
        ),
      );
      if (!mounted) return;
      final id = _text(res['sessionId']);
      if (id.isEmpty) {
        throw StateError(tr(context, '无法创建终端', 'Could not create terminal'));
      }
      final tab = _tab(id, running: res['status'] != 'exited');
      setState(() => _tabs.add(tab));
      _select(tab);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _select(_TerminalTab tab) {
    final previous = _active;
    if (previous == tab) {
      unawaited(_connect());
      return;
    }
    previous?.focus.unfocus();
    if (previous != null) {
      _send('detach', id: previous.id);
      previous.ready = false;
    }
    setState(() {
      _active = tab;
      _error = null;
      _ctrl = _alt = false;
    });
    if (!_send('attach', id: tab.id)) unawaited(_connect());
  }

  bool _send(String type, {String? id, String? data}) {
    final socket = _socket;
    if (socket == null || !socket.isOpen) return false;
    try {
      final frame = utf8.encode(
        jsonEncode({'t': type, 'v': 3, 's': ?id, 'd': ?data}),
      );
      socket.add([1, ...frame]);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _connect() async {
    if (_connecting || !widget.visible || _socket != null || _active == null) {
      return;
    }
    _reconnect?.cancel();
    final generation = ++_connectionId;
    setState(() => _connecting = true);
    try {
      final socket = await widget.api.socket('/api/terminal/ws', query: _query);
      if (!mounted || !widget.visible || generation != _connectionId) {
        unawaited(socket.close());
        return;
      }
      _socket = socket;
      _subscription = socket.stream.listen(
        (dynamic message) => _receive(message, generation),
        onError: (Object error) => _connectionLost(generation, error),
        onDone: () => _connectionLost(generation),
        cancelOnError: true,
      );
      _send('hello');
      final active = _active;
      if (active != null) _send('attach', id: active.id);
      _ping = Timer.periodic(const Duration(seconds: 45), (_) => _send('ping'));
      if (active != null) unawaited(_touch(active));
      setState(() => _connecting = false);
    } catch (error) {
      if (mounted && generation == _connectionId) {
        _connectionLost(generation, error);
      }
    }
  }

  Future<void> _touch(_TerminalTab tab) async {
    try {
      await widget.api.post(
        '/api/terminal/touch',
        query: _query,
        body: {
          'sessionIds': [tab.id],
        },
      );
    } catch (_) {
      // A failed idle touch does not invalidate an attached stream.
    }
  }

  void _disconnect() {
    _connectionId++;
    _connecting = false;
    _active?.ready = false;
    _resizeTimer?.cancel();
    _reconnect?.cancel();
    _ping?.cancel();
    unawaited(_subscription?.cancel());
    _subscription = null;
    final socket = _socket;
    _socket = null;
    if (socket != null) unawaited(socket.close());
  }

  void _connectionLost(int generation, [Object? error]) {
    if (!mounted || generation != _connectionId) return;
    _disconnect();
    setState(
      () => _error =
          error ?? StateError(tr(context, '终端连接已断开', 'Terminal disconnected')),
    );
    if (!widget.visible || _active == null) return;
    _failures++;
    final delay = 1 << min(3, _failures - 1);
    _reconnect = Timer(Duration(seconds: delay), _connect);
  }

  void _receive(dynamic raw, int generation) {
    if (!mounted || generation != _connectionId) return;
    final _Row frame;
    try {
      final String data;
      if (raw is String) {
        data = raw;
      } else if (raw is List<int> && raw.isNotEmpty) {
        data = utf8.decode(raw.first == 1 ? raw.skip(1).toList() : raw);
      } else {
        return;
      }
      frame = _map(jsonDecode(data));
    } catch (_) {
      return;
    }
    final type = _text(frame['t']);
    final tab = _active;
    if (tab == null || (frame['s'] != null && frame['s'] != tab.id)) return;
    if (type == 'error') {
      setState(() {
        _error = StateError(_text(frame['message']));
        if (frame['fatal'] == true) tab.ready = false;
      });
      return;
    }
    final sequence = _num(frame['q']).toInt();
    if (type == 'snapshot' || type == 'restarted') {
      _failures = 0;
      tab.sequence = sequence;
      _replaying = true;
      try {
        final cols = _num(frame['cols']).toInt();
        final rows = _num(frame['rows']).toInt();
        if (cols > 0 && rows > 0) tab.terminal.resize(cols, rows);
        tab.terminal.write(
          '\x1bc\x1b[3J\x1b[2J\x1b[H${_text(frame['history'])}',
        );
        if (_cols > 1 && _rows > 1) tab.terminal.resize(_cols, _rows);
      } finally {
        _replaying = false;
      }
      setState(() {
        _error = null;
        tab.ready = true;
        tab.running = type == 'restarted' || frame['status'] == 'running';
      });
      _queueResize(tab);
    } else if (sequence > tab.sequence && tab.ready) {
      tab.sequence = sequence;
      if (type == 'output') tab.terminal.write(_text(frame['d']));
      if (type == 'exit') {
        final code = frame['exitCode'];
        tab.terminal.write(
          '\r\n[${tr(context, '进程已退出', 'Process exited')}${code is num ? ' ($code)' : ''}]\r\n',
        );
        setState(() => tab.running = false);
      }
    }
  }

  void _queueResize(_TerminalTab tab) {
    if (_replaying || !tab.ready || !tab.running) return;
    _resizeTimer?.cancel();
    _resizeTimer = Timer(const Duration(milliseconds: 160), () async {
      if (!mounted || !widget.visible || _active != tab || !tab.running) return;
      try {
        await widget.api.post(
          '/api/terminal/${Uri.encodeComponent(tab.id)}/resize',
          query: _query,
          body: {'cols': _cols, 'rows': _rows},
        );
      } catch (_) {
        // Resizing can race a process ending; the stream reports termination.
      }
    });
  }

  void _input(String data, {bool modifiers = true}) {
    final tab = _active;
    if (tab == null || !tab.ready || !tab.running || data.isEmpty) return;
    if (modifiers && (_ctrl || _alt)) {
      if (_ctrl && data.length == 1) {
        final code = data.toUpperCase().codeUnitAt(0);
        if (code >= 64 && code <= 95) data = String.fromCharCode(code & 31);
        if (code == 32) data = '\x00';
        if (code == 63) data = '\x7f';
      }
      if (_alt) data = '\x1b$data';
      setState(() => _ctrl = _alt = false);
    }
    if (!_send('write', id: tab.id, data: data)) unawaited(_connect());
  }

  Future<void> _restart() async {
    final tab = _active;
    if (_busy || tab == null || !tab.interactive) return;
    final accepted = await _confirmWork(
      context,
      tr(context, '重启终端', 'Restart terminal'),
      tr(
        context,
        '此操作会结束当前进程并启动新的 shell。',
        'This ends the current process and starts a new shell.',
      ),
    );
    if (!mounted || !accepted) return;
    setState(() => _busy = true);
    try {
      await widget.api.post(
        '/api/terminal/${Uri.encodeComponent(tab.id)}/restart',
        query: _query,
        body: _settings(),
      );
      if (mounted) unawaited(_connect());
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _close(_TerminalTab tab) async {
    if (_busy) return;
    final accepted =
        !tab.running ||
        await _confirmWork(
          context,
          tr(context, '关闭终端', 'Close terminal'),
          tr(
            context,
            '关闭 ${tab.label} 将结束其进程。',
            'Closing ${tab.label} will end its process.',
          ),
        );
    if (!accepted || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.api.delete(
        '/api/terminal/${Uri.encodeComponent(tab.id)}',
        query: _query,
      );
      if (!mounted) return;
      final current = _active == tab;
      final next = _tabs.where((other) => other != tab).firstOrNull;
      if (current) {
        if (next != null) {
          _select(next);
        } else {
          _disconnect();
          _active = null;
        }
      }
      setState(() => _tabs.remove(tab));
      WidgetsBinding.instance.addPostFrameCallback((_) => tab.dispose());
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copy() async {
    final active = _active;
    final selection = active?.controller.selection;
    if (active == null || selection == null) return;
    await Clipboard.setData(
      ClipboardData(text: active.terminal.buffer.getText(selection)),
    );
    if (mounted) _workToast(context, tr(context, '已复制选区', 'Selection copied'));
  }

  Future<void> _paste() async {
    final tab = _active;
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (mounted &&
        tab != null &&
        tab == _active &&
        tab.ready &&
        tab.running &&
        data?.text != null) {
      tab.terminal.paste(data!.text!);
    }
  }

  Widget _quick(
    String label,
    String data, {
    bool enabled = true,
    bool selected = false,
    VoidCallback? action,
  }) => Padding(
    padding: const EdgeInsets.only(right: 4),
    child: InkWell(
      borderRadius: BorderRadius.circular(5),
      onTap: !enabled ? null : action ?? () => _input(data),
      child: Ink(
        decoration: BoxDecoration(
          color: selected ? oc(context).hover : null,
          border: Border.all(color: oc(context).edge),
          borderRadius: BorderRadius.circular(5),
        ),
        height: 29,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Center(
          child: Text(
            label,
            style: _workText(
              context,
              size: 12,
              color: selected
                  ? oc(context).primary
                  : enabled
                  ? oc(context).fg
                  : oc(context).muted,
            ),
          ),
        ),
      ),
    ),
  );

  xt.TerminalTheme _theme() {
    final c = oc(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final normal = dark ? const Color(0xff77a8d7) : const Color(0xff406eaa);
    final magenta = dark ? const Color(0xffc381b5) : const Color(0xff964d87);
    final cyan = dark ? const Color(0xff68b6af) : const Color(0xff327d78);
    return xt.TerminalTheme(
      cursor: c.fg,
      selection: c.primary.withValues(alpha: .35),
      foreground: c.fg,
      background: c.bg,
      black: c.bg,
      white: c.fg,
      red: c.error,
      green: c.success,
      yellow: c.warning,
      blue: normal,
      magenta: magenta,
      cyan: cyan,
      brightBlack: c.muted,
      brightRed: c.error,
      brightGreen: c.success,
      brightYellow: c.warning,
      brightBlue: normal,
      brightMagenta: magenta,
      brightCyan: cyan,
      brightWhite: c.fg,
      searchHitBackground: c.hover,
      searchHitBackgroundCurrent: c.primary,
      searchHitForeground: c.onPrimary,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = oc(context);
    final active = _active;
    final enabled = active != null && active.ready && active.running;
    if (widget.directory.isEmpty) {
      return _workMessage(
        context,
        tr(context, '没有工作目录', 'No working directory'),
      );
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 2, 10, 3),
          child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final tab in _tabs)
                        Ink(
                          decoration: BoxDecoration(
                            color: tab == active ? c.hover : null,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Row(
                            children: [
                              InkWell(
                                onTap: () => _select(tab),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 6,
                                  ),
                                  child: Text(
                                    tab.label,
                                    style: _workText(context, size: 12),
                                  ),
                                ),
                              ),
                              if (tab == active)
                                _WorkButton(
                                  'close',
                                  tr(context, '关闭终端', 'Close terminal'),
                                  _busy ? null : () => _close(tab),
                                  size: 24,
                                  glyph: 13,
                                ),
                            ],
                          ),
                        ),
                      _WorkButton(
                        'add',
                        tr(context, '新建终端', 'New terminal'),
                        _loading || _busy ? null : _create,
                        size: 29,
                        glyph: 16,
                      ),
                    ],
                  ),
                ),
              ),
              _WorkButton(
                'restart',
                tr(context, '重启终端', 'Restart terminal'),
                _busy || active?.interactive != true ? null : _restart,
                size: 29,
                glyph: 16,
              ),
              _WorkButton(
                'file-copy',
                tr(context, '复制选区', 'Copy selection'),
                active == null ? null : _copy,
                size: 29,
                glyph: 16,
              ),
              _WorkButton(
                'clipboard',
                tr(context, '粘贴', 'Paste'),
                enabled ? _paste : null,
                size: 29,
                glyph: 16,
              ),
            ],
          ),
        ),
        if (_error != null && active != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _errorText(_error!),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: _workText(context, color: c.error, size: 12),
                  ),
                ),
                _WorkButton(
                  'refresh',
                  tr(context, '重新连接', 'Reconnect'),
                  _connecting
                      ? null
                      : () {
                          _disconnect();
                          unawaited(_connect());
                        },
                  size: 30,
                  glyph: 15,
                ),
              ],
            ),
          ),
        Expanded(
          child: active == null
              ? _loading
                    ? _workLoading(context)
                    : _error != null
                    ? _workMessage(
                        context,
                        _errorText(_error!),
                        error: true,
                        retry: _list,
                      )
                    : Center(
                        child: OutlinedButton.icon(
                          onPressed: _busy ? null : _create,
                          icon: OcIcon('terminal', size: 16, color: c.muted),
                          label: Text(tr(context, '新建终端', 'New terminal')),
                        ),
                      )
              : Stack(
                  children: [
                    Positioned.fill(
                      child: xt.TerminalView(
                        active.terminal,
                        key: ValueKey(active.id),
                        controller: active.controller,
                        focusNode: active.focus,
                        theme: _theme(),
                        textStyle: const xt.TerminalStyle(fontSize: 13),
                        keyboardAppearance: Theme.of(context).brightness,
                        padding: const EdgeInsets.fromLTRB(16, 12, 6, 12),
                        deleteDetection: true,
                        readOnly: !enabled,
                      ),
                    ),
                    if (_connecting && !active.ready)
                      Positioned.fill(
                        child: IgnorePointer(child: _workLoading(context)),
                      ),
                  ],
                ),
        ),
        if (active != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 5),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _quick('Esc', '\x1b', enabled: enabled),
                    _quick('Tab', '\t', enabled: enabled),
                    _quick(
                      'Ctrl',
                      '',
                      enabled: enabled,
                      selected: _ctrl,
                      action: () => setState(() => _ctrl = !_ctrl),
                    ),
                    _quick(
                      'Alt',
                      '',
                      enabled: enabled,
                      selected: _alt,
                      action: () => setState(() => _alt = !_alt),
                    ),
                    _quick('↑', '\x1b[A', enabled: enabled),
                    _quick('←', '\x1b[D', enabled: enabled),
                    _quick('↓', '\x1b[B', enabled: enabled),
                    _quick('→', '\x1b[C', enabled: enabled),
                    _quick('↵', '\r', enabled: enabled),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
