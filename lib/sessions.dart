import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'chat_state.dart';
import 'connect_view.dart';
import 'connection.dart';
import 'design.dart';

String directoryName(String path) =>
    path.split(RegExp(r'[/\\]')).where((e) => e.isNotEmpty).lastOrNull ?? path;
typedef _Session = Map<String, dynamic>;

// Drawer routes are short-lived. Retain folds for this connection only.
final _sessionFolds = Expando<Set<String>>();

// OpenChamber stores #RRGGBB today and theme tokens in older project records.
Color _folderColor(
  OcColors palette,
  String path,
  Map<String, dynamic>? project,
) {
  final dark = palette == OcColors.dark;
  final icon = project?['icon'];
  final raw = project?['color'] ?? (icon is Map ? icon['color'] : null);
  final name = raw is String ? raw.trim().toLowerCase() : '';
  final rgb = name.length == 7 && name.startsWith('#')
      ? int.tryParse('ff${name.substring(1)}', radix: 16)
      : null;
  var ink = rgb != null
      ? Color(rgb)
      : switch (name) {
          'primary' => palette.primary,
          'success' => palette.success,
          'error' => palette.error,
          'keyword' => Color(dark ? 0xff34983a : 0xff15764e),
          'string' => Color(dark ? 0xffd58373 : 0xffc25f4b),
          'number' || 'constant' => Color(dark ? 0xff279e93 : 0xff177b8f),
          'type' => Color(dark ? 0xff479cb1 : 0xff0e8294),
          'comment' => Color(dark ? 0xff7d917d : 0xff6c826c),
          _ => null,
        };
  if (ink == null) {
    if (path.isEmpty) return palette.muted;
    // Unregistered directories have no project record. Use their full path,
    // independent of the current list, sort order, search and app process.
    var hash = 0;
    for (final unit in path.codeUnits) {
      hash = (31 * hash + unit) & 0x7fffffff;
    }
    // A golden-angle step separates paths ending in consecutive digits.
    final hue = (hash * 137.508) % 360;
    ink = HSLColor.fromAHSL(1, hue, .64, dark ? .65 : .43).toColor();
  }
  // Preserve the configured color unless it disappears against this theme.
  final background = palette.bg.computeLuminance() + .05;
  final limit = dark ? background * 3 : background / 3;
  var visible = ink;
  for (var step = 1; step <= 10; step++) {
    final light = visible.computeLuminance() + .05;
    if (dark ? light >= limit : light <= limit) break;
    visible = Color.lerp(ink, palette.fg, step / 10)!;
  }
  return visible;
}

class _FolderIcon extends StatelessWidget {
  const _FolderIcon({required this.open, required this.path, this.project});
  final bool open;
  final String path;
  final Map<String, dynamic>? project;

  @override
  Widget build(BuildContext context) {
    final p = oc(context);
    final ink = _folderColor(p, path, project);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: open ? 1 : 0),
      duration: motionTime(context, open ? 315 : 255),
      curve: Curves.easeInOutCubic,
      builder: (_, t, _) => CustomPaint(
        size: const Size.square(18),
        painter: _FolderPainter(t, p.bg, ink),
      ),
    );
  }
}

// The tab stays fixed while the front opens and the sheet slides into view.
class _FolderPainter extends CustomPainter {
  const _FolderPainter(this.t, this.background, this.ink);
  final double t;
  final Color background, ink;

  @override
  void paint(Canvas canvas, Size size) {
    final outline = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 1.35;
    final back = Path()
      ..moveTo(1.5, 14)
      ..lineTo(1.5, 4.3)
      ..quadraticBezierTo(1.5, 3, 2.8, 3)
      ..lineTo(6.4, 3)
      ..lineTo(8.1, 4.8)
      ..lineTo(14.1, 4.8)
      ..quadraticBezierTo(15.4, 4.8, 15.4, 6.1)
      ..lineTo(15.4, 12.6)
      ..lineTo(14.4, 15)
      ..lineTo(2.6, 15)
      ..quadraticBezierTo(1.5, 15, 1.5, 14);
    canvas.drawPath(
      back,
      Paint()..color = ink.withValues(alpha: .12 + .08 * t),
    );
    canvas.drawPath(back, outline);
    if (t > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(3.6, 7.8 - 1.7 * t, 13.7, 12),
          const Radius.circular(.8),
        ),
        Paint()..color = ink.withValues(alpha: .42 * t),
      );
    }
    final y = 6.5 + 2.2 * t;
    final front = Path()
      ..moveTo(1.55, 14.3)
      ..lineTo(1.55 + 2.1 * t, y)
      ..lineTo(15.4 + 1.65 * t, y)
      ..lineTo(15.4 - .35 * t, 14.1)
      ..quadraticBezierTo(15.1, 15, 14.2, 15)
      ..lineTo(2.6, 15)
      ..quadraticBezierTo(1.6, 15, 1.55, 14.3);
    canvas.drawPath(
      front,
      Paint()..color = Color.lerp(background, ink, .22 + .17 * t)!,
    );
    canvas.drawPath(front, outline);
  }

  @override
  bool shouldRepaint(_FolderPainter old) =>
      t != old.t || ink != old.ink || background != old.background;
}

class SessionsPage extends StatefulWidget {
  const SessionsPage({
    super.key,
    required this.chat,
    required this.machine,
    required this.onClose,
    required this.onSettings,
    required this.onMachines,
    this.docked = false,
  });
  final ChatState chat;
  final Machine machine;
  final VoidCallback onClose, onMachines, onSettings;
  final bool docked;
  @override
  State<SessionsPage> createState() => _SessionsPageState();
}

class _SessionsPageState extends State<SessionsPage> {
  ChatState get chat => widget.chat;
  final _search = TextEditingController();
  Set<String> get _collapsed => _sessionFolds[chat] ??= <String>{};
  final _searchFolds = <String>{};
  final _expanded = <String>{};
  final _pins = <String>{};
  final prefs = SharedPreferencesAsync();
  String get prefix =>
      'sidebar.${widget.machine.serverId ?? widget.machine.url}';
  bool _grouped = true,
      _archive = false,
      _searchOpen = false,
      _alphabetical = false;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final pins = await prefs.getStringList('$prefix.pin');
    final grouped = await prefs.getBool('$prefix.grouped');
    final sort = await prefs.getBool('$prefix.sort');
    if (mounted) {
      setState(() {
        _pins.addAll(pins ?? []);
        _grouped = grouped ?? true;
        _alphabetical = sort ?? false;
      });
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _select(_Session item) {
    if (item['id'] != chat.sessionId) {
      unawaited(
        chat.selectSession(item['id'], item['directory'] ?? chat.directory),
      );
    }
    widget.onClose();
  }

  void _draft([String? directory]) {
    chat.newChat(directory);
    widget.onClose();
  }

  Future<void> _project() async {
    final result = await panel<String>(context, _DirectoryPicker(chat));
    if (result != null && mounted) _draft(result);
  }

  Future<void> _rename(_Session row) async {
    final name = TextEditingController(text: row['title']);
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr(context, '重命名会话', 'Rename session')),
        content: TextField(
          controller: name,
          autofocus: true,
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr(context, '取消', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, name.text),
            child: Text(tr(context, '保存', 'Save')),
          ),
        ],
      ),
    );
    if (mounted && result != null && result.trim().isNotEmpty) {
      await chat.rename(row['id'], result.trim());
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      name.dispose();
    });
  }

  Future<void> _actions(_Session row) async {
    final id = row['id'] as String;
    final pinned = _pins.contains(id);
    final choice = await panel<String>(
      context,
      SheetFrame(
        title: row['title'] ?? '',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const OcIcon('edit'),
              title: Text(tr(context, '重命名', 'Rename')),
              onTap: () => Navigator.pop(context, 'rename'),
            ),
            ListTile(
              leading: const OcIcon('pushpin-2'),
              title: Text(
                pinned
                    ? tr(context, '取消置顶', 'Unpin')
                    : tr(context, '置顶', 'Pin'),
              ),
              onTap: () => Navigator.pop(context, 'pin'),
            ),
            if (!_archive)
              ListTile(
                leading: const OcIcon('archive'),
                title: Text(tr(context, '归档', 'Archive')),
                onTap: () => Navigator.pop(context, 'archive'),
              ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (choice == 'rename') await _rename(row);
    if (choice == 'archive') await chat.archive(id);
    if (choice == 'pin') {
      setState(() {
        if (!_pins.remove(id)) _pins.add(id);
      });
      await prefs.setStringList('$prefix.pin', _pins.toList());
    }
  }

  String _age(_Session row) {
    final value = row['time']?['updated'] ?? row['time']?['created'];
    if (value is! num) return '';
    final duration = DateTime.now().difference(
      DateTime.fromMillisecondsSinceEpoch(value.toInt()),
    );
    if (duration.inMinutes < 1) return tr(context, '刚刚', 'now');
    if (duration.inHours < 1) return '${duration.inMinutes}m';
    if (duration.inDays < 1) return '${duration.inHours}h';
    if (duration.inDays < 30) return '${duration.inDays}d';
    return '${duration.inDays ~/ 30}mo';
  }

  Widget _row(_Session row, int index) {
    final p = oc(context);
    final current = row['id'] == chat.sessionId;
    final title = row['title'] as String?;
    final tile = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      child: AnimatedContainer(
        duration: motionTime(context, 180),
        curve: ocEase,
        decoration: BoxDecoration(
          color: current ? p.hover : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Material(
          type: MaterialType.transparency,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            onTap: () => _select(row),
            onLongPress: () => _actions(row),
            borderRadius: BorderRadius.circular(10),
            child: MotionPress(
              depth: .033,
              child: Padding(
                padding: EdgeInsets.fromLTRB(_grouped ? 28 : 12, 10, 12, 10),
                child: Row(
                  children: [
                    if (_pins.contains(row['id']))
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: OcIcon(
                          'pushpin-2-fill',
                          size: 14,
                          color: p.muted,
                        ),
                      ),
                    if (current && chat.busy)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: CircleAvatar(
                          radius: 3,
                          backgroundColor: p.primary,
                        ),
                      ),
                    Expanded(
                      child: Text(
                        title == null || title.isEmpty
                            ? tr(context, '未命名会话', 'Untitled session')
                            : title,
                        style: TextStyle(
                          fontSize: 16,
                          height: 23 / 16,
                          color: p.fg,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _age(row),
                      style: TextStyle(color: p.muted, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return KeyedSubtree(
      key: ValueKey(row['id']),
      child: widget.docked ? tile : MotionRow(index, tile, fromSide: true),
    );
  }

  List<Widget> _list() {
    final p = oc(context);
    final query = _search.text.toLowerCase().trim();
    final groups = <String, List<_Session>>{};
    final projects = {
      for (final project in chat.projects) project['path'] as String: project,
    };
    String label(String key) =>
        projects[key]?['label'] as String? ?? directoryName(key);
    if (_grouped && query.isEmpty && !_archive) {
      for (final key in projects.keys) {
        groups[key] = [];
      }
    }
    final list = chat.sessions.where((s) {
      if (s['parentID'] != null && query.isEmpty) return false;
      if ((s['time']?['archived'] != null) != _archive) return false;
      return query.isEmpty ||
          '${s['title']} ${s['directory']} ${projects[s['directory']]?['label'] ?? ''}'
              .toLowerCase()
              .contains(query);
    }).toList();
    for (final row in list) {
      final key = _grouped ? row['directory'] as String? ?? '' : '';
      (groups[key] ??= []).add(row);
    }
    final keys = groups.keys.toList();
    if (_alphabetical) {
      keys.sort(
        (a, b) => label(a).toLowerCase().compareTo(label(b).toLowerCase()),
      );
    }
    final result = <Widget>[];
    if (groups.isEmpty) {
      result.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 64, 28, 18),
          child: Column(
            children: [
              OcIcon('chat-3', size: 28, color: p.muted),
              const SizedBox(height: 12),
              Text(
                query.isNotEmpty
                    ? tr(context, '未找到会话。', 'No sessions found.')
                    : tr(context, '暂无会话', 'No sessions yet'),
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                ),
              ),
              if (query.isEmpty && !_archive) ...[
                const SizedBox(height: 6),
                Text(
                  tr(
                    context,
                    '开始第一次会话即可在此显示。',
                    'Start your first session to see it here.',
                  ),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: p.muted),
                ),
              ],
            ],
          ),
        ),
      );
    }
    for (final key in keys) {
      final folds = query.isEmpty ? _collapsed : _searchFolds;
      final closed = folds.contains(key);
      final rows = groups[key]!;
      final ordered = [
        ...rows.where((r) => _pins.contains(r['id'])),
        ...rows.where((r) => !_pins.contains(r['id'])),
      ];
      if (_grouped) {
        result.add(
          Semantics(
            key: ValueKey('folder:$key'),
            expanded: !closed,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => setState(() {
                  if (!folds.remove(key)) folds.add(key);
                }),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 2, 6, 2),
                  child: Row(
                    children: [
                      _FolderIcon(
                        open: !closed,
                        path: key,
                        project: projects[key],
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          key.isEmpty
                              ? tr(context, '会话', 'Sessions')
                              : label(key),
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (rows.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: MotionFold(
                            closed,
                            horizontal: true,
                            Text(
                              '${rows.length}',
                              style: TextStyle(fontSize: 12, color: p.muted),
                            ),
                          ),
                        ),
                      OcButton(
                        'add',
                        tr(context, '新会话', 'New chat'),
                        () => _draft(key),
                        size: 36,
                        iconSize: 16,
                        color: p.muted,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      }
      if (!_grouped) {
        for (final (index, row) in ordered.indexed) {
          result.add(
            Builder(key: ValueKey(row['id']), builder: (_) => _row(row, index)),
          );
        }
        continue;
      }
      // Each chunk is its own lazy list child. A folder with hundreds of
      // results should never mount every row just to animate its height.
      const chunk = 8;
      final more =
          ordered.length > chunk && query.isEmpty && !_expanded.contains(key);
      final limit = more ? chunk : ordered.length;
      for (var start = 0; start < limit; start += chunk) {
        final first = start;
        final end = (first + chunk).clamp(0, limit);
        result.add(
          _group(
            key: first == 0 ? ValueKey('group:$key') : ValueKey((key, first)),
            closed: closed,
            child: Builder(
              builder: (_) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = first; i < end; i++) _row(ordered[i], i),
                  if (more)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: const EdgeInsets.only(left: 30),
                        child: TextButton(
                          onPressed: () => setState(() => _expanded.add(key)),
                          child: Text(
                            tr(context, '显示更多', 'Show more'),
                            style: TextStyle(color: p.muted),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      }
    }
    if (chat.hasMoreSessions) {
      result.add(
        TextButton(
          onPressed: chat.loadMoreSessions,
          child: Text(tr(context, '加载更多会话', 'Load more sessions')),
        ),
      );
    }
    return result;
  }

  Widget _group({
    required Key key,
    required bool closed,
    required Widget child,
  }) => TweenAnimationBuilder<double>(
    key: key,
    tween: Tween(end: closed ? 0 : 1),
    duration: motionTime(context, closed ? 275 : 345),
    curve: closed ? Curves.easeInOutCubic : ocEase,
    builder: (_, t, body) => t == 0
        ? const SizedBox.shrink()
        : ClipRect(
            child: Align(
              heightFactor: t,
              alignment: Alignment.topCenter,
              child: IgnorePointer(
                ignoring: closed,
                child: Opacity(
                  opacity: Curves.easeOut.transform(t),
                  child: Transform.translate(
                    offset: Offset(0, -8 * (1 - t)),
                    child: body,
                  ),
                ),
              ),
            ),
          ),
    child: MotionSize(
      duration: motionTime(context),
      curve: ocEase,
      alignment: Alignment.topCenter,
      child: child,
    ),
  );

  Widget _chip(
    String icon,
    String label,
    VoidCallback tap, {
    bool text = false,
  }) => Material(
    color: icon == 'add'
        ? oc(context).primary.withValues(alpha: .14)
        : oc(context).fg.withValues(alpha: .05),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(7),
      side: icon == 'add'
          ? BorderSide(color: oc(context).primary.withValues(alpha: .2))
          : BorderSide.none,
    ),
    child: InkWell(
      onTap: tap,
      borderRadius: BorderRadius.circular(9),
      child: Semantics(
        button: true,
        label: text ? null : label,
        child: Container(
          height: 36,
          padding: EdgeInsets.symmetric(horizontal: text ? 9.5 : 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              OcIcon(
                icon,
                size: 16,
                color: icon == 'add' ? oc(context).primary : oc(context).fg,
              ),
              if (text) ...[
                const SizedBox(width: 5),
                Text(
                  label,
                  style: TextStyle(
                    color: oc(context).primary,
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
  Widget _menu(bool display) {
    final p = oc(context);
    PopupMenuItem<String> item(String id, String icon, String title) =>
        PopupMenuItem(
          value: id,
          child: Row(
            children: [
              OcIcon(icon, size: 17),
              const SizedBox(width: 8),
              Text(title),
            ],
          ),
        );
    return PopupMenuButton<String>(
      onSelected: (value) {
        if (value == 'group' || value == 'recent') {
          setState(() => _grouped = value == 'group');
          unawaited(prefs.setBool('$prefix.grouped', _grouped));
        }
        if (value == 'sort') {
          setState(() => _alphabetical = !_alphabetical);
          unawaited(prefs.setBool('$prefix.sort', _alphabetical));
        }
        if (value == 'archive') setState(() => _archive = !_archive);
        if (value == 'refresh') unawaited(chat.refresh());
        if (value == 'usage') _usage();
      },
      itemBuilder: (context) => display
          ? [
              item(
                'group',
                _grouped ? 'check' : 'folder',
                tr(context, '按项目分组', 'Group by project'),
              ),
              item(
                'recent',
                !_grouped ? 'check' : 'time',
                tr(context, '最近会话', 'Recent sessions'),
              ),
              item(
                'sort',
                _alphabetical ? 'check' : 'arrow-up-down',
                tr(context, '按名称排序', 'Sort by name'),
              ),
            ]
          : [
              item(
                'archive',
                'archive',
                _archive
                    ? tr(context, '返回会话', 'Back to sessions')
                    : tr(context, '归档', 'Archive'),
              ),
              item('usage', 'bar-chart', tr(context, '使用统计', 'Usage stats')),
              item('refresh', 'restart', tr(context, '刷新', 'Refresh')),
            ],
      child: Container(
        height: 36,
        width: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: p.fg.withValues(alpha: .05),
          borderRadius: BorderRadius.circular(7),
        ),
        child: OcIcon(display ? 'list-settings' : 'more', size: 16),
      ),
    );
  }

  void _usage() {
    final stats = <String, int>{};
    for (final row in chat.messages) {
      final info = row['info'];
      if (info?['role'] != 'assistant') continue;
      final key = info['modelID']?.toString() ?? chat.modelId;
      final t = info['tokens'];
      final count =
          t?['total'] ??
          [
            t?['input'],
            t?['output'],
            t?['reasoning'],
          ].whereType<num>().fold<num>(0, (a, b) => a + b);
      stats.update(
        key,
        (n) => n + (count as num).toInt(),
        ifAbsent: () => (count as num).toInt(),
      );
    }
    panel<void>(
      context,
      SheetFrame(
        title: tr(context, '当前会话使用统计', 'Current session usage'),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (stats.isEmpty) Text(tr(context, '暂无数据', 'No usage data')),
            for (final row in stats.entries)
              ListTile(
                title: Text(row.key),
                subtitle: Text('${row.value} tokens'),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: chat,
    builder: (context, _) {
      final p = oc(context);
      final empty = chat.projects.isEmpty && chat.sessions.isEmpty;
      return Material(
        color: p.bg,
        child: SafeArea(
          child: Column(
            children: [
              SizedBox(
                height: 56,
                child: LayoutBuilder(
                  builder: (context, box) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(
                      spacing: 8,
                      children: [
                        if (!widget.docked)
                          OcButton(
                            'close',
                            tr(context, '关闭', 'Close'),
                            widget.onClose,
                            color: p.muted,
                          )
                        else
                          _chip(
                            'search',
                            tr(context, '搜索会话', 'Search sessions'),
                            () => setState(() {
                              _searchOpen = !_searchOpen;
                              if (!_searchOpen) _search.clear();
                            }),
                          ),
                        const Spacer(),
                        _chip(
                          'folder-add',
                          tr(context, '添加项目', 'Add project'),
                          _project,
                        ),
                        if (!empty) _menu(true),
                        _menu(false),
                        _chip(
                          'add',
                          tr(context, '新会话', 'New chat'),
                          _draft,
                          text:
                              box.maxWidth > 300 &&
                              MediaQuery.textScalerOf(context).scale(15) < 20,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (_archive)
                ListTile(
                  title: Text(tr(context, '归档', 'Archive')),
                  trailing: OcButton(
                    'close',
                    tr(context, '返回', 'Back'),
                    () => setState(() => _archive = false),
                  ),
                ),
              if (!empty && (!widget.docked || _searchOpen))
                Container(
                  margin: const EdgeInsets.symmetric(horizontal: 8),
                  padding: const EdgeInsets.only(top: 8, bottom: 4),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: p.fg.withValues(alpha: .035)),
                    ),
                  ),
                  child: Row(
                    children: [
                      const SizedBox(width: 10),
                      OcIcon('search', size: 14, color: p.muted),
                      const SizedBox(width: 8),
                      Expanded(
                        child: SizedBox(
                          height: 36,
                          child: Center(
                            child: TextField(
                              controller: _search,
                              onChanged: (_) => setState(_searchFolds.clear),
                              style: const TextStyle(fontSize: 16),
                              textAlignVertical: TextAlignVertical.center,
                              decoration: InputDecoration(
                                isDense: true,
                                filled: false,
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                contentPadding: EdgeInsets.zero,
                                hintText: tr(
                                  context,
                                  '搜索会话',
                                  'Search sessions',
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (_search.text.isNotEmpty)
                        OcButton(
                          'close',
                          tr(context, '清除', 'Clear'),
                          () => setState(_search.clear),
                          size: 36,
                          iconSize: 16,
                        ),
                    ],
                  ),
                ),
              Expanded(
                child: empty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            OcIcon('folder', size: 32, color: p.muted),
                            const SizedBox(height: 12),
                            Text(
                              tr(context, '暂无项目', 'No projects yet'),
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              tr(
                                context,
                                '添加项目以开始与代码对话。',
                                'Add a project to chat with your code.',
                              ),
                              style: TextStyle(color: p.muted),
                            ),
                            const SizedBox(height: 18),
                            OutlinedButton.icon(
                              onPressed: _project,
                              icon: const OcIcon('folder-add', size: 16),
                              label: Text(tr(context, '添加项目', 'Add project')),
                            ),
                          ],
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: chat.refresh,
                        child: ListView(
                          padding: const EdgeInsets.only(bottom: 12),
                          physics: const AlwaysScrollableScrollPhysics(),
                          children: _list(),
                        ),
                      ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: TextButton.icon(
                        style: TextButton.styleFrom(
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          fixedSize: const Size.fromHeight(36),
                          minimumSize: Size.zero,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        onPressed: widget.onMachines,
                        icon: const OcIcon('machine', size: 18),
                        label: Text(
                          widget.machine.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 16),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Material(
                      color: p.primary.withValues(alpha: .14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9),
                        side: BorderSide(
                          color: p.primary.withValues(alpha: .2),
                        ),
                      ),
                      child: SizedBox(
                        height: 36,
                        child: OcButton(
                          'settings-3',
                          tr(context, '设置', 'Settings'),
                          widget.onSettings,
                          color: p.primary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _DirectoryPicker extends StatefulWidget {
  const _DirectoryPicker(this.chat);
  final ChatState chat;
  @override
  State<_DirectoryPicker> createState() => _DirectoryPickerState();
}

class _DirectoryPickerState extends State<_DirectoryPicker> {
  late final _path = TextEditingController(text: widget.chat.directory);
  String? _loaded;
  List<dynamic> _dirs = [];
  bool busy = false, failed = false;
  @override
  void initState() {
    super.initState();
    _read(_path.text);
  }

  @override
  void dispose() {
    _path.dispose();
    super.dispose();
  }

  Future<void> _read(String path) async {
    if (busy) return;
    _path.text = path;
    setState(() {
      busy = true;
      failed = false;
      _loaded = null;
    });
    try {
      final result = await widget.chat.api.get(
        '/api/fs/list',
        query: {'path': path, 'respectGitignore': 'false'},
      );
      if (!mounted) return;
      _dirs = (result['entries'] as List)
          .where((e) => e['isDirectory'] == true)
          .toList();
      _loaded = result['path'] ?? path;
      _path.text = _loaded!;
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _add() async {
    final directory = _loaded;
    if (directory == null || directory.isEmpty || busy) return;
    setState(() => busy = true);
    try {
      if (!widget.chat.projects.any((p) => p['path'] == directory)) {
        await widget.chat.api.post(
          '/api/openchamber/node/projects/register',
          body: {'directory': directory},
        );
        await widget.chat.refresh();
      }
      if (mounted) Navigator.pop(context, directory);
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          failed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final path = _path.text.replaceAll('\\', '/');
    final index = path.lastIndexOf('/');
    final up = index <= 0
        ? '/'
        : path.substring(0, index + (index == 2 && path[1] == ':' ? 1 : 0));
    return SheetFrame(
      title: tr(context, '添加项目', 'Add project'),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              OcButton(
                'arrow-up',
                tr(context, '上一级', 'Parent'),
                () => _read(up),
              ),
              Expanded(
                child: TextField(
                  controller: _path,
                  onSubmitted: _read,
                  onChanged: (_) => setState(() => _loaded = null),
                  autocorrect: false,
                ),
              ),
              OcButton(
                'arrow-right',
                tr(context, '打开', 'Open'),
                () => _read(_path.text),
              ),
            ],
          ),
          if (busy) const LinearProgressIndicator(),
          if (failed)
            Text(
              tr(
                context,
                '无法打开或添加此目录。',
                'Could not open or add the directory.',
              ),
              style: TextStyle(color: oc(context).error),
            ),
          SizedBox(
            height: MediaQuery.sizeOf(context).height * .38,
            child: ListView.builder(
              itemCount: _dirs.length,
              itemBuilder: (context, i) {
                final row = _dirs[i];
                return ListTile(
                  leading: const OcIcon('folder'),
                  title: Text(row['name']),
                  onTap: () => _read(row['path'] ?? '$path/${row['name']}'),
                );
              },
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              onPressed: _loaded == null || busy ? null : _add,
              child: Text(tr(context, '添加项目', 'Add project')),
            ),
          ),
        ],
      ),
    );
  }
}
