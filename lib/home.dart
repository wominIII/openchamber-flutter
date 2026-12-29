import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'back_navigation.dart';
import 'chat_state.dart';
import 'connection.dart';
import 'conversation.dart';
import 'design.dart';
import 'sessions.dart';
import 'settings.dart';
import 'workspace.dart';

class MobileHome extends StatefulWidget {
  const MobileHome({
    super.key,
    required this.chat,
    required this.machine,
    required this.onMachines,
    required this.themeMode,
    required this.locale,
    required this.onPreferences,
  });
  final ChatState chat;
  final Machine machine;
  final VoidCallback onMachines;
  final ThemeMode themeMode;
  final String locale;
  final void Function(ThemeMode, String) onPreferences;
  @override
  State<MobileHome> createState() => _MobileHomeState();
}

class _MobileHomeState extends State<MobileHome> {
  bool? sidebar;
  bool workspace = false;
  Offset? start;
  ChatState get chat => widget.chat;
  bool get tablet => MediaQuery.sizeOf(context).shortestSide >= 600;
  bool get canDock => tablet && MediaQuery.sizeOf(context).width >= 900;
  bool get dual => MediaQuery.sizeOf(context).width >= 1000;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    sidebar = tablet ? (sidebar ?? canDock) : null;
    if (!canDock) workspace = false;
  }

  void _show(bool left, WidgetBuilder builder) {
    FocusManager.instance.primaryFocus?.unfocus();
    Navigator.of(context).push(
      PanelRoute(
        fromLeft: left,
        transitionDuration: motionTime(context, 385),
        reverseTransitionDuration: motionTime(context, 305),
        pageBuilder: (context, _, _) =>
            Material(color: oc(context).bg, child: builder(context)),
      ),
    );
  }

  Widget _sessions(BuildContext context, {bool docked = false}) => SessionsPage(
    chat: chat,
    machine: widget.machine,
    docked: docked,
    onClose: () {
      if (!docked) Navigator.pop(context);
    },
    onMachines: () {
      if (!docked) Navigator.pop(context);
      widget.onMachines();
    },
    onSettings: () => _show(
      false,
      (_) => SettingsPage(
        chat: chat,
        machine: widget.machine,
        themeMode: widget.themeMode,
        locale: widget.locale,
        onPreferences: widget.onPreferences,
        onMachines: () {
          if (!docked) Navigator.pop(context);
          widget.onMachines();
        },
        onSelect: () {
          if (!docked) Navigator.pop(context);
        },
      ),
    ),
  );
  Widget _workspace(BuildContext context, {bool docked = false}) =>
      ListenableBuilder(
        listenable: chat,
        builder: (context, _) => WorkspacePage(
          api: chat.api,
          directory: chat.directory,
          sessionId: chat.sessionId,
          onClose: () {
            if (docked) {
              setState(() => workspace = false);
            } else {
              Navigator.pop(context);
            }
          },
        ),
      );
  void _left() {
    if (tablet) {
      setState(() {
        sidebar = sidebar != true;
        if (!dual && sidebar == true) workspace = false;
      });
    } else {
      _show(true, _sessions);
    }
  }

  void _right() {
    if (canDock) {
      setState(() => workspace = !workspace);
    } else {
      _show(false, _workspace);
    }
  }

  @override
  Widget build(BuildContext context) {
    final left = sidebar == true && (dual || !workspace);
    final width = MediaQuery.sizeOf(context).width;
    return Scaffold(
      body: Row(
        children: [
          if (tablet)
            _Dock(
              width: 320,
              visible: left,
              left: true,
              child: _sessions(context, docked: true),
            ),
          Expanded(
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: (event) {
                start = event.position;
              },
              onPointerCancel: (_) => start = null,
              onPointerUp: (event) {
                final from = start;
                start = null;
                if (from == null || tablet) return;
                final delta = event.position - from;
                if (delta.dx.abs() < 48 ||
                    delta.dx.abs() < delta.dy.abs() * 1.25) {
                  return;
                }
                if (from.dx <= 26 && delta.dx > 0) _left();
                if (from.dx >= width - 26 && delta.dx < 0) _right();
              },
              child: SafeArea(
                child: Column(
                  children: [
                    _Header(chat: chat, onLeft: _left, onRight: _right),
                    Expanded(child: Conversation(chat: chat)),
                  ],
                ),
              ),
            ),
          ),
          if (canDock)
            _Dock(
              width: 380,
              visible: workspace,
              left: false,
              child: _workspace(context, docked: true),
            ),
        ],
      ),
    );
  }
}

class _Dock extends StatelessWidget {
  const _Dock({
    required this.width,
    required this.visible,
    required this.left,
    required this.child,
  });
  final double width;
  final bool visible, left;
  final Widget child;
  @override
  Widget build(BuildContext context) => MotionSize(
    duration: const Duration(milliseconds: 320),
    curve: slideCurve,
    alignment: left ? Alignment.centerRight : Alignment.centerLeft,
    child: visible
        ? Container(
            width: width,
            decoration: BoxDecoration(
              border: BorderDirectional(
                end: left
                    ? BorderSide(color: oc(context).edge)
                    : BorderSide.none,
                start: left
                    ? BorderSide.none
                    : BorderSide(color: oc(context).edge),
              ),
            ),
            child: child,
          )
        : const SizedBox.shrink(),
  );
}

class _Header extends StatefulWidget {
  const _Header({
    required this.chat,
    required this.onLeft,
    required this.onRight,
  });
  final ChatState chat;
  final VoidCallback onLeft, onRight;
  @override
  State<_Header> createState() => _HeaderState();
}

class _HeaderState extends State<_Header> {
  ChatState get chat => widget.chat;
  bool hasChanges = false, menu = false, wasBusy = false;
  String? directory;
  @override
  void initState() {
    super.initState();
    chat.addListener(_check);
    _check();
  }

  @override
  void dispose() {
    chat.removeListener(_check);
    super.dispose();
  }

  void _check() {
    final path = chat.directory;
    final check = directory != path || wasBusy && !chat.busy;
    wasBusy = chat.busy;
    if (!check) return;
    directory = path;
    if (path.isEmpty) return;
    unawaited(_gitStatus(path));
  }

  Future<void> _gitStatus(String path) async {
    bool changed = false;
    try {
      final status = await chat.api.get(
        '/api/git/status',
        query: {'directory': path},
      );
      changed =
          status is Map &&
          status['files'] is List &&
          status['files'].isNotEmpty;
    } catch (_) {
      /* Not a Git worktree. */
    }
    if (mounted && directory == path) setState(() => hasChanges = changed);
  }

  (int, int) _usage() {
    final model = chat.models
        .where(
          (m) => m['id'] == chat.modelId && m['providerId'] == chat.providerId,
        )
        .firstOrNull;
    final limit = model?['limit']?['context'];
    final info = chat.messages.reversed
        .map((m) => m['info'])
        .whereType<Map>()
        .where((m) => m['role'] == 'assistant' && m['tokens'] is Map)
        .firstOrNull;
    final tokens = info?['tokens'];
    final total =
        tokens?['total'] ??
        [
          tokens?['input'],
          tokens?['output'],
          tokens?['reasoning'],
          tokens?['cache']?['read'],
          tokens?['cache']?['write'],
        ].whereType<num>().fold<num>(0, (a, b) => a + b);
    return (total is num ? total.toInt() : 0, limit is num ? limit.toInt() : 0);
  }

  Future<void> _popup(bool sessions) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final anchor = context.findRenderObject() as RenderBox;
    final pos = anchor.localToGlobal(Offset.zero);
    final width = math.min(anchor.size.width - 24, 380.0);
    if (sessions) setState(() => menu = true);
    final result = await showGeneralDialog<Map<String, dynamic>>(
      context: context,
      barrierLabel: tr(context, '关闭', 'Close'),
      barrierDismissible: true,
      barrierColor: Colors.transparent,
      transitionDuration: motionTime(context, 255),
      transitionBuilder: (context, animation, _, child) {
        final curve = animation.drive(
          CurveTween(curve: const Cubic(.32, .72, 0, 1)),
        );
        return FadeTransition(
          opacity: curve,
          child: ScaleTransition(
            scale: animation
                .drive(CurveTween(curve: Curves.easeOutBack))
                .drive(Tween(begin: .88, end: 1.0)),
            alignment: sessions
                ? const Alignment(-.5, -.85)
                : const Alignment(.76, -.85),
            child: child,
          ),
        );
      },
      pageBuilder: (context, _, _) {
        final p = oc(context);
        final list = chat.sessions
            .where((s) => s['time']?['archived'] == null)
            .take(30)
            .toList();
        final (used, limit) = _usage();
        return Stack(
          children: [
            Positioned(
              top: pos.dy + 64,
              left: pos.dx + 12,
              width: width,
              child: Material(
                color: p.elevated,
                elevation: 3,
                shadowColor: Colors.black26,
                shape: RoundedRectangleBorder(
                  side: BorderSide(color: p.edge),
                  borderRadius: BorderRadius.circular(20),
                ),
                clipBehavior: Clip.antiAlias,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * .72,
                  ),
                  child: ListView(
                    padding: const EdgeInsets.all(8),
                    shrinkWrap: true,
                    children: [
                      if (sessions) ...[
                        if (list.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 24),
                            child: Text(
                              tr(context, '暂无会话', 'No sessions yet'),
                              textAlign: TextAlign.center,
                              style: TextStyle(color: p.muted),
                            ),
                          ),
                        for (final row in list)
                          ListTile(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            dense: true,
                            selected: row['id'] == chat.sessionId,
                            selectedTileColor: p.hover,
                            title: Text(
                              row['title'] ?? '',
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                            ),
                            subtitle: Text(
                              directoryName(row['directory'] ?? ''),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () => Navigator.pop(context, row),
                          ),
                      ] else ...[
                        ListTile(
                          title: Text(tr(context, '上下文', 'Context')),
                          trailing: Text('$used / ${limit == 0 ? '—' : limit}'),
                        ),
                        if (limit > 0)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: LinearProgressIndicator(
                              value: (used / limit).clamp(0.0, 1.0),
                              color: p.success,
                              backgroundColor: p.edge,
                            ),
                          ),
                        ListTile(
                          title: Text(tr(context, '模型', 'Model')),
                          subtitle: Text(
                            [
                              chat.providerId,
                              chat.modelId,
                              chat.variant,
                            ].where((s) => s.isNotEmpty).join(' · '),
                          ),
                        ),
                        ListTile(
                          title: Text(tr(context, '工作目录', 'Working directory')),
                          subtitle: SelectableText(chat.directory),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
    if (!mounted) return;
    if (sessions) setState(() => menu = false);
    if (result != null) {
      unawaited(
        chat.selectSession(result['id'], result['directory'] ?? chat.directory),
      );
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: chat,
    builder: (context, _) {
      final p = oc(context);
      final (used, limit) = _usage();
      final fill = limit > 0 ? (used / limit).clamp(0.0, 1.0) : 0.0;
      return SizedBox(
        height: 56,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            spacing: 4,
            children: [
              OcButton(
                'list-unordered',
                tr(context, '打开会话', 'Open sessions'),
                widget.onLeft,
                color: p.muted,
              ),
              Expanded(
                child: InkWell(
                  onTap: () => _popup(true),
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: MotionLabel(
                            chat.sessionId,
                            Text(
                              chat.sessionId == null
                                  ? tr(context, '新会话', 'New chat')
                                  : chat.title,
                              style: const TextStyle(
                                fontSize: 16,
                                height: 23 / 16,
                                fontWeight: FontWeight.w500,
                              ),
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        AnimatedRotation(
                          turns: menu ? .5 : 0,
                          duration: const Duration(milliseconds: 150),
                          child: OcIcon(
                            'arrow-down-s',
                            size: 16,
                            color: p.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Semantics(
                button: true,
                label: tr(context, '会话信息', 'Session information'),
                child: InkWell(
                  onTap: () => _popup(false),
                  borderRadius: BorderRadius.circular(20),
                  child: SizedBox.square(
                    dimension: 40,
                    child: Center(
                      child: SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(
                          value: fill,
                          strokeWidth: 3,
                          strokeAlign: -1,
                          color: fill >= .9
                              ? p.error
                              : fill >= .75
                              ? p.warning
                              : p.success,
                          backgroundColor: p.muted.withValues(alpha: .32),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Stack(
                children: [
                  OcButton(
                    'pencil-ruler-2',
                    tr(context, '打开工作区面板', 'Open workspace'),
                    widget.onRight,
                    color: p.muted,
                  ),
                  if (hasChanges)
                    Positioned(
                      right: 6,
                      top: 6,
                      child: IgnorePointer(
                        child: CircleAvatar(
                          backgroundColor: p.bg,
                          radius: 5,
                          child: CircleAvatar(
                            backgroundColor: p.warning,
                            radius: 3,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}
