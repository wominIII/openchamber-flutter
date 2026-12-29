part of '../workspace.dart';

class _WorkPreview extends StatefulWidget {
  const _WorkPreview({required this.api, required this.directory});
  final OcApi api;
  final String directory;

  @override
  State<_WorkPreview> createState() => _WorkPreviewState();
}

class _WorkPreviewState extends State<_WorkPreview> {
  final _address = TextEditingController();
  List<_Row> _servers = [];
  bool _loading = true;
  Object? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = _map(
        await widget.api.get(
          '/api/dev-servers',
          query: {
            if (widget.directory.isNotEmpty) 'directory': widget.directory,
          },
        ),
      );
      if (mounted) setState(() => _servers = _rows(data['servers']));
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _open([String? target]) async {
    final text = (target ?? _address.text).trim();
    if (text.isEmpty) return;
    final input = text.contains('://') ? text : 'https://$text';
    final uri = Uri.tryParse(input);
    if (uri == null ||
        !['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      setState(
        () => _notice = tr(
          context,
          '请输入有效的 HTTP 或 HTTPS 地址。',
          'Enter a valid HTTP or HTTPS address.',
        ),
      );
      return;
    }
    if ([
      'localhost',
      '127.0.0.1',
      '::1',
      '0.0.0.0',
    ].contains(uri.host.toLowerCase())) {
      setState(() {
        _address.text = text;
        _notice = tr(
          context,
          '此地址仅能在服务器本机访问。请使用手机可访问的服务器地址和对应端口。',
          'This address is local to the server. Enter a server address and port reachable by your phone.',
        );
      });
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _address.text = text;
      _notice = null;
    });
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // Use the same concise prompt for missing activity and launch failures.
    }
    if (mounted) {
      setState(
        () => _notice = tr(
          context,
          '无法打开外部浏览器。',
          'Could not open an external browser.',
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = oc(context);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 3, 8, 7),
          child: Row(
            children: [
              _WorkButton(
                'home',
                tr(context, '主页', 'Home'),
                () {
                  _address.clear();
                  setState(() => _notice = null);
                },
                size: 34,
                glyph: 16,
              ),
              _WorkButton(
                'refresh',
                tr(context, '刷新', 'Refresh'),
                _loading ? null : _load,
                size: 34,
                glyph: 16,
              ),
              Expanded(
                child: SizedBox(
                  height: 35,
                  child: TextField(
                    controller: _address,
                    keyboardType: TextInputType.url,
                    textInputAction: TextInputAction.go,
                    autocorrect: false,
                    onSubmitted: _open,
                    style: _workText(context, size: 13),
                    decoration: InputDecoration(
                      hintText: tr(context, '输入网址', 'Enter a URL'),
                      hintStyle: _workText(context, size: 13, color: c.muted),
                      filled: true,
                      fillColor: c.fg.withValues(alpha: .04),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(7),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 7,
                      ),
                      isDense: true,
                    ),
                  ),
                ),
              ),
              _WorkButton(
                'external-link',
                tr(context, '在浏览器中打开', 'Open in browser'),
                _open,
                size: 35,
                glyph: 16,
              ),
            ],
          ),
        ),
        if (_notice != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 5, 14, 8),
            child: Text(
              _notice!,
              style: _workText(context, size: 12, color: c.warning),
            ),
          ),
        Expanded(
          child: _loading && _servers.isEmpty
              ? _workLoading(context)
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
                  children: [
                    Text(
                      tr(context, '开发服务器', 'Development servers'),
                      style: _workText(context, weight: FontWeight.w600),
                    ),
                    const SizedBox(height: 6),
                    if (_error != null)
                      Text(
                        tr(
                          context,
                          '无法发现开发服务器。',
                          'Development server discovery is unavailable.',
                        ),
                        style: _workText(context, size: 12, color: c.muted),
                      )
                    else if (_servers.isEmpty)
                      Text(
                        tr(
                          context,
                          '未发现正在运行的开发服务器。',
                          'No running development servers found.',
                        ),
                        style: _workText(context, size: 12, color: c.muted),
                      ),
                    for (final server in _servers)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: OcIcon('global', size: 17, color: c.muted),
                        title: Text(
                          _text(_map(server['page'])['title']).isEmpty
                              ? _text(server['url'])
                              : _text(_map(server['page'])['title']),
                          style: _workText(context),
                        ),
                        subtitle: Text(
                          _text(server['url']),
                          style: _workText(context, size: 11, color: c.muted),
                        ),
                        trailing: OcIcon(
                          'external-link',
                          size: 15,
                          color: c.muted,
                        ),
                        onTap: () => _open(_text(server['url'])),
                      ),
                    const SizedBox(height: 14),
                    Text(
                      tr(
                        context,
                        '预览在系统浏览器中打开，不会共享 OpenChamber 的登录状态。',
                        'Previews open in the system browser without sharing OpenChamber authentication.',
                      ),
                      style: _workText(context, size: 12, color: c.muted),
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}
