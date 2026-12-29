import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:xterm/xterm.dart' as xt;

import 'api.dart';
import 'back_navigation.dart';
import 'code_view.dart';
import 'design.dart';

part 'workspace/status.dart';
part 'workspace/pages.dart';
part 'workspace/files.dart';
part 'workspace/changes.dart';
part 'workspace/notes.dart';
part 'workspace/terminal.dart';
part 'workspace/preview.dart';

enum _WorkspaceTab {
  status('工作状态', 'Work status', 'list-indefinite'),
  pages('共享页面', 'Shared pages', 'pages'),
  changes('Git', 'Git', 'git-branch'),
  files('文件', 'Files', 'file-text'),
  terminal('终端', 'Terminal', 'terminal'),
  preview('浏览器', 'Browser', 'global'),
  notes('项目知识', 'Project knowledge', 'sticky-note');

  const _WorkspaceTab(this.zh, this.en, this.icon);
  final String zh, en, icon;
}

class _WorkspacePreferences {
  final tabs = [..._WorkspaceTab.values];
  final statusHidden = <String>{};
  final statusExpanded = <String>{};
  _WorkspaceTab active = _WorkspaceTab.status;
}

final _workspacePrefs = Expando<_WorkspacePreferences>();

class WorkspacePage extends StatefulWidget {
  const WorkspacePage({
    super.key,
    required this.api,
    required this.directory,
    required this.sessionId,
    required this.onClose,
  });

  final OcApi api;
  final String directory;
  final String? sessionId;
  final VoidCallback onClose;

  @override
  State<WorkspacePage> createState() => _WorkspacePageState();
}

class _WorkspacePageState extends State<WorkspacePage> {
  late _WorkspacePreferences _preferences = _settingsFor(widget.api);
  late _WorkspaceTab _active = _preferences.active;
  late final _visited = <_WorkspaceTab>{_active};
  List<_WorkspaceTab> get _tabs => _preferences.tabs;
  var _status = GlobalKey<_WorkStatusState>();
  var _files = GlobalKey<_WorkFilesState>();
  var _changes = GlobalKey<_WorkChangesState>();
  var _notes = GlobalKey<_WorkNotesState>();
  final _strip = ScrollController();
  final _tabKeys = {for (final tab in _WorkspaceTab.values) tab: GlobalKey()};
  int _scope = 0;

  _WorkspacePreferences _settingsFor(OcApi api) =>
      _workspacePrefs[api] ??= _WorkspacePreferences();

  @override
  void initState() {
    super.initState();
    if (_active != _WorkspaceTab.status) _reveal(_active);
  }

  @override
  void didUpdateWidget(covariant WorkspacePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.api != widget.api ||
        oldWidget.directory != widget.directory) {
      if (oldWidget.api != widget.api) {
        _preferences = _settingsFor(widget.api);
        _active = _preferences.active;
        _reveal(_active);
      }
      _scope++;
      _status = GlobalKey<_WorkStatusState>();
      _files = GlobalKey<_WorkFilesState>();
      _changes = GlobalKey<_WorkChangesState>();
      _notes = GlobalKey<_WorkNotesState>();
      _visited
        ..clear()
        ..add(_active);
    }
  }

  @override
  void dispose() {
    _strip.dispose();
    super.dispose();
  }

  void _select(_WorkspaceTab tab) {
    if (_active != tab) FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _active = tab;
      _preferences.active = tab;
      _visited.add(tab);
    });
    _reveal(tab);
  }

  void _reveal(_WorkspaceTab tab) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _tabKeys[tab]?.currentContext;
      if (mounted && tab == _active && target != null) {
        Scrollable.ensureVisible(
          target,
          duration: motionTime(context, 180),
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
      }
    });
  }

  void _back() {
    final handled = switch (_active) {
      _WorkspaceTab.files => _files.currentState?.back(),
      _WorkspaceTab.changes => _changes.currentState?.back(),
      _WorkspaceTab.notes => _notes.currentState?.back(),
      _ => false,
    };
    if (handled != true) widget.onClose();
  }

  Widget _body(_WorkspaceTab tab) {
    final api = widget.api;
    final dir = widget.directory;
    final session = widget.sessionId;
    final visible = _active == tab;
    return switch (tab) {
      _WorkspaceTab.status => _WorkStatus(
        key: _status,
        api: api,
        directory: dir,
        sessionId: session,
        visible: visible,
        hidden: _preferences.statusHidden,
        expanded: _preferences.statusExpanded,
        openGit: () => _select(_WorkspaceTab.changes),
      ),
      _WorkspaceTab.pages => _WorkPages(api: api),
      _WorkspaceTab.changes => _WorkChanges(
        key: _changes,
        api: api,
        directory: dir,
        sessionId: session,
        visible: visible,
      ),
      _WorkspaceTab.files => _WorkFiles(key: _files, api: api, directory: dir),
      _WorkspaceTab.terminal => _WorkTerminal(
        api: api,
        directory: dir,
        visible: visible,
      ),
      _WorkspaceTab.preview => _WorkPreview(api: api, directory: dir),
      _WorkspaceTab.notes => _WorkNotes(key: _notes, api: api, directory: dir),
    };
  }

  @override
  Widget build(BuildContext context) {
    final c = oc(context);
    final docked = ModalRoute.isFirstOf(context) == true;
    return PopScope<Object?>(
      canPop: !docked,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && docked) _back();
      },
      child: Material(
        color: c.bg,
        child: SafeArea(
          child: Column(
            children: [
              SizedBox(
                height: 56,
                child: Row(
                  children: [
                    const SizedBox(width: 10),
                    Expanded(
                      child: Container(
                        height: 36,
                        decoration: BoxDecoration(
                          color: c.fg.withValues(alpha: .025),
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: ReorderableListView.builder(
                          scrollController: _strip,
                          buildDefaultDragHandles: false,
                          padding: EdgeInsets.zero,
                          scrollDirection: Axis.horizontal,
                          itemCount: _tabs.length,
                          onReorder: (from, to) => setState(() {
                            if (to > from) to--;
                            _tabs.insert(to, _tabs.removeAt(from));
                          }),
                          itemBuilder: (_, index) {
                            final tab = _tabs[index];
                            final selected = tab == _active;
                            final label = tr(context, tab.zh, tab.en);
                            return ReorderableDelayedDragStartListener(
                              key: ValueKey(tab),
                              index: index,
                              child: Padding(
                                padding: const EdgeInsets.only(right: 2),
                                child: Semantics(
                                  key: _tabKeys[tab],
                                  label: label,
                                  selected: selected,
                                  button: true,
                                  child: AnimatedContainer(
                                    duration: motionTime(context),
                                    curve: ocEase,
                                    decoration: BoxDecoration(
                                      color: selected
                                          ? c.fg.withValues(alpha: .035)
                                          : null,
                                      border: selected
                                          ? Border.all(
                                              color: c.fg.withValues(
                                                alpha: .08,
                                              ),
                                            )
                                          : null,
                                      borderRadius: BorderRadius.circular(7),
                                    ),
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(7),
                                      onTap: () => _select(tab),
                                      child: AnimatedPadding(
                                        duration: motionTime(context),
                                        curve: ocEase,
                                        padding: EdgeInsets.symmetric(
                                          horizontal: selected ? 8 : 11,
                                        ),
                                        child: Row(
                                          children: [
                                            TweenAnimationBuilder<double>(
                                              tween: Tween(
                                                end: selected ? 1 : 0,
                                              ),
                                              duration: motionTime(
                                                context,
                                                310,
                                              ),
                                              builder: (_, t, icon) =>
                                                  Transform.rotate(
                                                    angle: -.9 * t * (1 - t),
                                                    child: Transform.scale(
                                                      scale:
                                                          1 + .76 * t * (1 - t),
                                                      child: icon,
                                                    ),
                                                  ),
                                              child: OcIcon(
                                                tab.icon,
                                                size: 14,
                                                color: selected
                                                    ? c.fg
                                                    : c.muted,
                                              ),
                                            ),
                                            MotionFold(
                                              selected,
                                              Padding(
                                                padding: const EdgeInsets.only(
                                                  left: 6,
                                                ),
                                                child: Text(
                                                  label,
                                                  style: _workText(
                                                    context,
                                                    weight: FontWeight.w500,
                                                  ),
                                                ),
                                              ),
                                              horizontal: true,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (_active == _WorkspaceTab.status) ...[
                      _WorkButton(
                        'list-settings',
                        tr(context, '面板区块', 'Panel sections'),
                        () {
                          _status.currentState?.showSections();
                        },
                      ),
                      const SizedBox(width: 8),
                    ],
                    _WorkButton(
                      'close',
                      tr(context, '关闭', 'Close'),
                      widget.onClose,
                    ),
                    const SizedBox(width: 8),
                  ],
                ),
              ),
              Expanded(
                child: MotionEnter(
                  _active,
                  IndexedStack(
                    key: ValueKey(_scope),
                    index: _active.index,
                    children: [
                      for (final tab in _WorkspaceTab.values)
                        if (_visited.contains(tab))
                          TickerMode(
                            enabled: tab == _active,
                            child: FocusScope(
                              canRequestFocus: tab == _active,
                              child: _body(tab),
                            ),
                          )
                        else
                          const SizedBox.shrink(),
                    ],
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

typedef _Row = Map<String, dynamic>;
final _workspaceRandom = Random.secure();

_Row _map(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : {};
List<_Row> _rows(dynamic value) =>
    value is List ? value.whereType<Map>().map(_map).toList() : [];
String _text(dynamic value) => value is String ? value : '';
num _num(dynamic value) => value is num ? value : 0;
String _normalize(String path) =>
    path.trim().replaceAll('\\', '/').replaceFirst(RegExp(r'(?<=.)/+$'), '');
String _name(String path) => _normalize(path).split('/').last;
String _projectId(String path) {
  final normalized = path
      .replaceAll('\\', '/')
      .replaceFirst(RegExp(r'/+$'), '')
      .trim();
  return 'path_${base64Url.encode(utf8.encode(normalized)).replaceAll('=', '')}';
}

String _errorText(Object error) =>
    error.toString().replaceFirst(RegExp(r'^(Exception|Bad state):\s*'), '');

TextStyle _workText(
  BuildContext context, {
  double size = 14,
  Color? color,
  FontWeight? weight,
  bool mono = false,
}) => TextStyle(
  fontSize: size,
  color: color ?? oc(context).fg,
  fontWeight: weight,
  fontFamily: mono ? 'monospace' : null,
);

class _WorkButton extends StatelessWidget {
  const _WorkButton(
    this.icon,
    this.label,
    this.onTap, {
    this.size = 40,
    this.glyph = 20,
    this.color,
  });
  final String icon, label;
  final VoidCallback? onTap;
  final double size, glyph;
  final Color? color;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    child: Semantics(
      label: label,
      button: true,
      child: InkWell(
        excludeFromSemantics: true,
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: MotionPress(
          enabled: onTap != null,
          child: SizedBox.square(
            dimension: size,
            child: Center(
              child: OcIcon(
                icon,
                size: glyph,
                color:
                    color ??
                    (onTap == null
                        ? oc(context).muted.withValues(alpha: .45)
                        : oc(context).muted),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Widget _workMessage(
  BuildContext context,
  String message, {
  bool error = false,
  VoidCallback? retry,
  bool centered = true,
}) => Align(
  alignment: centered ? Alignment.center : Alignment.topCenter,
  child: Padding(
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          message,
          textAlign: TextAlign.center,
          style: _workText(
            context,
            color: error ? oc(context).error : oc(context).muted,
          ),
        ),
        if (retry != null)
          TextButton(onPressed: retry, child: Text(tr(context, '重试', 'Retry'))),
      ],
    ),
  ),
);

Widget _workLoading(BuildContext context) => Center(
  child: SizedBox.square(
    dimension: 20,
    child: CircularProgressIndicator(strokeWidth: 2, color: oc(context).muted),
  ),
);

Widget _detailHeader(
  BuildContext context,
  String title,
  VoidCallback onBack, {
  List<Widget> trailing = const [],
}) => Container(
  height: 56,
  decoration: BoxDecoration(
    border: Border(bottom: BorderSide(color: oc(context).edge)),
  ),
  child: Row(
    children: [
      _WorkButton('arrow-left', tr(context, '返回', 'Back'), onBack),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _workText(context, weight: FontWeight.w500),
        ),
      ),
      ...trailing,
      const SizedBox(width: 6),
    ],
  ),
);

Future<bool> _confirmWork(
  BuildContext context,
  String label,
  String message,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(label),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr(context, '取消', 'Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(label),
          ),
        ],
      ),
    ) ??
    false;

void _workToast(BuildContext context, String message) {
  ScaffoldMessenger.maybeOf(
    context,
  )?.showSnackBar(SnackBar(content: Text(message)));
}
