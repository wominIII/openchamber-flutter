part of '../workspace.dart';

enum _ChangesMode { working, turn, branch, commit }

class _WorkChanges extends StatefulWidget {
  const _WorkChanges({
    super.key,
    required this.api,
    required this.directory,
    required this.sessionId,
    required this.visible,
  });
  final OcApi api;
  final String directory;
  final String? sessionId;
  final bool visible;

  @override
  State<_WorkChanges> createState() => _WorkChangesState();
}

class _WorkChangesState extends State<_WorkChanges> {
  final _message = TextEditingController();
  final _reviewed = <String>{};
  final _collapsed = <bool>{};
  _ChangesMode _mode = _ChangesMode.working;
  _Row _status = {}, _branches = {};
  List<_Row> _comparison = [], _commits = [];
  _Row? _file;
  bool _isStaged = false, _busy = false, _loading = true, _reviewOnly = false;
  bool _wrap = false;
  String? _diff, _base, _commit;
  Object? _error, _diffError, _actionError;
  int _loadVersion = 0, _diffVersion = 0;

  Map<String, String> get _query => {'directory': widget.directory};
  List<_Row> get _changed => _rows(_status['files']);
  String get _branch => _text(_status['current']);
  bool get _git =>
      _status['isGitRepository'] != false &&
      (_branch.isNotEmpty || _status['isClean'] is bool);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _WorkChanges oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visible && !oldWidget.visible && _file == null && !_busy) {
      unawaited(_load());
    } else if (oldWidget.sessionId != widget.sessionId &&
        _mode == _ChangesMode.turn) {
      _file = null;
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final version = ++_loadVersion;
    final mode = _mode;
    if (widget.directory.isEmpty) {
      setState(() => _loading = false);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      switch (mode) {
        case _ChangesMode.working:
          final status = _map(
            await widget.api.get('/api/git/status', query: _query),
          );
          if (!mounted || version != _loadVersion) return;
          setState(() => _status = status);
        case _ChangesMode.turn:
          final session = widget.sessionId;
          final rows = session == null
              ? <_Row>[]
              : _rows(
                  await widget.api.get(
                    '/api/session/${Uri.encodeComponent(session)}/diff',
                    query: _query,
                  ),
                );
          if (!mounted || version != _loadVersion) return;
          setState(
            () => _comparison = rows
                .map((row) => {...row, 'path': row['file']})
                .toList(),
          );
        case _ChangesMode.branch:
          final vals = await Future.wait<dynamic>([
            widget.api.get('/api/git/status', query: _query),
            widget.api.get('/api/git/branches', query: _query),
          ]);
          final status = _map(vals[0]);
          final branches = _map(vals[1]);
          final head = _text(status['current']);
          var base = _base;
          if (head.isNotEmpty && base == null) {
            final res = _map(
              await widget.api.get(
                '/api/git/branch-base',
                query: {..._query, 'branch': head},
              ),
            );
            final auto = _text(res['base']);
            if (auto.isNotEmpty && auto != head) base = auto;
          }
          final range = base != null && head.isNotEmpty
              ? _map(
                  await widget.api.get(
                    '/api/git/range-files',
                    query: {
                      ..._query,
                      'base': base,
                      'head': head,
                      'includeWorkingTree': 'true',
                    },
                  ),
                )
              : <String, dynamic>{};
          if (!mounted || version != _loadVersion) return;
          setState(() {
            _status = status;
            _branches = branches;
            _base = base;
            _comparison = _rows(range['files']);
          });
        case _ChangesMode.commit:
          final log = _map(
            await widget.api.get(
              '/api/git/log',
              query: {..._query, 'maxCount': '40'},
            ),
          );
          final commits = _rows(log['all']);
          final selected =
              _commit ??
              (commits.isNotEmpty ? _text(commits.first['hash']) : '');
          final files = selected.isEmpty
              ? <String, dynamic>{}
              : _map(
                  await widget.api.get(
                    '/api/git/commit-files',
                    query: {..._query, 'hash': selected},
                  ),
                );
          if (!mounted || version != _loadVersion) return;
          setState(() {
            _commits = commits;
            _commit = selected.isNotEmpty ? selected : null;
            _comparison = _rows(files['files']);
          });
      }
    } catch (error) {
      if (!mounted || version != _loadVersion) return;
      setState(() => _error = error);
    } finally {
      if (mounted && version == _loadVersion) setState(() => _loading = false);
    }
  }

  bool back() {
    if (_file == null) return false;
    _diffVersion++;
    setState(() => _file = null);
    return true;
  }

  String _label(_ChangesMode mode) => switch (mode) {
    _ChangesMode.working => tr(context, '更改', 'Changes'),
    _ChangesMode.turn => tr(context, '上一轮', 'Last turn'),
    _ChangesMode.branch => tr(context, '分支', 'Branch'),
    _ChangesMode.commit => tr(context, '提交', 'Commit'),
  };

  Iterable<_Row> _group(bool staged) => _changed.where((row) {
    final index = _text(row['index']).trim();
    final working = _text(row['working_dir']).trim();
    return staged
        ? index.isNotEmpty && index != '?' && index != '!' && index != 'U'
        : working.isNotEmpty && working != '!' || index == '?' || index == 'U';
  });

  String _reviewKey(_Row row, bool staged) =>
      '${_mode.name}:${_mode == _ChangesMode.branch
          ? _base
          : _mode == _ChangesMode.commit
          ? _commit
          : _mode == _ChangesMode.turn
          ? widget.sessionId
          : _branch}:$staged:${row['path']}';

  Future<void> _openDiff(_Row file, bool staged) async {
    final path = _text(file['path']);
    final previous = _text(file['previousPath']);
    if (path.isEmpty) return;
    final version = ++_diffVersion;
    final mode = _mode;
    setState(() {
      _file = file;
      _isStaged = staged;
      _diff = null;
      _diffError = null;
    });
    try {
      String diff;
      if (mode == _ChangesMode.turn) {
        diff = _text(file['patch']);
      } else {
        final pathQuery = {
          ..._query,
          'path': path,
          if (previous.isNotEmpty) 'previousPath': previous,
        };
        final res = switch (mode) {
          _ChangesMode.working => await widget.api.get(
            '/api/git/diff',
            query: {...pathQuery, 'staged': '$staged'},
          ),
          _ChangesMode.branch => await widget.api.get(
            '/api/git/range-diff',
            query: {
              ...pathQuery,
              'base': _base ?? '',
              'head': _branch,
              'includeWorkingTree': 'true',
            },
          ),
          _ChangesMode.commit => await widget.api.get(
            '/api/git/commit-diff',
            query: {...pathQuery, 'hash': _commit ?? ''},
          ),
          _ChangesMode.turn => null,
        };
        diff = _text(_map(res)['diff']);
      }
      if (mounted && version == _diffVersion) setState(() => _diff = diff);
    } catch (error) {
      if (mounted && version == _diffVersion) {
        setState(() => _diffError = error);
      }
    }
  }

  Future<bool> _action(String command, Object body) async {
    if (_busy) return false;
    setState(() {
      _busy = true;
      _actionError = null;
    });
    try {
      final data = _map(
        await widget.api.post('/api/git/$command', query: _query, body: body),
      );
      if (data['success'] == false) {
        throw StateError(
          _text(data['error']).isEmpty
              ? _text(data['message'])
              : _text(data['error']),
        );
      }
      if (mounted) await _load();
      return true;
    } catch (error) {
      if (mounted) setState(() => _actionError = error);
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _revert(String path) async {
    final confirmed = await _confirmWork(
      context,
      tr(context, '丢弃更改', 'Discard changes'),
      tr(
        context,
        '确定要丢弃 $path 的未暂存更改吗？此操作无法撤销。',
        'Discard unstaged changes to $path? This cannot be undone.',
      ),
    );
    if (confirmed && mounted) {
      await _action('revert', {'path': path, 'scope': 'working'});
    }
  }

  Future<void> _commitFiles() async {
    final text = _message.text.trim();
    if (text.isEmpty || _busy) return;
    final staged = _group(true).length;
    if (staged == 0) {
      final accepted = await _confirmWork(
        context,
        tr(context, '提交全部更改', 'Commit all changes'),
        tr(
          context,
          '没有暂存的文件。暂存并提交当前工作区的所有更改？',
          'No files are staged. Stage and commit all current changes?',
        ),
      );
      if (!accepted || !mounted) return;
    }
    final result = await _action('commit', {
      'message': text,
      'addAll': staged == 0,
    });
    if (result && mounted) {
      _message.clear();
      _workToast(context, tr(context, '已提交', 'Committed'));
    }
  }

  List<String> _branchNames(_Row row) =>
      (row['all'] is List
              ? (row['all'] as List).whereType<String>()
              : const <String>[])
          .toList();

  Future<void> _checkout() async {
    if (_changed.isNotEmpty) {
      _workToast(
        context,
        tr(
          context,
          '请先处理尚未提交的更改。',
          'Resolve uncommitted changes before switching branches.',
        ),
      );
      return;
    }
    try {
      final rows = _map(
        await widget.api.get('/api/git/branches', query: _query),
      );
      if (!mounted) return;
      final branch = await _choose(tr(context, '切换分支', 'Switch branch'), [
        for (final name in _branchNames(rows))
          if (!name.startsWith('remotes/') && name != _branch) (name, name, ''),
      ]);
      if (branch != null && mounted) {
        await _action('checkout', {'branch': branch});
      }
    } catch (error) {
      if (mounted) setState(() => _actionError = error);
    }
  }

  Future<String?> _choose(
    String title,
    List<(String, String, String)> entries,
  ) => showBackSheet<String>(
    context: context,
    backgroundColor: oc(context).bg,
    useSafeArea: true,
    builder: (sheet) => SafeArea(
      top: false,
      child: Column(
        children: [
          _detailHeader(sheet, title, () => Navigator.pop(sheet)),
          Expanded(
            child: entries.isEmpty
                ? _workMessage(
                    sheet,
                    tr(sheet, '没有可供选择的选项', 'No options available'),
                  )
                : ListView.builder(
                    itemCount: entries.length,
                    itemBuilder: (_, i) {
                      final item = entries[i];
                      return ListTile(
                        title: Text(
                          item.$2,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _workText(sheet),
                        ),
                        subtitle: item.$3.isEmpty
                            ? null
                            : Text(
                                item.$3,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: _workText(
                                  sheet,
                                  size: 12,
                                  color: oc(sheet).muted,
                                ),
                              ),
                        onTap: () => Navigator.pop(sheet, item.$1),
                      );
                    },
                  ),
          ),
        ],
      ),
    ),
  );

  Future<void> _chooseComparison() async {
    if (_mode == _ChangesMode.branch) {
      final base = await _choose(tr(context, '选择基准分支', 'Select base branch'), [
        for (final branch in _branchNames(_branches))
          if (branch != _branch) (branch, branch, ''),
      ]);
      if (base == null || !mounted) return;
      setState(() => _base = base);
    } else if (_mode == _ChangesMode.commit) {
      final hash = await _choose(tr(context, '选择提交', 'Select commit'), [
        for (final row in _commits)
          (_text(row['hash']), _text(row['message']), _text(row['hash'])),
      ]);
      if (hash == null || !mounted) return;
      setState(() => _commit = hash);
    }
    await _load();
  }

  Widget _pill(String label, String icon, VoidCallback? action) => InkWell(
    onTap: action,
    borderRadius: BorderRadius.circular(7),
    child: Ink(
      decoration: BoxDecoration(
        color: oc(context).fg.withValues(alpha: .045),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _workText(context, size: 13),
              ),
            ),
            const SizedBox(width: 5),
            OcIcon(icon, size: 15, color: oc(context).muted),
          ],
        ),
      ),
    ),
  );

  Widget _changeRow(_Row row, {required bool staged}) {
    final c = oc(context);
    final path = _text(row['path']);
    final name = _name(path);
    final normalized = _normalize(path);
    final slash = normalized.lastIndexOf('/');
    final parent = slash > 0 ? normalized.substring(0, slash) : '';
    final rawCode = _text(
      _mode == _ChangesMode.working
          ? (staged ? row['index'] : row['working_dir'])
          : (row['status'] ?? row['changeType']),
    ).trim();
    final code = switch (rawCode.toLowerCase()) {
      'added' => 'A',
      'deleted' => 'D',
      'modified' => 'M',
      'renamed' => 'R',
      '' => 'M',
      _ => rawCode[0].toUpperCase(),
    };
    final tone = switch (code) {
      'D' || 'U' => c.error,
      'A' => c.success,
      'M' => c.warning,
      _ => c.muted,
    };
    final stats = _mode == _ChangesMode.working
        ? _map(
            _map(
              _map(_status['diffStats'])[staged ? 'staged' : 'working'],
            )[path],
          )
        : row;
    final plus = _num(stats['insertions'] ?? stats['additions']);
    final minus = _num(stats['deletions']);
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: () => _openDiff(row, staged),
      onLongPress: _mode == _ChangesMode.working && !staged && !_busy
          ? () => _revert(path)
          : null,
      child: SizedBox(
        height: 42,
        child: Row(
          children: [
            const SizedBox(width: 8),
            OcIcon(
              _reviewed.contains(_reviewKey(row, staged))
                  ? 'check'
                  : 'file-text',
              size: 15,
              color: c.muted,
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                    style: _workText(context, size: 13),
                  ),
                  if (parent.isNotEmpty)
                    Text(
                      parent,
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                      style: _workText(context, size: 11, color: c.muted),
                    ),
                ],
              ),
            ),
            if (plus > 0)
              Text(
                '+$plus ',
                style: _workText(context, size: 11, color: c.success),
              ),
            if (minus > 0)
              Text(
                '−$minus ',
                style: _workText(context, size: 11, color: c.error),
              ),
            SizedBox(
              width: 23,
              child: Text(
                code,
                textAlign: TextAlign.center,
                style: _workText(
                  context,
                  size: 12,
                  color: tone,
                  weight: FontWeight.w600,
                ),
              ),
            ),
            if (_mode == _ChangesMode.working)
              _WorkButton(
                staged ? 'subtract' : 'add',
                staged
                    ? tr(context, '取消暂存', 'Unstage')
                    : tr(context, '暂存', 'Stage'),
                _busy
                    ? null
                    : () =>
                          _action(staged ? 'unstage' : 'stage', {'path': path}),
                size: 32,
                glyph: 15,
              ),
          ],
        ),
      ),
    );
  }

  Widget _groupHeader(bool staged, List<_Row> rows) {
    final c = oc(context);
    final collapsed = _collapsed.contains(staged);
    return Row(
      children: [
        Expanded(
          child: InkWell(
            onTap: () => setState(
              () => collapsed
                  ? _collapsed.remove(staged)
                  : _collapsed.add(staged),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              child: Row(
                children: [
                  AnimatedRotation(
                    turns: collapsed ? 0 : .25,
                    duration: motionTime(context),
                    curve: ocEase,
                    child: OcIcon('arrow-right-s', size: 14, color: c.muted),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    staged
                        ? tr(context, '已暂存的更改', 'Staged changes')
                        : tr(context, '未暂存的更改', 'Unstaged changes'),
                    style: _workText(
                      context,
                      size: 13,
                      weight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(width: 7),
                  Text(
                    '${rows.length}',
                    style: _workText(context, size: 11, color: c.muted),
                  ),
                ],
              ),
            ),
          ),
        ),
        _WorkButton(
          staged ? 'subtract' : 'add',
          staged
              ? tr(context, '取消暂存全部', 'Unstage all')
              : tr(context, '暂存全部', 'Stage all'),
          _busy
              ? null
              : () => _action(staged ? 'unstage' : 'stage', {
                  'paths': rows.map((row) => row['path']).toList(),
                }),
          size: 32,
          glyph: 15,
        ),
      ],
    );
  }

  Widget _diffView(_Row file) {
    final c = oc(context);
    final reviewKey = _reviewKey(file, _isStaged);
    final reviewed = _reviewed.contains(reviewKey);
    final diff = _diff;
    return Column(
      children: [
        _detailHeader(
          context,
          _name(_text(file['path'])),
          back,
          trailing: [
            _WorkButton(
              'text-wrap',
              tr(context, '自动换行', 'Word wrap'),
              () => setState(() => _wrap = !_wrap),
              glyph: 16,
              color: _wrap ? c.primary : null,
            ),
            _WorkButton(
              'checkbox-circle',
              reviewed
                  ? tr(context, '取消已审阅', 'Mark unreviewed')
                  : tr(context, '标记已审阅', 'Mark reviewed'),
              diff == null
                  ? null
                  : () => setState(
                      () => reviewed
                          ? _reviewed.remove(reviewKey)
                          : _reviewed.add(reviewKey),
                    ),
              glyph: 17,
              color: reviewed ? c.success : null,
            ),
          ],
        ),
        Expanded(
          child: _diffError != null
              ? _workMessage(
                  context,
                  _errorText(_diffError!),
                  error: true,
                  retry: () => _openDiff(file, _isStaged),
                )
              : diff == null
              ? _workLoading(context)
              : diff.isEmpty
              ? _workMessage(
                  context,
                  tr(context, '没有可显示的文本差异', 'No text diff available'),
                )
              : CodeView(diff, hint: 'diff', wrap: _wrap),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => BackPreview.detail(
    active: _file != null,
    onBack: back,
    behind: _changesList,
    child: _file == null
        ? _changesList(context)
        : ColoredBox(color: oc(context).bg, child: _diffView(_file!)),
  );

  Widget _changesList(BuildContext context) {
    final c = oc(context);
    final working = _mode == _ChangesMode.working;
    final changed = working ? _changed : _comparison;
    final staged = _group(true)
        .where(
          (row) => !_reviewOnly || !_reviewed.contains(_reviewKey(row, true)),
        )
        .toList();
    final unstaged = _group(false)
        .where(
          (row) => !_reviewOnly || !_reviewed.contains(_reviewKey(row, false)),
        )
        .toList();
    final comparison = _comparison
        .where(
          (row) => !_reviewOnly || !_reviewed.contains(_reviewKey(row, false)),
        )
        .toList();
    final shownCount = working
        ? staged.length + unstaged.length
        : comparison.length;
    final selectedCommit = _commits
        .where((row) => row['hash'] == _commit)
        .firstOrNull;
    Widget body;
    if (widget.directory.isEmpty) {
      body = _workMessage(
        context,
        tr(context, '未选择目录', 'No directory selected'),
      );
    } else if (_error != null) {
      body = _workMessage(
        context,
        _errorText(_error!),
        error: true,
        retry: _load,
      );
    } else if (_loading && changed.isEmpty) {
      body = _workLoading(context);
    } else if (shownCount == 0) {
      body = _workMessage(
        context,
        changed.isNotEmpty
            ? tr(context, '所有文件均已审阅', 'All files reviewed')
            : _mode == _ChangesMode.turn
            ? tr(context, '上一轮没有更改', 'No changes in the last turn')
            : _mode == _ChangesMode.branch && _base == null
            ? tr(context, '请选择基准分支', 'Select a base branch')
            : tr(context, '没有更改', 'No changes'),
      );
    } else {
      body = RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            if (working) ...[
              if (staged.isNotEmpty) ...[
                _groupHeader(true, staged),
                MotionFold(
                  !_collapsed.contains(true),
                  Column(
                    children: staged
                        .map((row) => _changeRow(row, staged: true))
                        .toList(),
                  ),
                ),
              ],
              if (unstaged.isNotEmpty) ...[
                _groupHeader(false, unstaged),
                MotionFold(
                  !_collapsed.contains(false),
                  Column(
                    children: unstaged
                        .map((row) => _changeRow(row, staged: false))
                        .toList(),
                  ),
                ),
              ],
            ] else
              ...comparison.map((row) => _changeRow(row, staged: false)),
          ],
        ),
      );
    }
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: c.edge)),
          ),
          child: Row(
            children: [
              PopupMenuButton<_ChangesMode>(
                tooltip: tr(context, '选择比较范围', 'Select comparison scope'),
                initialValue: _mode,
                onSelected: (mode) {
                  if (_mode == mode) return;
                  setState(() {
                    _mode = mode;
                    _comparison = [];
                    _error = null;
                    _actionError = null;
                  });
                  unawaited(_load());
                },
                itemBuilder: (_) => [
                  for (final mode in _ChangesMode.values)
                    if (mode != _ChangesMode.branch || _git)
                      PopupMenuItem(value: mode, child: Text(_label(mode))),
                ],
                child: _pill(_label(_mode), 'arrow-down-s', null),
              ),
              if (_mode == _ChangesMode.branch ||
                  _mode == _ChangesMode.commit) ...[
                const SizedBox(width: 7),
                Expanded(
                  child: _pill(
                    _mode == _ChangesMode.branch
                        ? _base ?? tr(context, '选择基准', 'Select base')
                        : selectedCommit == null
                        ? tr(context, '选择提交', 'Select commit')
                        : _text(selectedCommit['message']),
                    'arrow-down-s',
                    _loading ? null : _chooseComparison,
                  ),
                ),
              ] else
                const Spacer(),
              if (changed.isNotEmpty)
                _WorkButton(
                  'checkbox-circle',
                  tr(context, '仅显示未审阅的文件', 'Show only unreviewed files'),
                  () => setState(() => _reviewOnly = !_reviewOnly),
                  size: 34,
                  glyph: 17,
                  color: _reviewOnly ? c.primary : null,
                ),
              if (!working)
                _WorkButton(
                  'refresh',
                  tr(context, '刷新', 'Refresh'),
                  _loading ? null : _load,
                  size: 34,
                  glyph: 16,
                ),
            ],
          ),
        ),
        if (working && _git)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
            child: Row(
              children: [
                OcIcon('git-branch', size: 16, color: c.muted),
                const SizedBox(width: 6),
                Flexible(
                  child: _pill(
                    _branch,
                    'arrow-down-s',
                    _busy ? null : _checkout,
                  ),
                ),
                const Spacer(),
                if (_num(_status['ahead']) > 0)
                  Text(
                    '↑${_status['ahead']} ',
                    style: _workText(context, color: c.muted, size: 12),
                  ),
                if (_num(_status['behind']) > 0)
                  Text(
                    '↓${_status['behind']} ',
                    style: _workText(context, color: c.muted, size: 12),
                  ),
                _WorkButton(
                  'refresh',
                  tr(context, '刷新', 'Refresh'),
                  _loading || _busy ? null : _load,
                  size: 32,
                  glyph: 16,
                ),
              ],
            ),
          ),
        if (_actionError != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Text(
              _errorText(_actionError!),
              style: _workText(context, size: 12, color: c.error),
            ),
          ),
        if (_busy) LinearProgressIndicator(minHeight: 1.5, color: c.primary),
        Expanded(child: body),
        if (working && _git && _changed.isNotEmpty)
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: c.edge)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _message,
                  style: _workText(context),
                  minLines: 2,
                  maxLines: 4,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    hintText: tr(context, '提交信息', 'Commit message'),
                    hintStyle: _workText(context, color: c.muted, size: 13),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(7),
                      borderSide: BorderSide(color: c.edge),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(7),
                      borderSide: BorderSide(color: c.edge),
                    ),
                  ),
                ),
                const SizedBox(height: 7),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: c.primary,
                    foregroundColor: c.onPrimary,
                    minimumSize: const Size.fromHeight(36),
                  ),
                  onPressed: _busy || _message.text.trim().isEmpty
                      ? null
                      : _commitFiles,
                  child: Text(tr(context, '提交', 'Commit')),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
