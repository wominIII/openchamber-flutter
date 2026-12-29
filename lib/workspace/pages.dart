part of '../workspace.dart';

const _receivedPath = '/api/openchamber/received-pages';
const _sentPath = '/api/openchamber/share-pages/sent';

class _WorkPages extends StatefulWidget {
  const _WorkPages({required this.api});
  final OcApi api;

  @override
  State<_WorkPages> createState() => _WorkPagesState();
}

class _WorkPagesState extends State<_WorkPages> {
  bool _archived = false, _search = false, _loading = true;
  String _query = '';
  int _filter = 0;
  final _pages = <({bool sent, _Row item})>[];
  final _errors = <bool, String>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    Future<void> read(bool sent) async {
      try {
        final result = _map(
          await widget.api.get(sent ? _sentPath : _receivedPath),
        );
        if (result['pages'] is! List) throw const FormatException();
        _pages.removeWhere((entry) => entry.sent == sent);
        for (final row in _rows(result['pages'])) {
          if (sent
              ? (_text(row['sessionId']).isEmpty ||
                    _text(row['callId']).isEmpty)
              : _text(row['receivedId']).isEmpty) {
            continue;
          }
          _pages.add((sent: sent, item: row));
        }
        _errors.remove(sent);
      } catch (e) {
        _errors[sent] = _errorText(e);
      }
    }

    await Future.wait([read(false), read(true)]);
    if (!mounted) return;
    _pages.sort(
      (a, b) => _num(b.item['createdAt']).compareTo(_num(a.item['createdAt'])),
    );
    setState(() => _loading = false);
  }

  String _title(_Row row) => _text(row['title']).trim().isEmpty
      ? tr(context, '无标题', 'Untitled')
      : _text(row['title']);

  void _open(_Row row, bool sent) {
    String id(String key) => Uri.encodeComponent(_text(row[key]));
    final path = sent
        ? '/api/openchamber/sessions/${id('sessionId')}/share-pages/${id('callId')}'
        : '$_receivedPath/${id('receivedId')}';
    final title = _title(row);
    final page = widget.api.get(path).then(_map);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          body: SafeArea(
            child: Column(
              children: [
                _detailHeader(context, title, () => Navigator.pop(context)),
                Expanded(
                  child: FutureBuilder<_Row>(
                    future: page,
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return _workMessage(
                          context,
                          _errorText(snapshot.error!),
                          error: true,
                        );
                      }
                      final data = snapshot.data;
                      if (data == null) return _workLoading(context);
                      final source = _map(data['source']);
                      final kind = _text(source['format'] ?? data['kind']);
                      final steps = _rows(source['steps'] ?? data['plan']);
                      final sections = <String>{
                        _text(source['summary'] ?? data['summary']),
                        _text(data['message']),
                        if (kind == 'message' ||
                            (kind == 'plan' && steps.isEmpty))
                          _text(source['text']),
                        for (final (i, step) in steps.indexed)
                          '${i + 1}. ${_text(step['title'])}\n${_text(step['detail'])}'
                              .trim(),
                        _text(_map(data['answer'])['summary']),
                        for (final recipient in _rows(data['recipients']))
                          _text(
                            _map(recipient['answer'])['summary'] ??
                                recipient['answerSummary'],
                          ),
                      }..removeWhere((s) => s.trim().isEmpty);
                      if (kind == 'html' || kind == 'ui') {
                        sections.add(
                          tr(
                            context,
                            '请在原版 OpenChamber 中打开交互页面。',
                            'Open the interactive page in OpenChamber.',
                          ),
                        );
                      }
                      if (sections.isEmpty) {
                        sections.add(
                          tr(
                            context,
                            '此页面暂无可查看的文本。',
                            'No text is available for this page.',
                          ),
                        );
                      }
                      return ListView(
                        padding: const EdgeInsets.all(16),
                        children: [
                          for (final section in sections)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 16),
                              child: SelectableText(
                                section,
                                style: _workText(context, size: 16),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = oc(context);
    final labels = [
      tr(context, '全部', 'All'),
      tr(context, '已接收', 'Received'),
      tr(context, '已发送', 'Sent'),
    ];
    bool matches(bool sent) => _filter == 0 || _filter == (sent ? 2 : 1);
    final items = _pages
        .where(
          (entry) =>
              matches(entry.sent) &&
              (entry.item['archivedAt'] != null) == _archived &&
              _title(entry.item).toLowerCase().contains(_query),
        )
        .toList();
    final failures = _errors.entries.where((e) => matches(e.key));
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: _search
                    ? TextField(
                        autofocus: true,
                        decoration: InputDecoration(
                          hintText: tr(context, '搜索页面', 'Search pages'),
                        ),
                        onChanged: (value) =>
                            setState(() => _query = value.toLowerCase().trim()),
                      )
                    : SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          spacing: 4,
                          children: [
                            for (final (i, label) in labels.indexed)
                              Material(
                                color: _filter == i
                                    ? c.hover
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(7),
                                child: InkWell(
                                  onTap: () => setState(() => _filter = i),
                                  child: Container(
                                    height: 36,
                                    alignment: Alignment.center,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                    ),
                                    child: Text(
                                      label,
                                      style: _workText(
                                        context,
                                        color: _filter == i ? c.fg : c.muted,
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
                tr(context, '搜索页面', 'Search pages'),
                () => setState(() {
                  _search = !_search;
                  _query = '';
                }),
                size: 36,
                glyph: 16,
              ),
              _WorkButton(
                'inbox-archive',
                tr(context, '归档', 'Archive'),
                () => setState(() => _archived = !_archived),
                color: _archived ? c.primary : null,
                size: 36,
                glyph: 16,
              ),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? _workLoading(context)
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      for (final e in failures)
                        _workMessage(
                          context,
                          '${labels[e.key ? 2 : 1]} · ${e.value}',
                          error: true,
                          retry: _load,
                        ),
                      if (items.isEmpty && failures.isEmpty)
                        _workMessage(
                          context,
                          _query.isNotEmpty
                              ? tr(
                                  context,
                                  '没有符合搜索条件的页面。',
                                  'No pages match your search.',
                                )
                              : _archived
                              ? tr(context, '没有已归档的页面。', 'No archived pages.')
                              : tr(
                                  context,
                                  '暂无页面。你分享的页面和他人分享给你的页面会显示在这里。',
                                  'No pages yet. Pages you share and pages shared with you show up here.',
                                ),
                        ),
                      for (final entry in items)
                        ListTile(
                          leading: OcIcon(
                            entry.sent ? 'send-plane' : 'pages',
                            color: c.muted,
                            size: 16,
                          ),
                          title: Text(
                            _title(entry.item),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            labels[entry.sent ? 2 : 1],
                            style: _workText(context, color: c.muted),
                          ),
                          onTap: () => _open(entry.item, entry.sent),
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}
