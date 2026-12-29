part of '../conversation.dart';

bool _unscoped(String path) =>
    path.isEmpty ||
    path.replaceAll('\\', '/').contains('/.config/openchamber/chats/');

String _projectName(ChatState chat) {
  if (_unscoped(chat.directory)) return '';
  final project = chat.projects
      .where((p) => p['path'] == chat.directory)
      .firstOrNull;
  return str(project?['label'], _nameOf(chat.directory));
}

Future<void> _chooseProject(
  BuildContext context,
  ChatState chat, {
  String? node,
}) async {
  final initial = chat.directory;
  final result = await _pick<String>(
    context,
    tr(context, '项目', 'Project'),
    [
      if (node == null || node.isEmpty)
        _Choice(
          '',
          tr(context, '无项目', 'No project'),
          icon: 'chat-3',
          selected: _unscoped(initial),
        ),
      for (final p in chat.projects)
        if (node == null || str(p['nodeId']) == node)
          _Choice(
            str(p['path']),
            str(p['label'], _nameOf(str(p['path']))),
            detail: str(p['path']),
            selected: p['path'] == initial,
            icon: 'folder-3',
          ),
      if (node == null || node.isEmpty)
        _Choice(
          '\x00browse',
          tr(context, '添加项目…', 'Add project…'),
          icon: 'folder-add',
        ),
    ],
    search: true,
    empty: tr(context, '未找到项目。', 'No projects found.'),
  );
  if (result == null ||
      !context.mounted ||
      chat.sessionId != null ||
      chat.directory != initial) {
    return;
  }
  final path = result == '\x00browse'
      ? await _panel<String>(
          context,
          tr(context, '选择目录', 'Select directory'),
          _PathBrowser(chat: chat),
        )
      : result;
  if (!context.mounted ||
      path == null ||
      chat.sessionId != null ||
      chat.directory != initial) {
    return;
  }
  if (path != initial) chat.newChat(path);
}

class _Welcome extends StatefulWidget {
  const _Welcome({
    required this.chat,
    required this.lead,
    required this.showStarters,
    required this.onStart,
  });
  final ChatState chat;
  final bool lead;
  final bool showStarters;
  final void Function(String token, String? id) onStart;

  @override
  State<_Welcome> createState() => _WelcomeState();
}

class _WelcomeState extends State<_Welcome> {
  ChatState get chat => widget.chat;
  String? _directory;
  String _branch = '';
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    _updateBranch();
  }

  @override
  void didUpdateWidget(_Welcome oldWidget) {
    super.didUpdateWidget(oldWidget);
    _updateBranch();
  }

  Future<void> _updateBranch() async {
    final path = chat.directory;
    if (_directory == path) return;
    _directory = path;
    _branch = '';
    _dirty = false;
    if (_unscoped(path)) return;
    try {
      final raw = await chat.api.get(
        '/api/git/status',
        query: {..._scope(chat), 'mode': 'light'},
      );
      if (!mounted || path != chat.directory) return;
      final status = jsonMap(dataOf(raw));
      setState(() {
        _branch = str(status['current']);
        _dirty = status['isClean'] == false;
      });
    } catch (_) {
      // A project outside Git has no branch selector.
    }
  }

  Future<void> _chooseBranch() async {
    final initial = chat.directory;
    try {
      final trees = rowsOf(
        dataOf(await chat.api.get('/api/git/worktrees', query: _scope(chat))),
      );
      if (!mounted || chat.directory != initial) return;
      final path = await _pick<String>(context, tr(context, '分支', 'Branch'), [
        if (!trees.any((tree) => tree['path'] == initial))
          _Choice(
            initial,
            _branch,
            group: tr(context, '项目根目录', 'Project root'),
            icon: 'git-branch',
            detail: initial,
            selected: true,
          ),
        for (final tree in trees)
          if (str(tree['path']).isNotEmpty)
            _Choice(
              str(tree['path']),
              str(tree['branch'], _nameOf(str(tree['path']))),
              detail: str(tree['path']),
              selected: tree['path'] == initial,
              group: tree['isMain'] == true
                  ? tr(context, '项目根目录', 'Project root')
                  : tr(context, '工作树', 'Worktrees'),
              icon: tree['isMain'] == true ? 'git-branch' : 'worktree',
            ),
      ], search: true);
      if (mounted &&
          path != null &&
          initial == chat.directory &&
          path != initial) {
        chat.newChat(path);
      }
    } catch (error) {
      if (mounted) _notice(context, '$error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = oc(context);
    final label = _projectName(chat);
    final lead = widget.lead;
    final heading = label.isEmpty
        ? lead
              ? tr(context, '这个负责人要负责什么？', 'What will this lead take on?')
              : tr(context, '我们今天要做什么？', 'What are we working on?')
        : lead
        ? tr(context, '这个负责人要在', 'What will this lead take on in')
        : tr(context, '在', 'What are we working on in');
    final suffix = lead
        ? tr(context, ' 中负责什么？', '?')
        : tr(context, ' 中做些什么？', '?');
    final title = TextStyle(
      fontSize: 30,
      height: 1.2,
      fontWeight: FontWeight.w400,
      letterSpacing: -.75,
      color: c.fg,
    );
    final underline = TextStyle(
      decoration: TextDecoration.underline,
      decorationStyle: TextDecorationStyle.dashed,
      decorationThickness: 1,
      decorationColor: c.muted.withValues(alpha: .65),
    );
    return Center(
      child: SingleChildScrollView(
        primary: false,
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
        child: MotionSize(
          duration: _morph,
          curve: _ease,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (chat.error != null &&
                  chat.projects.isEmpty &&
                  chat.models.isEmpty) ...[
                const Opacity(opacity: .2, child: OcLogo(size: 140)),
                const SizedBox(height: 24),
                Text(
                  tr(context, '无法连接 OpenCode', 'OpenCode is not reachable'),
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                    color: c.error,
                  ),
                ),
              ] else ...[
                Text(heading, textAlign: TextAlign.center, style: title),
                if (label.isNotEmpty)
                  Semantics(
                    button: true,
                    child: GestureDetector(
                      onTap: () => _chooseProject(context, chat),
                      behavior: HitTestBehavior.opaque,
                      child: Text.rich(
                        TextSpan(
                          style: title,
                          children: [
                            TextSpan(
                              text: label,
                              style: underline.copyWith(
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            TextSpan(text: suffix),
                          ],
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                if (label.isEmpty || _branch.isNotEmpty)
                  const SizedBox(height: 8),
                if (label.isEmpty)
                  _Tap(
                    onTap: () => _chooseProject(context, chat),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Text(
                      tr(context, '无项目', 'No project'),
                      style: underline.copyWith(color: c.muted, fontSize: 16),
                    ),
                  )
                else if (_branch.isNotEmpty)
                  _Tap(
                    onTap: _chooseBranch,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        OcIcon('git-branch', size: 14, color: c.muted),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            _branch,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: c.muted, fontSize: 16),
                          ),
                        ),
                        if (_dirty)
                          Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: c.warning,
                              ),
                              child: const SizedBox.square(dimension: 6),
                            ),
                          ),
                        const SizedBox(width: 6),
                        OcIcon('arrow-down-s', size: 14, color: c.muted),
                      ],
                    ),
                  ),
                Visibility(
                  visible: widget.showStarters,
                  maintainState: true,
                  child: _Starters(
                    key: ValueKey(chat.directory),
                    chat: chat,
                    onStart: widget.onStart,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DraftActions extends StatelessWidget {
  const _DraftActions({
    required this.chat,
    required this.lead,
    required this.onChange,
  });
  final ChatState chat;
  final bool lead;
  final ValueChanged<bool> onChange;

  Future<void> _machine(BuildContext context, String current) async {
    final value = await _pick<String>(context, tr(context, '机器', 'Machine'), [
      _Choice(
        '',
        tr(context, '这台电脑', 'This computer'),
        icon: 'machine',
        selected: current.isEmpty,
      ),
      for (final node in chat.nodes)
        _Choice(
          str(node['id']),
          str(node['name'], str(node['id'])),
          icon: 'machine',
          selected: node['id'] == current,
        ),
    ]);
    if (value != null && context.mounted) {
      await _chooseProject(context, chat, node: value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = oc(context);
    final nodeId = str(
      chat.projects
          .where((p) => p['path'] == chat.directory)
          .firstOrNull?['nodeId'],
    );
    final nodeName = str(
      chat.nodes.where((n) => n['id'] == nodeId).firstOrNull?['name'],
      tr(context, '这台电脑', 'This computer'),
    );
    Widget mode(bool enabled, String label) => Semantics(
      selected: lead == enabled,
      child: _Tap(
        onTap: () => onChange(enabled),
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: AnimatedDefaultTextStyle(
          duration: _quick,
          style: DefaultTextStyle.of(context).style.copyWith(
            fontSize: 16,
            color: lead == enabled ? c.fg : c.muted,
            fontWeight: FontWeight.w500,
          ),
          child: Text(label),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 0, 6, 6),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: chat.nodes.isEmpty
                  ? null
                  : _Tap(
                      onTap: () => _machine(context, nodeId),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          OcIcon('machine', size: 14, color: c.muted),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              nodeName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 16,
                                color: c.fg.withValues(alpha: .8),
                              ),
                            ),
                          ),
                          OcIcon('arrow-down-s', size: 14, color: c.muted),
                        ],
                      ),
                    ),
            ),
          ),
          mode(false, tr(context, '会话', 'Session')),
          Text(
            ' / ',
            style: TextStyle(
              color: c.muted.withValues(alpha: .6),
              fontSize: 16,
            ),
          ),
          mode(true, tr(context, '负责人', 'Lead')),
        ],
      ),
    );
  }
}

class _PathBrowser extends StatefulWidget {
  const _PathBrowser({required this.chat});
  final ChatState chat;

  @override
  State<_PathBrowser> createState() => _PathBrowserState();
}

class _PathBrowserState extends State<_PathBrowser> {
  final _path = TextEditingController();
  String _shown = '';
  List<Json> _directories = [];
  Object? _error;
  bool _busy = false;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _open(widget.chat.directory);
  }

  @override
  void dispose() {
    _path.dispose();
    super.dispose();
  }

  Future<void> _open(String requested) async {
    final request = ++_request;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final api = widget.chat.api;
      final path = requested.isEmpty
          ? str(jsonMap(dataOf(await api.get('/api/fs/home')))['home'])
          : requested;
      if (!mounted || request != _request) return;
      _path.text = path;
      final result = jsonMap(
        dataOf(await api.get('/api/fs/list', query: {'path': path})),
      );
      if (!mounted || request != _request) return;
      if (result['entries'] is! List) {
        throw FormatException(tr(context, '目录不可用', 'Directory unavailable'));
      }
      _directories =
          rowsOf(
            result['entries'],
          ).where((e) => e['isDirectory'] == true).toList()..sort(
            (a, b) => str(
              a['name'],
            ).toLowerCase().compareTo(str(b['name']).toLowerCase()),
          );
      _shown = path;
    } catch (error) {
      if (mounted && request == _request) _error = error;
    } finally {
      if (mounted && request == _request) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = oc(context);
    final path = _shown.replaceAll('\\', '/').replaceFirst(RegExp(r'/$'), '');
    final pos = path.lastIndexOf('/');
    final parent = pos < 0
        ? ''
        : path.substring(
            0,
            pos == 0 || pos == 2 && path[1] == ':' ? pos + 1 : pos,
          );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            _Tap(
              label: tr(context, '主目录', 'Home'),
              onTap: () => _open(''),
              child: const OcIcon('home', size: 16),
            ),
            Expanded(
              child: TextField(
                controller: _path,
                autocorrect: false,
                enableSuggestions: false,
                onChanged: (_) => setState(() {}),
                onSubmitted: (path) => _open(path.trim()),
                style: TextStyle(color: c.fg, fontSize: 14),
                textInputAction: TextInputAction.go,
              ),
            ),
            _Tap(
              label: tr(context, '前往', 'Go'),
              onTap: () => _open(_path.text.trim()),
              child: const OcIcon('arrow-right', size: 16),
            ),
          ],
        ),
        if (_busy) const LinearProgressIndicator(minHeight: 2),
        if (_error != null)
          _Failure(text: '$_error', retry: () => _open(_path.text.trim())),
        Flexible(
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: _directories.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return parent.isEmpty
                    ? const SizedBox.shrink()
                    : _ChoiceRow(
                        item: _Choice(parent, '..', icon: 'arrow-up'),
                        onTap: () => _open(parent),
                      );
              }
              final entry = _directories[index - 1];
              return _ChoiceRow(
                item: _Choice(
                  entry['path'],
                  str(entry['name']),
                  icon: 'folder',
                ),
                onTap: () => _open(str(entry['path'])),
              );
            },
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton(
            onPressed:
                _busy ||
                    _error != null ||
                    _shown.isEmpty ||
                    _shown != _path.text.trim()
                ? null
                : () => Navigator.pop(context, _shown),
            child: Text(tr(context, '选择此目录', 'Select this directory')),
          ),
        ),
      ],
    );
  }
}
