part of '../workspace.dart';

class _WorkFiles extends StatefulWidget {
  const _WorkFiles({super.key, required this.api, required this.directory});
  final OcApi api;
  final String directory;

  @override
  State<_WorkFiles> createState() => _WorkFilesState();
}

class _WorkFilesState extends State<_WorkFiles> {
  final _search = TextEditingController();
  final _stack = <String>[];
  final _scrollers = <String, double>{};
  final _scroll = ScrollController();
  Timer? _debounce;
  List<_Row> _entries = [], _matches = [];
  Object? _listError, _searchError, _fileError;
  String? _file, _content;
  bool _loading = false, _searching = false, _binary = false, _wrap = false;
  int _listVersion = 0, _searchVersion = 0, _fileVersion = 0;

  String get _directory => _stack.lastOrNull ?? widget.directory;
  Map<String, String> get _query => {'directory': widget.directory};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load({bool keep = false}) async {
    if (_directory.isEmpty) return;
    final request = ++_listVersion;
    final path = _directory;
    setState(() {
      _listError = null;
      _loading = true;
      if (!keep) _entries = [];
    });
    try {
      final value = _map(
        await widget.api.get(
          '/api/fs/list',
          query: {..._query, 'path': path, 'respectGitignore': 'true'},
        ),
      );
      final entries = _rows(value['entries']);
      entries.sort((a, b) {
        if ((a['isDirectory'] == true) != (b['isDirectory'] == true)) {
          return a['isDirectory'] == true ? -1 : 1;
        }
        return _text(
          a['name'],
        ).toLowerCase().compareTo(_text(b['name']).toLowerCase());
      });
      if (!mounted || request != _listVersion) return;
      setState(() {
        _entries = entries;
        _loading = false;
      });
      _restoreScroll();
    } catch (error) {
      if (!mounted || request != _listVersion) return;
      setState(() {
        _loading = false;
        _listError = error;
      });
    }
  }

  void _rememberScroll() {
    if (_scroll.hasClients && _search.text.trim().isEmpty) {
      _scrollers[_directory] = _scroll.offset;
    }
  }

  void _restoreScroll() {
    final dir = _directory;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          dir != _directory ||
          _file != null ||
          !_scroll.hasClients ||
          _search.text.trim().isNotEmpty) {
        return;
      }
      _scroll.jumpTo(
        (_scrollers[dir] ?? 0).clamp(0.0, _scroll.position.maxScrollExtent),
      );
    });
  }

  void _onSearch(String text) {
    _debounce?.cancel();
    final request = ++_searchVersion;
    final query = text.trim();
    final directory = _directory;
    setState(() {
      _matches = [];
      _searchError = null;
      _searching = query.isNotEmpty;
    });
    if (query.isEmpty) {
      _restoreScroll();
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 250), () async {
      try {
        final value = _map(
          await widget.api.get(
            '/api/fs/search',
            query: {
              'directory': directory,
              'query': query,
              'limit': '40',
              'respectGitignore': 'true',
            },
          ),
        );
        if (!mounted || request != _searchVersion) return;
        setState(() {
          _matches = _rows(value['files']);
          _searching = false;
        });
      } catch (error) {
        if (!mounted || request != _searchVersion) return;
        setState(() {
          _searching = false;
          _searchError = error;
        });
      }
    });
  }

  bool back() {
    if (_file != null) {
      _fileVersion++;
      setState(() => _file = null);
      _restoreScroll();
      return true;
    }
    if (_search.text.isNotEmpty) {
      _search.clear();
      _onSearch('');
      return true;
    }
    if (_stack.isEmpty) return false;
    _rememberScroll();
    setState(() => _stack.removeLast());
    unawaited(_load());
    return true;
  }

  void _openDir(String path) {
    if (path.isEmpty || _normalize(path) == _normalize(_directory)) return;
    _rememberScroll();
    _search.clear();
    _onSearch('');
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _stack.add(path));
    unawaited(_load());
  }

  Future<void> _open(String path) async {
    if (path.isEmpty) return;
    _rememberScroll();
    FocusManager.instance.primaryFocus?.unfocus();
    final request = ++_fileVersion;
    final ext = path.split('.').last.toLowerCase();
    final unsupported = const {
      'pdf',
      'exe',
      'dll',
      'zip',
      'rar',
      '7z',
      'gz',
      'tar',
      'mp3',
      'mp4',
      'mov',
      'webm',
      'ogg',
      'psd',
      'blend',
      'xlsx',
      'docx',
      'pptx',
      'bin',
      'db',
      'sqlite',
      'apk',
      'png',
      'gif',
      'jpeg',
      'jpg',
      'ico',
      'webp',
      'bmp',
      'heic',
    }.contains(ext);
    setState(() {
      _file = path;
      _fileError = null;
      _content = null;
      _binary = unsupported;
    });
    if (unsupported) return;
    try {
      final value = await widget.api.get(
        '/api/fs/read',
        query: {..._query, 'path': path},
      );
      if (!mounted || request != _fileVersion) return;
      final text = switch (value) {
        null => '',
        String raw => raw,
        Map() || List() => const JsonEncoder.withIndent('  ').convert(value),
        _ => throw StateError(
          tr(context, '服务器没有返回文件文本', 'The server did not return file text'),
        ),
      };
      setState(() {
        _binary = text.contains('\x00');
        _content = text;
      });
    } catch (error) {
      if (!mounted || request != _fileVersion) return;
      setState(() => _fileError = error);
    }
  }

  String _kind(String name, bool dir) {
    if (dir) return 'folder';
    final ext = name.split('.').last.toLowerCase();
    if (const [
      'png',
      'jpg',
      'webp',
      'gif',
      'jpeg',
      'svg',
      'ico',
      'bmp',
    ].contains(ext)) {
      return 'image';
    }
    if (const [
      'html',
      'js',
      'ts',
      'tsx',
      'dart',
      'py',
      'rs',
      'css',
      'c',
      'cpp',
      'json',
      'yaml',
      'toml',
      'go',
    ].contains(ext)) {
      return 'code';
    }
    return 'file-text';
  }

  String _formatSize(dynamic value) {
    if (value is! num) return '';
    if (value < 1024) return '$value B';
    var size = value / 1024;
    for (final unit in const ['KB', 'MB', 'GB', 'TB']) {
      if (size < 1024 || unit == 'TB') {
        return '${size.toStringAsFixed(size >= 10 ? 0 : 1)} $unit';
      }
      size /= 1024;
    }
    return '';
  }

  Future<void> _copyPath(String path) async {
    await Clipboard.setData(ClipboardData(text: path));
    if (mounted) _workToast(context, tr(context, '已复制路径', 'Path copied'));
  }

  Widget _entry(_Row entry, bool search) {
    final c = oc(context);
    final path = _text(entry['path']);
    final name = _text(entry['name']).isEmpty
        ? _name(path)
        : _text(entry['name']);
    final dir = !search && entry['isDirectory'] == true;
    final label = _normalize(path);
    final root = _normalize(widget.directory);
    final relative = label.startsWith('$root/')
        ? label.substring(root.length + 1)
        : label;
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: path.isEmpty ? null : () => dir ? _openDir(path) : _open(path),
      onLongPress: path.isEmpty
          ? null
          : () => showBackSheet<void>(
              context: context,
              backgroundColor: c.bg,
              builder: (sheet) => SafeArea(
                child: ListTile(
                  leading: OcIcon('file-copy', size: 18, color: c.muted),
                  title: Text(
                    tr(sheet, '复制路径', 'Copy path'),
                    style: _workText(sheet),
                  ),
                  onTap: () {
                    Navigator.pop(sheet);
                    unawaited(_copyPath(path));
                  },
                ),
              ),
            ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: SizedBox(
          height: search ? 52 : 44,
          child: Row(
            children: [
              OcIcon(_kind(name, dir), size: 16, color: dir ? c.fg : c.muted),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                      style: _workText(context),
                    ),
                    if (search && relative != name)
                      Text(
                        relative,
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                        style: _workText(context, size: 11, color: c.muted),
                      ),
                  ],
                ),
              ),
              if (dir)
                OcIcon('arrow-right-s', size: 16, color: c.muted)
              else if (!search && entry['size'] is num)
                Text(
                  _formatSize(entry['size']),
                  style: _workText(context, size: 11, color: c.muted),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _preview(String path) {
    final c = oc(context);
    final content = _content;
    Widget body;
    if (_fileError != null) {
      body = _workMessage(
        context,
        _errorText(_fileError!),
        error: true,
        retry: () => _open(path),
      );
    } else if (_binary) {
      body = _workMessage(
        context,
        tr(
          context,
          '此文件格式不支持文本预览。',
          'This file format does not support text preview.',
        ),
      );
    } else if (content == null) {
      body = _workLoading(context);
    } else if (content.isEmpty) {
      body = _workMessage(
        context,
        tr(context, '空文件', 'Empty file'),
        centered: false,
      );
    } else {
      body = CodeView(content, hint: path, wrap: _wrap);
    }
    return Column(
      children: [
        _detailHeader(
          context,
          _name(path),
          back,
          trailing: [
            if (!_binary && content != null) ...[
              _WorkButton(
                'text-wrap',
                tr(context, '自动换行', 'Word wrap'),
                () => setState(() => _wrap = !_wrap),
                glyph: 16,
                color: _wrap ? c.primary : null,
              ),
              _WorkButton(
                'file-copy',
                tr(context, '复制内容', 'Copy contents'),
                () => Clipboard.setData(ClipboardData(text: content)),
                glyph: 16,
              ),
            ],
          ],
        ),
        Expanded(child: body),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => BackPreview.detail(
    active: _file != null || _stack.isNotEmpty || _search.text.isNotEmpty,
    onBack: back,
    behind: _file != null ? _fileList : null,
    child: _file == null
        ? _fileList(context)
        : ColoredBox(color: oc(context).bg, child: _preview(_file!)),
  );

  Widget _fileList(BuildContext context) {
    final c = oc(context);
    if (widget.directory.isEmpty) {
      return _workMessage(
        context,
        tr(context, '未选择目录', 'No directory selected'),
      );
    }
    final search = _search.text.trim().isNotEmpty;
    final result = search ? _matches : _entries;
    final error = search ? _searchError : _listError;
    final loading = search ? _searching : _loading;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
          child: Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 36,
                  child: TextField(
                    controller: _search,
                    onTap: _rememberScroll,
                    onChanged: _onSearch,
                    style: _workText(context),
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      prefixIcon: Center(
                        widthFactor: 1,
                        child: OcIcon('search', size: 16, color: c.muted),
                      ),
                      prefixIconConstraints: const BoxConstraints(minWidth: 32),
                      suffixIcon: search
                          ? _WorkButton(
                              'close',
                              tr(context, '清空搜索', 'Clear search'),
                              () {
                                _search.clear();
                                _onSearch('');
                              },
                              size: 32,
                              glyph: 15,
                            )
                          : null,
                      hintText: tr(context, '搜索文件', 'Search files'),
                      hintStyle: _workText(context, color: c.muted),
                      isDense: true,
                      filled: true,
                      fillColor: c.fg.withValues(alpha: .04),
                      contentPadding: const EdgeInsets.symmetric(
                        vertical: 8,
                        horizontal: 8,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(7),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
              ),
              _WorkButton(
                'refresh',
                tr(context, '刷新', 'Refresh'),
                loading
                    ? null
                    : () {
                        if (search) {
                          _onSearch(_search.text);
                        } else {
                          unawaited(_load(keep: true));
                        }
                      },
                size: 36,
                glyph: 16,
              ),
            ],
          ),
        ),
        if (_stack.isNotEmpty && !search)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: InkWell(
              onTap: back,
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                height: 44,
                child: Row(
                  children: [
                    const SizedBox(width: 8),
                    OcIcon('arrow-left', size: 16, color: c.muted),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _name(_directory),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _workText(context, color: c.muted),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        Expanded(
          child: error != null
              ? _workMessage(
                  context,
                  _errorText(error),
                  error: true,
                  retry: search ? () => _onSearch(_search.text) : _load,
                  centered: false,
                )
              : result.isEmpty && loading
              ? _workLoading(context)
              : result.isEmpty
              ? _workMessage(
                  context,
                  search
                      ? tr(context, '未找到匹配的文件', 'No matching files')
                      : tr(context, '此文件夹为空', 'This folder is empty'),
                  centered: false,
                )
              : RefreshIndicator(
                  onRefresh: () async {
                    if (search) {
                      _onSearch(_search.text);
                    } else {
                      await _load(keep: true);
                    }
                  },
                  child: ListView.builder(
                    controller: _scroll,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
                    itemCount: result.length,
                    itemBuilder: (_, index) => _entry(result[index], search),
                  ),
                ),
        ),
      ],
    );
  }
}
