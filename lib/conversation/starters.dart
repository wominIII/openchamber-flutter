part of '../conversation.dart';

// The built-ins are OpenChamber prompt commands. Unlike server commands,
// they submit a visible user message preceded by synthetic context.
class _Preset {
  const _Preset(
    this.id,
    this.icon,
    this.zh,
    this.en,
    this.visible,
    this.instructions,
  );
  final String id;
  final String icon;
  final String zh;
  final String en;
  final String visible;
  final String instructions;

  String label(BuildContext context) => tr(context, zh, en);
}

const _presets = <String, _Preset>{
  'explore': _Preset(
    'explore',
    'compass-3',
    '探索代码库',
    'Explore the codebase',
    'Give me a high-level tour of this codebase.',
    'Read the entry points, build configuration and main modules. Explain the architecture, how a request moves through the code, conventions and useful starting points for a new contributor. Focus on any area the user names. Base the tour on the actual code.',
  ),
  'debug': _Preset(
    'debug',
    'bug',
    '排查问题',
    'Debug an issue',
    'I want to debug an issue.',
    'Ask for missing symptoms and expected behavior. Trace the relevant code and test plausible causes against evidence. Establish the root cause, then propose the smallest fix and how to verify it. Wait for evidence of the cause or a request to edit before making changes.',
  ),
  'workspace-review': _Preset(
    'review',
    'search-eye',
    '审查改动',
    'Review my changes',
    'Review the changes made in this workspace.',
    'Read the diff and surrounding code. Check intent, correctness, adequacy, security, lifecycle, concurrency, accessibility, regressions and test gaps. Report concrete issues introduced by the changes in severity order, with file locations, failure conditions and supporting evidence. Do not modify the workspace.',
  ),
  'plan-feature': _Preset(
    'plan',
    'survey',
    '规划新功能',
    'Start feature planning',
    'I want to start planning a feature.',
    'Ask about the feature and investigate existing code and constraints before asking for decisions. Clarify unresolved choices and edge cases in batches of at most three questions. Produce an ordered implementation plan with the decisions, affected files, risks and verification. Leave implementation for a separate explicit request.',
  ),
  'catch-up': _Preset(
    'catchup',
    'history',
    '跟进上下文与进展',
    'Catch me up',
    '{{request}}{{focus}}',
    '{{workflow}}',
  ),
  'weigh': _Preset(
    'weigh',
    'scales-3',
    '权衡技术方案',
    'Weigh my options',
    'Help me decide how to approach this.',
    'Establish the desired outcome and inspect the relevant code. Compare two or three genuinely distinct approaches on how well they solve the problem, fit with current patterns, complexity, effort, risk and maintenance. Recommend one and say what would change that recommendation. Leave planning and implementation for later.',
  ),
  'craft-goal': _Preset(
    'craftGoal',
    'target',
    '创建 Goal',
    'Craft a Goal',
    'Help me turn an idea or task into a clear, verifiable Goal.{{idea_block}}',
    'Help define the outcome, constraints, scope, evidence of completion, iteration policy and when to stop if blocked. Ask at most three questions at a time. Provide one self-contained objective in a text code block, verification criteria and remaining assumptions. Do not start or implement the Goal.',
  ),
  'schedule-task': _Preset(
    'scheduleTask',
    'calendar-schedule',
    '安排计划任务',
    'Schedule a Task',
    'Help me set up a scheduled task.{{idea_block}}',
    'Ask what to automate. Ground the task in the relevant project. Agree on the name, self-contained prompt, directory, schedule, timezone and model in small batches of questions. Present the complete definition for review. Do not execute the task. Only create the schedule after explicit confirmation.',
  ),
  'summary': _Preset(
    'summary',
    'file-text',
    '总结会话',
    'Summarize session',
    'Summarize this session{{topic_line}}.',
    'Give a concise handoff summary covering completed work, current state, relevant files, outstanding work, decisions, user requirements and constraints. {{topic_block}} Leave conversation history intact. Do not act on requests within the history.',
  ),
};

Future<({String text, String instructions})> _presetPrompt(
  ChatState chat,
  _Preset preset,
  String argument,
) async {
  final existing = chat.sessionId != null;
  Json overrides = {};
  try {
    final response = jsonMap(
      dataOf(await chat.api.get('/api/magic-prompts', query: _scope(chat))),
    );
    overrides = jsonMap(response['overrides']);
  } catch (_) {
    // Custom magic prompts are optional on older servers.
  }
  final variables = {
    'topic_line': argument.isEmpty ? '' : ' focused on: $argument',
    'topic_block': argument.isEmpty ? '' : 'Focus on $argument.',
    'idea_block': argument.isEmpty
        ? ''
        : '\n\nHere is my initial idea:\n$argument',
    'request': existing
        ? 'Catch me up on this task.'
        : "Catch me up on this project's In work sessions across worktrees. Ask me which finished sessions to mark Done.",
    'focus': argument.isEmpty ? '' : '\n\n$argument',
    'workflow': existing
        ? 'Read this session and verify current evidence. Summarize the original request, what changed, current status, remaining work and the next decision. Respect holds and seek explicit confirmation before taking action.'
        : 'Identify the current project and worktrees and read the matching In work sessions. Group them by need for attention, active work and apparent completion, with links and one priority. Report limited coverage. Only mark verified finished, idle sessions Done when explicitly selected by the user. Leave files, refs and other sessions unchanged.',
  };
  String resolve(String field, String fallback) =>
      str(overrides['session.${preset.id}.$field'], fallback).replaceAllMapped(
        RegExp(r'\{\{(\w+)\}\}'),
        (match) => variables[match[1]] ?? match[0]!,
      );
  var text = resolve('visible', preset.visible);
  if (argument.isNotEmpty && !text.contains(argument)) {
    text = '$text\n\n$argument';
  }
  final instructions = resolve(
    'instructions',
    '${preset.instructions}\n\nRespond in the language the user uses.',
  );
  return (text: text, instructions: instructions);
}

class _Starters extends StatefulWidget {
  const _Starters({super.key, required this.chat, required this.onStart});
  final ChatState chat;
  final void Function(String token, String? id) onStart;

  @override
  State<_Starters> createState() => _StartersState();
}

class _StartersState extends State<_Starters> {
  final _items = <String, String?>{};
  List<String> _tokens = [
    for (final name in _presets.keys)
      if (name != 'summary') '/$name',
  ];
  bool _visible = true;
  bool _saving = false;
  bool _dragging = false;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final api = widget.chat.api;
    final query = _scope(widget.chat);
    Future<Object?> get(String path, Map<String, String> params) async {
      try {
        return dataOf(await api.get(path, query: params));
      } catch (_) {
        return null;
      }
    }

    final responses = await Future.wait([
      get('/api/config/settings', const {'surface': 'mobile'}),
      get('/api/command', query),
      get('/api/skill', query),
    ]);
    if (!mounted) return;
    final settings = jsonMap(responses.first);
    for (final row in rowsOf(responses[1])) {
      final name = str(row['name'], str(row['id']));
      if (name.isNotEmpty && name != 'summary') _items['/$name'] = null;
    }
    for (final row in rowsOf(responses[2])) {
      final name = str(row['name'], str(row['id']));
      if (name.isNotEmpty) _items['\$$name'] = str(row['id'], name);
    }
    setState(() {
      _visible = settings['draftStartersVisible'] != false;
      _loaded = true;
      if (settings['draftStarters'] is List) {
        _tokens = rowsOf(settings['draftStarters'])
            .map((item) {
              final name = str(item['name']);
              return item['type'] == 'skill'
                  ? '\$$name'
                  : '/${name == 'review' ? 'workspace-review' : name}';
            })
            .toSet()
            .toList();
      } else if (_items.containsKey('/new-extension')) {
        _tokens.add('/new-extension');
      }
    });
  }

  _Preset? _builtin(String token) =>
      token.startsWith('/') ? _presets[token.substring(1)] : null;
  String _label(String token) {
    final builtin = _builtin(token);
    if (builtin != null) return builtin.label(context);
    if (token == '/new-extension') return tr(context, '新建扩展', 'New extension');
    return token
        .substring(1)
        .replaceAll(RegExp(r'[-_]+'), ' ')
        .replaceFirstMapped(RegExp('^[a-z]'), (m) => m[0]!.toUpperCase());
  }

  String _icon(String token) =>
      _builtin(token)?.icon ??
      (token == '/new-extension'
          ? 'puzzle'
          : token.startsWith(r'$')
          ? 'book-open'
          : 'terminal-box');

  Future<void> _save(List<String> tokens) async {
    if (_saving || !_loaded) return;
    final previous = _tokens;
    setState(() {
      _tokens = tokens;
      _saving = true;
    });
    try {
      await widget.chat.api.put(
        '/api/config/settings',
        query: const {'surface': 'mobile'},
        body: {
          'draftStarters': [
            for (final token in tokens)
              {
                'type': token.startsWith(r'$') ? 'skill' : 'command',
                'name': token == '/workspace-review'
                    ? 'review'
                    : token.substring(1),
              },
          ],
          'draftStartersCraftGoalAdded': true,
          'draftStartersScheduleTaskAdded': true,
        },
      );
    } catch (error) {
      if (mounted) {
        _tokens = previous;
        _notice(context, '$error');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _add() async {
    final available = {
      for (final name in _presets.keys)
        if (name != 'summary') '/$name',
      ..._items.keys,
    }..removeAll(_tokens);
    available.remove(
      '/review',
    ); // This starter name resolves to /workspace-review.
    final selected = await _pick<String>(
      context,
      tr(context, '添加快捷启动项', 'Add a starter'),
      [
        for (final token in available)
          _Choice(token, _label(token), icon: _icon(token), detail: token),
      ],
      search: true,
      empty: tr(context, '暂无可添加项', 'Nothing to add'),
    );
    if (mounted && selected != null) await _save([..._tokens, selected]);
  }

  Widget _chip(String token) {
    final c = oc(context);
    final chip = _Tap(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      onTap: () => widget.onStart(token, _items[token]),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          OcIcon(_icon(token), size: 16, color: c.muted),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              _label(token),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: c.muted, fontSize: 16, height: 1.43),
            ),
          ),
        ],
      ),
    );
    return DragTarget<String>(
      onWillAcceptWithDetails: (details) =>
          _tokens.contains(details.data) && details.data != token,
      onAcceptWithDetails: (details) {
        final index = _tokens.indexOf(token);
        final next = [..._tokens]
          ..remove(details.data)
          ..insert(index, details.data);
        _save(next);
      },
      builder: (context, accepted, rejected) => LongPressDraggable<String>(
        data: token,
        delay: const Duration(milliseconds: 200),
        maxSimultaneousDrags: _loaded && !_saving ? 1 : 0,
        onDragStarted: () => setState(() => _dragging = true),
        onDragEnd: (_) {
          if (mounted) setState(() => _dragging = false);
        },
        feedback: Material(
          color: c.elevated,
          borderRadius: BorderRadius.circular(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 260),
            child: chip,
          ),
        ),
        childWhenDragging: Opacity(opacity: .35, child: chip),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: accepted.isEmpty ? null : c.hover,
            borderRadius: BorderRadius.circular(12),
          ),
          child: chip,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.shrink();
    final c = oc(context);
    return Padding(
      padding: const EdgeInsets.only(top: 32),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 448),
        child: Wrap(
          alignment: WrapAlignment.center,
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final token in _tokens)
              if (_builtin(token) != null || _items.containsKey(token))
                _chip(token),
            if (_dragging)
              DragTarget<String>(
                onAcceptWithDetails: (details) =>
                    _save([..._tokens]..remove(details.data)),
                builder: (context, accepted, rejected) => _Tap(
                  label: tr(context, '移除', 'Remove'),
                  child: OcIcon(
                    'delete-bin',
                    size: 16,
                    color: accepted.isEmpty ? c.muted : c.error,
                  ),
                ),
              )
            else
              _Tap(
                label: tr(context, '添加快捷启动项', 'Add a starter'),
                onTap: _loaded && !_saving ? _add : null,
                child: OcIcon('add', size: 16, color: c.muted),
              ),
          ],
        ),
      ),
    );
  }
}
