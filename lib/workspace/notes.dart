part of '../workspace.dart';

Future<String> _readProjectRoot(OcApi api, String directory) async {
  final current = _normalize(directory);
  if (current.isEmpty) return '';
  String? closest;
  final isWindows = RegExp(r'^(?:[A-Za-z]:/|//)').hasMatch(current);
  String compare(String path) => isWindows ? path.toLowerCase() : path;
  bool contains(String root) =>
      compare(current) == compare(root) ||
      compare(current).startsWith('${compare(root)}/');
  final builtInChats = RegExp(
    r'^(.*?/\.config/openchamber/chats)(?:/|$)',
    caseSensitive: false,
  ).firstMatch(current)?.group(1);
  if (builtInChats != null) return builtInChats;
  Future<dynamic> safely(String path, Map<String, String> query) async {
    try {
      return await api.get(path, query: query);
    } catch (_) {
      return null;
    }
  }

  final values = await Future.wait([
    safely('/api/config/settings', {'surface': 'mobile'}),
    safely('/api/fs/home', {'directory': directory}),
  ]);
  final chatsRoot = _normalize(_text(_map(values[1])['chatsRoot']));
  if (chatsRoot.isNotEmpty && contains(chatsRoot)) return chatsRoot;
  final registered = _rows(_map(values[0])['projects'])
      .map((row) => _normalize(_text(row['path'])))
      .where((root) => root.isNotEmpty)
      .toList();
  for (final root in registered) {
    if (contains(root) && (closest == null || root.length > closest.length)) {
      closest = root;
    }
  }
  if (closest != null) return closest;
  if (registered.isNotEmpty) {
    final primary = _map(
      await safely('/api/git/primary-root', {'directory': directory}),
    );
    final root = _normalize(_text(primary['root']));
    for (final path in registered) {
      if (compare(path) == compare(root)) return path;
    }
  }
  return current;
}

enum _KnowledgeKind {
  notes('notes', '笔记', 'Notes', 'sticky-note', 'body'),
  todos('todos', '待办', 'To-dos', 'checkbox-circle', 'text'),
  plans('plans', '计划', 'Plans', 'file-text', 'title');

  const _KnowledgeKind(this.path, this.zh, this.en, this.icon, this.field);
  final String path, zh, en, icon, field;
}

class _WorkNotes extends StatefulWidget {
  const _WorkNotes({super.key, required this.api, required this.directory});
  final OcApi api;
  final String directory;

  @override
  State<_WorkNotes> createState() => _WorkNotesState();
}

class _WorkNotesState extends State<_WorkNotes> {
  final _queryText = TextEditingController();
  String? _projectPath;
  _Row _data = {};
  _KnowledgeKind _kind = _KnowledgeKind.notes;
  _Row? _detail;
  String? _detailText;
  bool _search = false, _loading = true, _busy = false;
  Object? _error, _detailError, _actionError;
  int _detailVersion = 0;
  String? get _base => _projectPath == null || _projectPath!.isEmpty
      ? null
      : '/api/project-context/${_projectId(_projectPath!)}';
  Map<String, String> get _query => {'directory': widget.directory};
  String _label(_KnowledgeKind kind) => tr(context, kind.zh, kind.en);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _queryText.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (widget.directory.isEmpty) {
      setState(() => _loading = false);
      return;
    }
    setState(() {
      _error = null;
      _loading = true;
    });
    try {
      final path =
          _projectPath ?? await _readProjectRoot(widget.api, widget.directory);
      if (!mounted) return;
      final data = _map(
        await widget.api.get(
          '/api/project-context/${_projectId(path)}',
          query: _query,
        ),
      );
      if (!mounted) return;
      setState(() {
        _projectPath = path;
        _data = data;
      });
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  bool back() {
    if (_detail != null) {
      _detailVersion++;
      setState(() => _detail = null);
      return true;
    }
    if (_search) {
      _queryText.clear();
      setState(() => _search = false);
      return true;
    }
    return false;
  }

  Future<void> _open(_Row item) async {
    final request = ++_detailVersion;
    final kind = _kind;
    setState(() {
      _detail = item;
      _detailText = kind == _KnowledgeKind.plans
          ? null
          : _text(item[kind.field]);
      _detailError = null;
    });
    if (kind != _KnowledgeKind.plans) return;
    try {
      final id = Uri.encodeComponent(_text(item['id']));
      final value = _map(
        await widget.api.get('$_base/plans/$id', query: _query),
      );
      if (mounted && request == _detailVersion) {
        setState(
          () => _detailText = value['raw'] is String
              ? _text(value['raw'])
              : _text(value['body']),
        );
      }
    } catch (error) {
      if (mounted && request == _detailVersion) {
        setState(() => _detailError = error);
      }
    }
  }

  Future<bool> _mutate(Future<dynamic> Function() request) async {
    if (_busy || _base == null) return false;
    setState(() {
      _busy = true;
      _actionError = null;
    });
    try {
      await request();
      if (mounted) await _load();
      return true;
    } catch (error) {
      if (mounted) setState(() => _actionError = error);
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit([_Row? item]) async {
    if (_base == null || _busy) return;
    final kind = _kind;
    final path = '$_base/${kind.path}';
    final id = item == null ? '' : Uri.encodeComponent(_text(item['id']));
    final rawPlan = kind == _KnowledgeKind.plans && item != null;
    final hasTitle = kind == _KnowledgeKind.plans && item == null;
    final result = await showDialog<(String, String)>(
      context: context,
      builder: (context) => _KnowledgeEditor(
        title: item == null
            ? tr(context, '添加${kind.zh}', 'Add ${kind.en.toLowerCase()}')
            : tr(context, '编辑', 'Edit'),
        body: rawPlan
            ? _detailText ?? ''
            : item == null
            ? ''
            : _text(item[kind.field]),
        hasTitle: hasTitle,
        singleLine: kind == _KnowledgeKind.todos,
        maxLength: kind == _KnowledgeKind.notes
            ? 3000
            : kind == _KnowledgeKind.todos
            ? 1000
            : null,
      ),
    );
    if (!mounted || result == null) return;
    final text = result.$2;
    final ok = await _mutate(() {
      if (item == null) {
        final payload = switch (kind) {
          _KnowledgeKind.notes => {'body': text, 'source': 'manual'},
          _KnowledgeKind.todos => {'text': text, 'id': _todoId()},
          _KnowledgeKind.plans => {'body': text, 'title': result.$1},
        };
        return widget.api.post(path, query: _query, body: payload);
      }
      if (rawPlan) {
        return widget.api.put('$path/$id', query: _query, body: {'raw': text});
      }
      return widget.api.patch(
        '$path/$id',
        query: _query,
        body: {kind.field: text},
      );
    });
    if (ok && mounted && _detail != null && item != null) {
      final replaced = _rows(
        _data[kind.path],
      ).where((row) => row['id'] == item['id']).firstOrNull;
      if (replaced != null) unawaited(_open(replaced));
    }
  }

  String _todoId() {
    final bytes = List<int>.generate(16, (_) => _workspaceRandom.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  Future<void> _pin(_Row item) async {
    final kind = _kind;
    final id = Uri.encodeComponent(_text(item['id']));
    final ok = await _mutate(
      () => widget.api.patch(
        '$_base/${kind.path}/$id',
        query: _query,
        body: {'pinned': item['pinned'] != true},
      ),
    );
    if (mounted && ok && _detail?['id'] == item['id']) {
      final updated = _rows(
        _data[kind.path],
      ).where((row) => row['id'] == item['id']).firstOrNull;
      if (updated != null) setState(() => _detail = updated);
    }
  }

  Future<void> _delete(_Row item) async {
    final kind = _kind;
    final accepted = await _confirmWork(
      context,
      tr(context, '删除', 'Delete'),
      tr(context, '确定要删除此条目吗？', 'Delete this item?'),
    );
    if (!accepted || !mounted) return;
    final id = Uri.encodeComponent(_text(item['id']));
    final ok = await _mutate(
      () => widget.api.delete('$_base/${kind.path}/$id', query: _query),
    );
    if (ok && mounted && _detail?['id'] == item['id']) back();
  }

  void _toggle(_Row item) {
    final id = Uri.encodeComponent(_text(item['id']));
    unawaited(
      _mutate(
        () => widget.api.patch(
          '$_base/todos/$id',
          query: _query,
          body: {'completed': item['completed'] != true},
        ),
      ),
    );
  }

  Widget _menu(_Row item) => PopupMenuButton<String>(
    tooltip: tr(context, '更多操作', 'More actions'),
    enabled: !_busy,
    onSelected: (action) {
      switch (action) {
        case 'edit':
          if (_kind == _KnowledgeKind.plans && _detail == null) {
            unawaited(_open(item));
          } else {
            unawaited(_edit(item));
          }
        case 'pin':
          unawaited(_pin(item));
        case 'delete':
          unawaited(_delete(item));
      }
    },
    itemBuilder: (context) => [
      if (_kind != _KnowledgeKind.plans ||
          _detailText != null ||
          _detail == null)
        PopupMenuItem(value: 'edit', child: Text(tr(context, '编辑', 'Edit'))),
      if (_kind != _KnowledgeKind.todos)
        PopupMenuItem(
          value: 'pin',
          child: Text(
            item['pinned'] == true
                ? tr(context, '取消置顶', 'Unpin')
                : tr(context, '置顶', 'Pin'),
          ),
        ),
      PopupMenuItem(
        value: 'delete',
        child: Text(
          tr(context, '删除', 'Delete'),
          style: TextStyle(color: oc(context).error),
        ),
      ),
    ],
    icon: OcIcon('more', size: 17, color: oc(context).muted),
    iconSize: 17,
    padding: EdgeInsets.zero,
    constraints: const BoxConstraints.tightFor(width: 36, height: 36),
  );

  Widget _item(_Row item) {
    final c = oc(context);
    final checked = item['completed'] == true;
    final plan = _kind == _KnowledgeKind.plans;
    final todo = _kind == _KnowledgeKind.todos;
    final note = _kind == _KnowledgeKind.notes;
    final text = _text(item[_kind.field]);
    final prog = _map(item['progress']);
    return Material(
      color: c.fg.withValues(alpha: note ? .035 : 0),
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        borderRadius: BorderRadius.circular(9),
        onTap: todo ? () => _edit(item) : () => _open(item),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: note ? 10 : 4,
            vertical: note ? 5 : 0,
          ),
          child: Row(
            children: [
              if (todo)
                Checkbox(
                  value: checked,
                  onChanged: _busy ? null : (_) => _toggle(item),
                  activeColor: c.primary,
                  visualDensity: VisualDensity.compact,
                )
              else if (plan || item['pinned'] == true) ...[
                OcIcon(
                  item['pinned'] == true ? 'pushpin' : _kind.icon,
                  size: 15,
                  color: c.muted,
                ),
                const SizedBox(width: 7),
              ],
              Expanded(
                child: Text(
                  text,
                  maxLines: note ? 3 : 2,
                  overflow: TextOverflow.ellipsis,
                  style:
                      _workText(
                        context,
                        size: 13,
                        color: checked ? c.muted : c.fg,
                      ).copyWith(
                        decoration: checked ? TextDecoration.lineThrough : null,
                      ),
                ),
              ),
              if (plan && prog['total'] != null)
                Text(
                  '${_num(prog['done'])}/${prog['total']}',
                  style: _workText(context, size: 11, color: c.muted),
                ),
              _menu(item),
            ],
          ),
        ),
      ),
    );
  }

  Widget _detailView(_Row item) {
    final kind = _kind;
    final text = _detailText;
    final plan = kind == _KnowledgeKind.plans;
    return Column(
      children: [
        _detailHeader(
          context,
          plan ? _text(item['title']) : _label(kind),
          back,
          trailing: [_menu(item)],
        ),
        if (_actionError != null)
          _workMessage(
            context,
            _errorText(_actionError!),
            error: true,
            centered: false,
          ),
        Expanded(
          child: _detailError != null
              ? _workMessage(
                  context,
                  _errorText(_detailError!),
                  error: true,
                  retry: () => _open(item),
                )
              : text == null
              ? _workLoading(context)
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    SelectableText(
                      text,
                      style: _workText(context).copyWith(height: 1.55),
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => BackPreview.detail(
    active: _detail != null || _search,
    onBack: back,
    behind: _detail != null ? _notesList : null,
    child: _detail == null
        ? _notesList(context)
        : ColoredBox(color: oc(context).bg, child: _detailView(_detail!)),
  );

  Widget _notesList(BuildContext context) {
    final c = oc(context);
    if (widget.directory.isEmpty) {
      return _workMessage(
        context,
        tr(
          context,
          '请选择一个项目以添加笔记和待办事项。',
          'Select a project to add notes and to-dos.',
        ),
        centered: false,
      );
    }
    final needle = _queryText.text.trim().toLowerCase();
    final items = _rows(_data[_kind.path])
        .where(
          (row) =>
              needle.isEmpty ||
              _text(row[_kind.field]).toLowerCase().contains(needle),
        )
        .toList();
    items.sort((a, b) {
      if (_kind == _KnowledgeKind.todos) {
        return (a['completed'] == true ? 1 : 0) -
            (b['completed'] == true ? 1 : 0);
      }
      final pins =
          (b['pinned'] == true ? 1 : 0) - (a['pinned'] == true ? 1 : 0);
      return pins != 0
          ? pins
          : _num(
              b['updatedAt'] ?? b['createdAt'],
            ).compareTo(_num(a['updatedAt'] ?? a['createdAt']));
    });
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final kind in _KnowledgeKind.values)
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(7),
                            onTap: () => setState(() {
                              _kind = kind;
                              _actionError = null;
                            }),
                            child: Ink(
                              decoration: BoxDecoration(
                                color: kind == _kind ? c.hover : null,
                                borderRadius: BorderRadius.circular(7),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 7,
                                ),
                                child: Row(
                                  children: [
                                    OcIcon(
                                      kind.icon,
                                      size: 14,
                                      color: kind == _kind ? c.fg : c.muted,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      _label(kind),
                                      style: _workText(
                                        context,
                                        size: 12,
                                        color: kind == _kind ? c.fg : c.muted,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      '${_rows(_data[kind.path]).length}',
                                      style: _workText(
                                        context,
                                        size: 10,
                                        color: c.muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              _WorkButton(
                _search ? 'close' : 'search',
                tr(context, '搜索', 'Search'),
                () => setState(() {
                  _search = !_search;
                  if (!_search) _queryText.clear();
                }),
                size: 30,
                glyph: 15,
              ),
            ],
          ),
        ),
        if (_search)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: TextField(
              controller: _queryText,
              autofocus: true,
              onChanged: (_) => setState(() {}),
              style: _workText(context),
              decoration: InputDecoration(
                isDense: true,
                hintText: tr(context, '在项目中搜索', 'Search in project'),
                hintStyle: _workText(context, color: c.muted),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(7),
                ),
              ),
            ),
          ),
        if (_busy)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: LinearProgressIndicator(minHeight: 1.5, color: c.primary),
          ),
        if (_actionError != null)
          Padding(
            padding: const EdgeInsets.all(10),
            child: Text(
              _errorText(_actionError!),
              style: _workText(context, color: c.error),
            ),
          ),
        Expanded(
          child: _error != null
              ? _workMessage(
                  context,
                  _errorText(_error!),
                  error: true,
                  retry: _load,
                )
              : _loading && _data.isEmpty
              ? _workLoading(context)
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(12),
                    children: [
                      if (_kind == _KnowledgeKind.plans &&
                          _text(_data['sharedPlansError']).isNotEmpty)
                        Text(
                          _text(_data['sharedPlansError']),
                          style: _workText(context, size: 12, color: c.error),
                        ),
                      InkWell(
                        onTap: _base == null || _busy ? null : _edit,
                        borderRadius: BorderRadius.circular(8),
                        child: Padding(
                          padding: const EdgeInsets.all(9),
                          child: Row(
                            children: [
                              OcIcon('add', size: 17, color: c.muted),
                              const SizedBox(width: 6),
                              Text(
                                switch (_kind) {
                                  _KnowledgeKind.notes => tr(
                                    context,
                                    '添加笔记',
                                    'Add a note',
                                  ),
                                  _KnowledgeKind.todos => tr(
                                    context,
                                    '添加待办',
                                    'Add a to-do',
                                  ),
                                  _KnowledgeKind.plans => tr(
                                    context,
                                    '新建计划',
                                    'New plan',
                                  ),
                                },
                                style: _workText(
                                  context,
                                  size: 13,
                                  color: c.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (items.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 14,
                          ),
                          child: Text(
                            needle.isNotEmpty
                                ? tr(context, '没有匹配的条目', 'No matching entries')
                                : switch (_kind) {
                                    _KnowledgeKind.notes => tr(
                                      context,
                                      '暂无笔记',
                                      'No notes yet',
                                    ),
                                    _KnowledgeKind.todos => tr(
                                      context,
                                      '暂无待办',
                                      'No to-dos yet',
                                    ),
                                    _KnowledgeKind.plans => tr(
                                      context,
                                      '暂无计划',
                                      'No plans yet',
                                    ),
                                  },
                            style: _workText(context, size: 12, color: c.muted),
                          ),
                        ),
                      for (final item in items)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: _item(item),
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

class _KnowledgeEditor extends StatefulWidget {
  const _KnowledgeEditor({
    required this.title,
    required this.body,
    required this.hasTitle,
    required this.singleLine,
    this.maxLength,
  });
  final String title, body;
  final bool hasTitle, singleLine;
  final int? maxLength;

  @override
  State<_KnowledgeEditor> createState() => _KnowledgeEditorState();
}

class _KnowledgeEditorState extends State<_KnowledgeEditor> {
  final _title = TextEditingController();
  late final _body = TextEditingController(text: widget.body);

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final valid = (widget.hasTitle
        ? _title.text.trim().isNotEmpty
        : _body.text.trim().isNotEmpty);
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.hasTitle)
              TextField(
                controller: _title,
                autofocus: true,
                maxLength: 160,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: tr(context, '标题', 'Title'),
                ),
              ),
            TextField(
              controller: _body,
              autofocus: !widget.hasTitle,
              minLines: widget.singleLine ? 1 : 4,
              maxLines: widget.singleLine ? 2 : 10,
              maxLength: widget.maxLength,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: tr(context, '内容', 'Content'),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr(context, '取消', 'Cancel')),
        ),
        TextButton(
          onPressed: valid
              ? () => Navigator.pop(context, (_title.text.trim(), _body.text))
              : null,
          child: Text(tr(context, '保存', 'Save')),
        ),
      ],
    );
  }
}
