import 'package:flutter/material.dart';
import 'back_navigation.dart';
import 'chat_state.dart';
import 'connection.dart';
import 'design.dart';
import 'task_capsule.dart';

typedef _Page = (String, String, String, String);
typedef _Setting = (String, String, String);

const _groups = <(String, String, List<_Page>)>[
  (
    'OpenChamber',
    'OpenChamber',
    [
      ('general', 'settings-3', '通用', 'General'),
      ('appearance', 'palette', '外观', 'Appearance'),
      ('chat', 'chat-ai-3', '聊天', 'Chat'),
      ('notifications', 'notification-3', '通知', 'Notifications'),
      ('sessions', 'chat-history', '会话', 'Sessions'),
      ('routing', 'signpost', '路由', 'Routing'),
      ('voice', 'mic', '语音', 'Voice'),
      ('integrations', 'plug', '集成', 'Integrations'),
      ('extensions', 'puzzle', '扩展', 'Extensions'),
      ('usage', 'bar-chart-2', '用量', 'Usage'),
      ('about', 'information', '关于', 'About'),
    ],
  ),
  (
    '工作区',
    'Workspace',
    [
      ('projects', 'folders', '项目', 'Projects'),
      ('machines', 'machine', '机器', 'Machines'),
      ('git', 'git-branch', 'Git', 'Git'),
    ],
  ),
  (
    'OpenCode',
    'OpenCode',
    [
      ('providers', 'cloud', '提供商', 'Providers'),
      ('web', 'global', '网络搜索', 'Web search'),
      ('agents', 'ai-agent', '智能体', 'Agents'),
      ('behavior', 'brain', '行为', 'Behavior'),
      ('commands', 'slash-commands-2', '命令', 'Commands'),
      ('mcp', 'node-tree', 'MCP', 'MCP'),
      ('plugins', 'plug-2', '插件', 'Plugins'),
    ],
  ),
  (
    '资源库',
    'Library',
    [
      ('prompts', 'ai-generate-2', '魔法提示词', 'Magic prompts'),
      ('snippets', 'chat-thread', '代码片段', 'Snippets'),
      ('skills', 'book-open', '技能', 'Skills'),
      ('catalog', 'book', '技能目录', 'Skills catalog'),
    ],
  ),
];
const _settings = <String, List<_Setting>>{
  'general': [
    ('workStatusPanelEnabled', '工作状态面板', 'Work status panel'),
    ('showDeletionDialog', '删除前确认', 'Confirm before deleting'),
  ],
  'chat': [
    ('showReasoningTraces', '显示推理过程', 'Show reasoning traces'),
    ('collapsibleThinkingBlocks', '折叠思考内容', 'Collapsible thinking blocks'),
    ('inputSpellcheckEnabled', '输入时检查拼写', 'Check spelling'),
    (
      'showSplitAssistantMessageActions',
      '分段显示助手操作',
      'Split assistant message actions',
    ),
  ],
  'notifications': [
    ('nativeNotificationsEnabled', '原生通知', 'Native notifications'),
    ('notifyOnCompletion', '完成时通知', 'On completion'),
    ('notifyOnQuestion', '有问题时通知', 'On questions'),
    ('notifyOnError', '发生错误时通知', 'On errors'),
    ('notifyOnPullRequests', '拉取请求', 'Pull requests'),
    (
      'suppressMobilePushWhileDesktopActive',
      '桌面活跃时暂停移动推送',
      'Pause mobile push while active on desktop',
    ),
  ],
  'sessions': [
    ('messageSearchEnabled', '搜索消息内容', 'Search messages'),
    ('sessionWorkIncludesPinned', '包含已置顶的会话', 'Include pinned sessions'),
    ('sessionDoneHintEnabled', '会话完成提示', 'Session completion hint'),
  ],
  'voice': [('sttCorrectTranscript', '校正语音转写', 'Correct transcripts')],
  'behavior': [
    ('agentMemoryToolEnabled', '记忆工具', 'Memory tool'),
    ('agentNotifyToolEnabled', '通知工具', 'Notification tool'),
    ('agentImageToolEnabled', '图像工具', 'Image tool'),
    ('agentTerminalToolEnabled', '终端工具', 'Terminal tool'),
    ('agentActionsToolEnabled', '操作工具', 'Actions tool'),
  ],
};
const _paths = {
  'commands': '/api/command',
  'skills': '/api/skill',
  'plugins': '/api/plugin',
  'mcp': '/api/mcp',
  'git': '/api/git/identities',
  'snippets': '/api/config/snippets',
  'catalog': '/api/config/skills-catalog-settings',
  'prompts': '/api/magic-prompts',
  'extensions': '/api/quota/extensions',
  'integrations': '/api/integration',
  'routing': '/api/routing',
  'web': '/api/config/websearch',
};

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.chat,
    required this.machine,
    required this.themeMode,
    required this.locale,
    required this.onPreferences,
    required this.onMachines,
    required this.onSelect,
  });
  final ChatState chat;
  final Machine machine;
  final ThemeMode themeMode;
  final String locale;
  final void Function(ThemeMode, String) onPreferences;
  final VoidCallback onMachines, onSelect;
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late ThemeMode mode = widget.themeMode;
  late String locale = widget.locale;
  final search = TextEditingController();
  final scroll = ScrollController();
  ChatState get chat => widget.chat;
  _Page? current;
  Map<String, dynamic> config = {};
  final saving = <String>{};
  static const _query = {'surface': 'mobile'};
  bool loading = true, failed = false;
  Future<dynamic>? data;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    search.dispose();
    scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      failed = false;
    });
    try {
      config = Map.from(
        await chat.api.get('/api/config/settings', query: _query),
      );
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _save(String key, bool value) async {
    setState(() => saving.add(key));
    try {
      await chat.api.put(
        '/api/config/settings',
        body: {key: value},
        query: _query,
      );
      config[key] = value;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr(context, '设置保存失败', 'Failed to save setting')),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => saving.remove(key));
    }
  }

  void _open(_Page? page) {
    FocusScope.of(context).unfocus();
    if (page?.$1 == 'machines') {
      Navigator.pop(context);
      widget.onMachines();
      return;
    }
    setState(() {
      current = page;
      final path = _paths[page?.$1];
      data = path == null
          ? null
          : chat.api.get(
              path,
              query: {
                if (chat.directory.isNotEmpty) 'directory': chat.directory,
              },
            );
    });
  }

  void _selected() {
    Navigator.pop(context);
    widget.onSelect();
  }

  Widget _caption(String text, {bool first = false}) => Padding(
    padding: EdgeInsets.fromLTRB(12, first ? 4 : 16, 12, 4),
    child: Text(
      text.toUpperCase(),
      style: TextStyle(
        fontSize: 13,
        height: 18 / 13,
        letterSpacing: .3,
        fontWeight: FontWeight.w600,
        color: oc(context).muted,
      ),
    ),
  );
  Widget _nav() {
    final p = oc(context);
    final term = search.text.toLowerCase().trim();
    final rows = <Widget>[];
    for (final (zh, en, pages) in _groups) {
      final subset = pages.where(
        (page) =>
            !(page.$1 == 'routing' &&
                config['routingFeatureAvailable'] == false) &&
            '${page.$3} ${page.$4} $zh $en ${_settings[page.$1] ?? ''} ${page.$1 == 'notifications' ? '任务胶囊 流体云 实时活动 Live Updates capsule OPPO' : ''}'
                .toLowerCase()
                .contains(term),
      );
      if (subset.isEmpty) continue;
      rows.add(_caption(tr(context, zh, en), first: rows.isEmpty));
      for (final page in subset) {
        rows.add(
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: InkWell(
              onTap: () => _open(page),
              borderRadius: BorderRadius.circular(6),
              child: Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  spacing: 10,
                  children: [
                    OcIcon(page.$2, size: 18),
                    Expanded(
                      child: Text(
                        tr(context, page.$3, page.$4),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 16),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }
    }
    return Column(
      children: [
        Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          margin: const EdgeInsets.fromLTRB(8, 4, 8, 0),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: p.edge)),
          ),
          child: Row(
            spacing: 8,
            children: [
              OcIcon('search', size: 14, color: p.muted),
              Expanded(
                child: TextField(
                  controller: search,
                  onChanged: (_) => setState(() {}),
                  style: const TextStyle(fontSize: 16),
                  decoration: InputDecoration.collapsed(
                    hintText: tr(context, '搜索设置', 'Search settings'),
                    hintStyle: TextStyle(color: p.muted, fontSize: 16),
                  ),
                ),
              ),
              if (term.isNotEmpty)
                OcButton(
                  'close',
                  tr(context, '清除', 'Clear'),
                  () => setState(search.clear),
                  size: 32,
                  iconSize: 16,
                ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            controller: scroll,
            key: const PageStorageKey('nav'),
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 16),
            children: rows.isEmpty
                ? [_empty(tr(context, '没有匹配的设置', 'No matching settings'))]
                : rows,
          ),
        ),
      ],
    );
  }

  Widget _empty(String text) => Padding(
    padding: const EdgeInsets.all(24),
    child: Text(
      text,
      style: TextStyle(color: oc(context).muted),
      textAlign: TextAlign.center,
    ),
  );
  Widget _retry(VoidCallback action) => TextButton.icon(
    onPressed: action,
    icon: const OcIcon('refresh'),
    label: Text(tr(context, '加载失败，点按重试', 'Could not load. Tap to retry.')),
  );
  Widget _row(
    String label, {
    String? icon,
    String? meta,
    bool? selected,
    VoidCallback? onTap,
  }) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 12),
    minTileHeight: 46,
    leading: icon == null ? null : OcIcon(icon, size: 18),
    title: Text(label),
    subtitle: meta == null || meta.isEmpty
        ? null
        : Text(meta, maxLines: 3, overflow: TextOverflow.ellipsis),
    trailing: selected == true
        ? OcIcon('check', color: oc(context).primary)
        : null,
    onTap: onTap,
  );
  Widget _remote(Object? payload) {
    final page = current!.$1;
    if (payload is Map && page == 'routing') {
      return Column(
        children: [
          _row(
            tr(context, '自动路由', 'Auto routing'),
            meta: payload['autoReady'] == true
                ? tr(context, '就绪', 'Ready')
                : tr(context, '未就绪', 'Not ready'),
          ),
          if (payload['classifier'] is String)
            _row(tr(context, '分类器', 'Classifier'), meta: payload['classifier']),
          if (payload['geminiModel'] is String)
            _row('Gemini', meta: payload['geminiModel']),
        ],
      );
    }
    if (payload is Map && page == 'web') {
      return _row(
        tr(context, '搜索提供商', 'Search provider'),
        meta:
            payload['provider']?.toString() ??
            tr(context, '未配置', 'Not configured'),
      );
    }
    dynamic items = payload is Map
        ? payload['data'] ??
              payload['extensions'] ??
              payload['skillCatalogs'] ??
              payload['overrides'] ??
              payload
        : payload;
    if (items is Map) {
      items = [
        for (final e in items.entries)
          {
            'name': e.key,
            if (e.value is Map)
              ...e.value as Map
            else if (page == 'prompts')
              'description': e.value,
          },
      ];
    }
    if (items is! List || items.isEmpty) {
      return _empty(tr(context, '暂无条目', 'No entries'));
    }
    return Column(
      children: [
        for (final item in items)
          if (item is Map)
            _row(
              '${item['name'] ?? item['label'] ?? item['title'] ?? item['id'] ?? item['source'] ?? '—'}',
              meta:
                  (item['description'] ??
                          item['status'] ??
                          item['version'] ??
                          item['userName'] ??
                          item['path'])
                      ?.toString(),
            )
          else if (item is String)
            _row(item),
      ],
    );
  }

  List<Widget> _detail(String key) {
    if (data != null) {
      return [
        FutureBuilder<dynamic>(
          future: data,
          builder: (context, snapshot) {
            if (snapshot.hasError) return _retry(() => _open(current));
            if (snapshot.connectionState != ConnectionState.done) {
              return const LinearProgressIndicator();
            }
            return _remote(snapshot.data);
          },
        ),
      ];
    }
    if (key == 'about') {
      return [
        const SizedBox(height: 28),
        const Center(child: OcLogo(size: 68)),
        const SizedBox(height: 12),
        const Center(
          child: Text(
            'OpenChamber',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
          ),
        ),
        _empty('2.12.0 · Flutter · arm64-v8a'),
        _row(
          tr(context, '开源许可', 'Open source licenses'),
          onTap: () => showLicensePage(
            context: context,
            applicationName: 'OpenChamber Flutter',
            applicationVersion: '2.12.0',
          ),
        ),
      ];
    }
    if (key == 'appearance') {
      return [
        _caption(tr(context, '语言', 'Language')),
        for (final entry in {
          'system': tr(context, '跟随系统', 'System'),
          'zh': '简体中文',
          'en': 'English',
        }.entries)
          _row(
            entry.value,
            selected: locale == entry.key,
            onTap: () {
              setState(() => locale = entry.key);
              widget.onPreferences(mode, locale);
            },
          ),
        _caption(tr(context, '主题', 'Theme')),
        for (final entry in {
          ThemeMode.system: tr(context, '跟随系统', 'System'),
          ThemeMode.light: tr(context, '浅色', 'Light'),
          ThemeMode.dark: tr(context, '深色', 'Dark'),
        }.entries)
          _row(
            entry.value,
            selected: mode == entry.key,
            onTap: () {
              setState(() => mode = entry.key);
              widget.onPreferences(mode, locale);
            },
          ),
      ];
    }
    if (key == 'projects') {
      return [
        for (final item in chat.projects)
          _row(
            item['label'] ?? item['path'],
            meta: item['path'],
            selected: chat.directory == item['path'],
            onTap: () {
              chat.newChat(item['path']);
              _selected();
            },
          ),
      ];
    }
    if (key == 'agents') {
      return [
        for (final item in chat.agents)
          _row(
            item['name'],
            meta: item['description'],
            selected: item['name'] == chat.agent,
            onTap: () {
              chat.setAgent(item['name']);
              _selected();
            },
          ),
      ];
    }
    if (key == 'providers') {
      return [
        for (final id in chat.models.map((m) => m['providerId']).toSet())
          ExpansionTile(
            title: Text(
              chat.models.firstWhere(
                    (m) => m['providerId'] == id,
                  )['providerName'] ??
                  id,
            ),
            initiallyExpanded: chat.providerId == id,
            children: [
              for (final item in chat.models.where(
                (m) => m['providerId'] == id,
              ))
                _row(
                  item['name'] ?? item['id'],
                  icon: modelIcon(item['id'], item['name'] ?? ''),
                  meta: item['id'],
                  selected: chat.providerId == id && chat.modelId == item['id'],
                  onTap: () {
                    chat.setModel(id, item['id']);
                    _selected();
                  },
                ),
            ],
          ),
      ];
    }
    if (key == 'usage') {
      final total = <String, num>{};
      for (final row in chat.messages) {
        final info = row['info'];
        if (info?['role'] != 'assistant') continue;
        final model = info['modelID'] ?? chat.modelId;
        final t = info['tokens'];
        final count =
            t?['total'] ??
            [
              t?['input'],
              t?['output'],
              t?['reasoning'],
              t?['cache']?['read'],
              t?['cache']?['write'],
            ].whereType<num>().fold<num>(0, (a, b) => a + b);
        total[model] = (total[model] ?? 0) + count;
      }
      return [
        _caption(tr(context, '当前会话', 'Current session')),
        for (final entry in total.entries)
          _row(entry.key, meta: '${entry.value} tokens'),
        if (total.isEmpty) _empty(tr(context, '暂无用量数据', 'No usage data')),
      ];
    }
    final switches = _settings[key] ?? [];
    return [
      if (key == 'notifications') const TaskCapsuleSettings(),
      if (key == 'general')
        _row(
          widget.machine.label,
          meta: widget.chat.api.viaRelay
              ? tr(context, '私有中继', 'Private Relay')
              : widget.machine.url,
        ),
      if (loading)
        const LinearProgressIndicator()
      else if (failed)
        _retry(_load)
      else ...[
        _caption(tr(context, '服务器设置', 'Server settings')),
        for (final (id, zh, en) in switches)
          if (config[id] is bool)
            SwitchListTile.adaptive(
              contentPadding: const EdgeInsets.symmetric(horizontal: 12),
              title: Text(tr(context, zh, en)),
              value: config[id],
              onChanged: saving.contains(id)
                  ? null
                  : (value) => _save(id, value),
            ),
        if (!switches.any((s) => config[s.$1] is bool))
          _empty(
            key == 'notifications'
                ? tr(
                    context,
                    '服务器未提供通知选项。',
                    'The server has no notification options.',
                  )
                : tr(
                    context,
                    '此设置页面在当前运行环境中不可用。',
                    'This settings page is unavailable in this environment.',
                  ),
          ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final p = oc(context);
    final page = current;
    final detail = page != null;
    final children = detail ? _detail(page.$1) : const <Widget>[];
    return BackPreview.detail(
      active: detail,
      onBack: () => _open(null),
      behind: (context) => Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              const SizedBox(height: 56),
              Expanded(child: _nav()),
            ],
          ),
        ),
      ),
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              Container(
                height: 56,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  border: detail
                      ? Border(bottom: BorderSide(color: p.edge))
                      : null,
                ),
                child: Row(
                  children: [
                    if (detail)
                      OcButton(
                        'arrow-left',
                        tr(context, '返回', 'Back'),
                        () => _open(null),
                        color: p.muted,
                      ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: MotionLabel(
                          page?.$1,
                          Text(
                            detail
                                ? tr(context, page.$3, page.$4)
                                : tr(context, '设置', 'Settings'),
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w500,
                              fontSize: 16,
                            ),
                          ),
                        ),
                      ),
                    ),
                    OcButton(
                      'close',
                      tr(context, '关闭设置', 'Close settings'),
                      () => Navigator.pop(context),
                      color: p.muted,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: AnimatedSwitcher(
                  duration: motionTime(context, 310),
                  reverseDuration: motionTime(context, 192),
                  switchInCurve: ocEase,
                  switchOutCurve: Curves.easeIn,
                  transitionBuilder: _slidePage,
                  child: detail
                      ? ListView(
                          key: ValueKey(page.$1),
                          padding: const EdgeInsets.all(8),
                          children: children.isEmpty
                              ? [_empty(tr(context, '暂无条目', 'No entries'))]
                              : children,
                        )
                      : _nav(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static Widget _slidePage(Widget child, Animation<double> animation) =>
      FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: animation.drive(
            Tween(
              begin: Offset(child.key == null ? -.13 : .21, 0),
              end: Offset.zero,
            ),
          ),
          child: child,
        ),
      );
}
