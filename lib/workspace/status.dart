part of '../workspace.dart';

class _WorkStatus extends StatefulWidget {
  const _WorkStatus({
    super.key,
    required this.api,
    required this.directory,
    required this.sessionId,
    required this.visible,
    required this.openGit,
    required this.hidden,
    required this.expanded,
  });

  final OcApi api;
  final String directory;
  final String? sessionId;
  final bool visible;
  final VoidCallback openGit;
  final Set<String> hidden, expanded;

  @override
  State<_WorkStatus> createState() => _WorkStatusState();
}

class _WorkStatusState extends State<_WorkStatus> {
  Timer? _timer;
  _Row _git = {}, _mcp = {}, _tasks = {}, _session = {}, _run = {};
  List<_Row> _messages = [], _subagents = [], _pinned = [];
  List<_Row> _providers = [];
  Object? _error;
  bool _loading = true, _refreshing = false;
  int _generation = 0;
  Set<String> get _hidden => widget.hidden;
  Set<String> get _expanded => widget.expanded;
  static const _sections = {
    'session': ('会话', 'Session'),
    'repository': ('项目', 'Project'),
    'subagents': ('子智能体', 'Subagents'),
    'tasks': ('任务', 'Tasks'),
    'mcp': ('MCP', 'MCP'),
    'pinned': ('已置顶', 'Pinned'),
    'context': ('上下文细分', 'Context breakdown'),
  };

  @override
  void initState() {
    super.initState();
    _configure();
  }

  @override
  void didUpdateWidget(covariant _WorkStatus oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sessionId != widget.sessionId ||
        oldWidget.directory != widget.directory ||
        oldWidget.api != widget.api) {
      _generation++;
      _refreshing = false;
      _loading = true;
      _git = _mcp = _tasks = _session = _run = {};
      _messages = _subagents = _pinned = _providers = [];
      _configure();
    } else if (oldWidget.visible != widget.visible) {
      _configure();
    }
  }

  void _configure() {
    _timer?.cancel();
    if (!widget.visible) return;
    unawaited(_refresh());
    _timer = Timer.periodic(const Duration(seconds: 12), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_refreshing || !widget.visible) return;
    _refreshing = true;
    final generation = _generation;
    final directory = widget.directory;
    final api = widget.api;
    final query = {'directory': directory};
    final session = widget.sessionId;
    final route = session == null
        ? null
        : '/api/session/${Uri.encodeComponent(session)}';
    Object? failure;
    Future<dynamic> fetch(
      String path, {
      Map<String, String> extra = const {},
      bool required = false,
    }) async {
      try {
        return await api.get(path, query: {...query, ...extra});
      } catch (error) {
        if (required) failure ??= error;
        return null;
      }
    }

    final results = await Future.wait<dynamic>([
      if (directory.isNotEmpty &&
          !directory.replaceAll('\\', '/').contains('/openchamber/chats/'))
        fetch('/api/git/status', required: route == null)
      else
        Future.value(null),
      fetch('/api/mcp'),
      route == null ? Future.value(null) : fetch(route, required: true),
      route == null
          ? Future.value(null)
          : fetch('$route/message', extra: {'limit': '35'}),
      route == null ? Future.value(null) : fetch('$route/children'),
      session == null || directory.isEmpty
          ? Future.value(null)
          : fetch('/api/session-todos/${Uri.encodeComponent(session)}'),
      route == null ? Future.value(null) : fetch('/api/session/status'),
      _providers.isNotEmpty || route == null
          ? Future.value(null)
          : fetch('/api/config/providers'),
      _loading && directory.isNotEmpty
          ? _readProjectRoot(api, directory)
                .then(
                  (path) => api.get(
                    '/api/project-context/${_projectId(path)}',
                    query: query,
                  ),
                )
                .catchError((Object _) => null)
          : Future.value(null),
    ]);
    if (!mounted || _generation != generation) return;
    setState(() {
      _refreshing = false;
      _loading = false;
      _error = failure;
      if (results[0] != null) _git = _map(results[0]);
      if (results[1] != null) _mcp = _map(results[1]);
      if (results[2] != null) _session = _map(results[2]);
      if (results[3] != null) _messages = _rows(results[3]);
      if (results[4] != null) _subagents = _rows(results[4]);
      if (results[5] != null) _tasks = _map(results[5]);
      if (results[6] != null) _run = _map(_map(results[6])[session]);
      if (results[7] != null) _providers = _rows(_map(results[7])['providers']);
      if (results[8] != null) {
        _pinned = _rows(
          _map(results[8])['notes'],
        ).where((n) => n['pinned'] == true).toList();
      }
    });
  }

  Future<void> showSections() async {
    await showBackSheet<void>(
      context: context,
      backgroundColor: oc(context).bg,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, updateSheet) => SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _detailHeader(
                  context,
                  tr(context, '面板区块', 'Panel sections'),
                  () => Navigator.pop(context),
                ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final entry in _sections.entries)
                        SwitchListTile(
                          title: Text(
                            tr(context, entry.value.$1, entry.value.$2),
                            style: _workText(context),
                          ),
                          value: !_hidden.contains(entry.key),
                          onChanged: (show) {
                            if (!mounted) return;
                            setState(
                              () => show
                                  ? _hidden.remove(entry.key)
                                  : _hidden.add(entry.key),
                            );
                            updateSheet(() {});
                          },
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _label(String id) {
    final label = _sections[id]!;
    return tr(context, label.$1, label.$2);
  }

  Widget _section(
    String id,
    List<Widget> children, {
    String? summary,
    bool toggle = false,
    String? icon,
  }) {
    final c = oc(context);
    final expanded = !toggle || _expanded.contains(id);
    final header = SizedBox(
      height: toggle ? 36 : 24,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(
          children: [
            if (icon != null) ...[
              OcIcon(icon, size: 14, color: c.muted),
              const SizedBox(width: 7),
            ],
            Text(
              _label(id),
              style: _workText(
                context,
                size: 12,
                weight: FontWeight.w600,
                color: c.muted,
              ),
            ),
            if (toggle) ...[
              const SizedBox(width: 5),
              AnimatedRotation(
                turns: expanded ? .25 : 0,
                duration: motionTime(context),
                curve: ocEase,
                child: OcIcon('arrow-right-s', size: 14, color: c.muted),
              ),
            ],
            if (summary != null) ...[
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  summary,
                  maxLines: 1,
                  textAlign: TextAlign.right,
                  overflow: TextOverflow.ellipsis,
                  style: _workText(context, size: 12, color: c.muted),
                ),
              ),
            ],
          ],
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        children: [
          if (toggle)
            InkWell(
              onTap: () => setState(
                () => expanded ? _expanded.remove(id) : _expanded.add(id),
              ),
              child: header,
            )
          else
            header,
          MotionFold(
            expanded,
            Column(
              children: [
                const SizedBox(height: 6),
                Material(
                  color: c.fg.withValues(alpha: .035),
                  borderRadius: BorderRadius.circular(12),
                  child: Column(children: children),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(
    String icon,
    String label, {
    String? value,
    Widget? trailing,
    VoidCallback? onTap,
    Color? iconColor,
  }) {
    final c = oc(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        child: Row(
          children: [
            OcIcon(icon, size: 15, color: iconColor ?? c.muted),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _workText(context, size: 13),
              ),
            ),
            if (value != null) ...[
              const SizedBox(width: 6),
              Text(value, style: _workText(context, size: 12, color: c.muted)),
            ],
            ?trailing,
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = oc(context);
    final sections = <Widget>[];
    if (_hidden.length == _sections.length) {
      return Padding(
        padding: const EdgeInsets.only(top: 64),
        child: Column(
          children: [
            Text(
              tr(context, '所有区块均已隐藏', 'All sections are hidden'),
              style: _workText(context, color: c.muted),
            ),
            TextButton(
              onPressed: showSections,
              child: Text(tr(context, '面板区块', 'Panel sections')),
            ),
          ],
        ),
      );
    }
    final assistant = _messages
        .map((row) => _map(row['info']))
        .where((row) => row['role'] == 'assistant')
        .toList();
    final measured = assistant
        .where(
          (row) =>
              row['tokens'] is Map && _num(_map(row['tokens'])['input']) > 0,
        )
        .lastOrNull;
    final tokens = _map(measured?['tokens']);
    final cache = _map(tokens['cache']);
    final hit = _num(cache['read']);
    final prompt = _num(tokens['input']) + hit + _num(cache['write']);
    final total = _num(tokens['total']) > 0
        ? _num(tokens['total'])
        : prompt + _num(tokens['output']) + _num(tokens['reasoning']);
    final provider = _providers
        .where((row) => row['id'] == measured?['providerID'])
        .firstOrNull;
    final model = _map(_map(provider?['models'])[measured?['modelID']]);
    final limit = _num(_map(model['limit'])['context']);
    final percent = limit > 0 && total > 0 ? total / limit : null;
    final estimatedCost = assistant.fold<num>(
      0,
      (sum, row) => sum + _num(row['cost']),
    );
    final status = _text(_run['type']);
    if (!_hidden.contains('session') &&
        (total > 0 ||
            estimatedCost > 0 ||
            ['busy', 'retry'].contains(status))) {
      sections.add(
        _section('session', [
          if (['busy', 'retry'].contains(status))
            _row(
              'time',
              _text(_session['title']),
              value: status == 'retry'
                  ? tr(context, '重试中', 'Retrying')
                  : tr(context, '进行中', 'Running'),
            ),
          if (total > 0)
            _row(
              'donut-chart',
              tr(context, '上下文', 'Context'),
              value: [
                if (percent != null)
                  '${(percent * 100).toStringAsFixed(1)}%'
                else
                  '$total',
                if (estimatedCost > 0) '\$${estimatedCost.toStringAsFixed(2)}',
              ].join(' · '),
            ),
          if (percent != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 5),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: percent.clamp(0.0, 1.0),
                  minHeight: 4,
                  color: percent > .85 ? c.warning : c.muted,
                  backgroundColor: c.edge,
                ),
              ),
            ),
          if (prompt > 0)
            _row(
              'database-2',
              tr(context, '上次回复缓存命中率', 'Last reply cache hit'),
              value: '${(hit / prompt * 100).toStringAsFixed(1)}%',
            ),
        ]),
      );
    }
    final files = _rows(_git['files']);
    final branch = _text(_git['current']);
    final ahead = _num(_git['ahead']);
    final behind = _num(_git['behind']);
    if (!_hidden.contains('repository') &&
        (branch.isNotEmpty || files.isNotEmpty)) {
      num plus = 0, minus = 0;
      final stats = _map(_git['diffStats']);
      for (final scope in ['staged', 'working']) {
        for (final entry in _map(stats[scope]).values) {
          plus += _num(_map(entry)['insertions']);
          minus += _num(_map(entry)['deletions']);
        }
      }
      sections.add(
        _section('repository', [
          if (branch.isNotEmpty)
            _row(
              'git-branch',
              branch,
              onTap: widget.openGit,
              value: [
                if (ahead > 0) '↑$ahead',
                if (behind > 0) '↓$behind',
              ].join('  '),
            ),
          if (files.isNotEmpty)
            _row(
              'file-edit',
              tr(
                context,
                '${files.length} 个更改的文件',
                '${files.length} changed ${files.length == 1 ? 'file' : 'files'}',
              ),
              onTap: widget.openGit,
              trailing: plus + minus == 0
                  ? null
                  : Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '+$plus',
                            style: _workText(
                              context,
                              size: 12,
                              color: c.success,
                            ),
                          ),
                          TextSpan(
                            text: ' −$minus',
                            style: _workText(context, size: 12, color: c.error),
                          ),
                        ],
                      ),
                    ),
            ),
        ], summary: _name(widget.directory)),
      );
    }
    if (!_hidden.contains('context') && prompt > 0) {
      sections.add(
        _section(
          'context',
          [
            _row('arrow-down', tr(context, '输入', 'Input'), value: '$prompt'),
            _row(
              'arrow-up',
              tr(context, '输出', 'Output'),
              value: '${_num(tokens['output'])}',
            ),
            if (_num(tokens['reasoning']) > 0)
              _row(
                'sparkling',
                tr(context, '推理', 'Reasoning'),
                value: '${_num(tokens['reasoning'])}',
              ),
          ],
          toggle: true,
          icon: 'donut-chart',
        ),
      );
    }
    if (!_hidden.contains('subagents') && _subagents.isNotEmpty) {
      sections.add(
        _section(
          'subagents',
          [
            for (final child in _subagents)
              _row('robot', _text(child['title'])),
          ],
          toggle: true,
          summary: '${_subagents.length}',
          icon: 'robot',
        ),
      );
    }
    final tasks = _rows(_tasks['todos']);
    if (!_hidden.contains('tasks') && tasks.isNotEmpty) {
      final done = tasks.where((task) => task['status'] == 'completed').length;
      sections.add(
        _section(
          'tasks',
          [
            for (final task in tasks)
              _row(
                task['status'] == 'completed' ? 'checkbox-circle' : 'circle',
                _text(task['content']),
                iconColor: task['status'] == 'completed' ? c.success : null,
              ),
          ],
          toggle: true,
          summary: '$done/${tasks.length}',
          icon: 'checkbox-circle',
        ),
      );
    }
    if (!_hidden.contains('mcp') && _mcp.isNotEmpty) {
      final connected = _mcp.values
          .where((value) => _map(value)['status'] == 'connected')
          .length;
      sections.add(
        _section(
          'mcp',
          [
            for (final entry in _mcp.entries)
              _row(
                'plug',
                entry.key,
                value: switch (_map(entry.value)['status']) {
                  'connected' => tr(context, '已连接', 'Connected'),
                  'disabled' => tr(context, '已禁用', 'Disabled'),
                  'failed' => tr(context, '连接失败', 'Failed'),
                  _ => _text(_map(entry.value)['status']),
                },
                iconColor: _map(entry.value)['status'] == 'connected'
                    ? c.success
                    : null,
              ),
          ],
          toggle: true,
          summary: '$connected/${_mcp.length}',
          icon: 'plug',
        ),
      );
    }
    if (!_hidden.contains('pinned') && _pinned.isNotEmpty) {
      sections.add(
        _section(
          'pinned',
          [
            for (final note in _pinned)
              _row(
                'sticky-note',
                _text(note['body']),
                onTap: () => showDialog<void>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: Text(tr(context, '笔记', 'Note')),
                    content: SingleChildScrollView(
                      child: SelectableText(_text(note['body'])),
                    ),
                  ),
                ),
              ),
          ],
          toggle: true,
          summary: '${_pinned.length}',
          icon: 'pushpin',
        ),
      );
    }
    if (sections.isEmpty && _loading && widget.directory.isNotEmpty) {
      return _workLoading(context);
    }
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
        children: [
          ...sections,
          if (_error != null && sections.isEmpty)
            _workMessage(
              context,
              _errorText(_error!),
              error: true,
              retry: _refresh,
              centered: false,
            ),
          if (sections.isEmpty && _error == null)
            Padding(
              padding: const EdgeInsets.only(top: 54),
              child: Text(
                tr(
                  context,
                  '此会话暂无可显示的内容。',
                  'Nothing to show for this session yet.',
                ),
                textAlign: TextAlign.center,
                style: _workText(context, color: c.muted),
              ),
            ),
        ],
      ),
    );
  }
}
