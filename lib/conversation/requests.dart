part of '../conversation.dart';

class _RequestDock extends StatefulWidget {
  const _RequestDock({required this.chat, required this.maxHeight});
  final ChatState chat;
  final double maxHeight;
  @override
  State<_RequestDock> createState() => _RequestDockState();
}

class _RequestDockState extends State<_RequestDock> {
  String? _selected;
  bool _expanded = true;

  @override
  Widget build(BuildContext context) {
    final chat = widget.chat;
    final permission = chat.permissions.isNotEmpty;
    final requests = permission ? chat.permissions : chat.questions;
    if (requests.isEmpty) return const SizedBox.shrink();
    final index = math.max(0, requests.indexWhere((r) => r['id'] == _selected));
    final item = requests[index];
    final c = oc(context);
    final title = permission
        ? tr(context, '需要权限', 'Permission required')
        : str(item['title'], tr(context, '需要输入', 'Input needed'));
    final tool = str(item['permission'], str(item['action']));
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DecoratedBox(
        decoration: _raised(context, radius: 12),
        child: MotionSize(
          duration: _quick,
          curve: _ease,
          alignment: Alignment.bottomCenter,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  12,
                  _expanded ? 6 : 0,
                  12,
                  _expanded ? 6 : 0,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: () => setState(() => _expanded = !_expanded),
                        child: SizedBox(
                          height: 36,
                          child: Row(
                            children: [
                              OcIcon(
                                'question',
                                color: permission ? c.warning : c.primary,
                                size: 14,
                              ),
                              const SizedBox(width: 8),
                              AnimatedRotation(
                                duration: _quick,
                                turns: _expanded ? 0 : .5,
                                child: OcIcon(
                                  'arrow-down-s',
                                  size: 16,
                                  color: c.muted,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  title,
                                  style: TextStyle(color: c.fg, fontSize: 14),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (requests.length > 1)
                                Text(
                                  '  ${index + 1} / ${requests.length}',
                                  style: TextStyle(
                                    color: c.muted,
                                    fontSize: 13,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (requests.length > 1 && _expanded)
                      _Tap(
                        label: tr(context, '下一个', 'Next'),
                        onTap: () => setState(() {
                          _selected = str(
                            requests[(index + 1) % requests.length]['id'],
                          );
                        }),
                        child: OcIcon(
                          'arrow-right-s',
                          size: 16,
                          color: c.muted,
                        ),
                      ),
                    if (permission && tool.isNotEmpty)
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 100),
                        child: Text(
                          tool,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: c.muted, fontSize: 14),
                        ),
                      )
                    else
                      _Tap(
                        label: tr(context, '复制为 JSON', 'Copy as JSON'),
                        onTap: () => _copy(context, _pretty(item)),
                        child: OcIcon('code', color: c.muted, size: 14),
                      ),
                  ],
                ),
              ),
              for (final request in [...chat.permissions, ...chat.questions])
                Offstage(
                  key: ValueKey(
                    '${chat.sessionId}-${chat.permissions.contains(request)}-${request['id']}',
                  ),
                  offstage: !_expanded || request != item,
                  child: chat.permissions.contains(request)
                      ? _Approval(
                          chat: chat,
                          item: request,
                          maxHeight: widget.maxHeight,
                        )
                      : _Question(
                          chat: chat,
                          item: request,
                          maxHeight: widget.maxHeight,
                        ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Approval extends StatefulWidget {
  const _Approval({
    required this.chat,
    required this.item,
    required this.maxHeight,
  });
  final ChatState chat;
  final Json item;
  final double maxHeight;
  @override
  State<_Approval> createState() => _ApprovalState();
}

class _ApprovalState extends State<_Approval> {
  bool _sending = false;
  Future<void> _reply(String response) async {
    if (_sending) return;
    setState(() => _sending = true);
    try {
      await widget.chat.replyPermission(str(widget.item['id']), response);
    } catch (e) {
      if (mounted) _notice(context, '$e');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = oc(context);
    final item = widget.item;
    final meta = jsonMap(item['metadata']);
    final action = str(item['permission'], str(item['action']));
    final title = switch (action) {
      'read' => tr(context, '读取文件', 'Read file'),
      'edit' || 'write' => tr(context, '编辑文件', 'Edit file'),
      'external_directory' => tr(
        context,
        '访问项目外的文件',
        'Access files outside the project',
      ),
      'bash' || 'shell' => tr(context, '运行命令', 'Run command'),
      'glob' => tr(context, '查找文件', 'Find files'),
      'grep' => tr(context, '搜索文件内容', 'Search file contents'),
      'webfetch' => tr(context, '打开网页', 'Open web page'),
      'websearch' => tr(context, '搜索网络', 'Search the web'),
      'skill' => tr(context, '加载技能', 'Load skill'),
      _ => tr(context, '使用 $action', 'Use $action'),
    };
    final save = item['save'] ?? item['always'];
    final saveLabels = save is List ? save.map(_pretty).join(', ') : '';
    final targets = item['patterns'] ?? item['resources'];
    final input = {...meta, ...jsonMap(item['input'])};
    final details = <String>{
      if (targets is List) ...targets.map(_pretty),
      if (targets is String) targets,
      for (final key in [
        'command',
        'path',
        'filePath',
        'url',
        'diff',
        'workdir',
      ])
        if (input[key] != null) _pretty(input[key]),
    }..remove('');
    final description = str(item['message'], str(input['description']));
    final button = TextButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      minimumSize: const Size(40, 36),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: math.max(88, math.min(320, widget.maxHeight - 96)),
          ),
          child: SingleChildScrollView(
            primary: false,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (description.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      description,
                      style: TextStyle(fontSize: 14, color: c.muted),
                    ),
                  ),
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    color: c.fg,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 4),
                if (details.isNotEmpty)
                  SelectableText(
                    details.join('\n'),
                    style: TextStyle(
                      color: c.fg,
                      fontSize: 14,
                      height: 1.5,
                      fontFamily: 'monospace',
                    ),
                  ),
                if (saveLabels.isNotEmpty)
                  Text(
                    tr(context, '始终允许 $saveLabels', 'Always allow $saveLabels'),
                    style: TextStyle(color: c.muted, fontSize: 13),
                  ),
                _Tap(
                  onTap: () => _showDetails(context, title, _pretty(item)),
                  child: Text(
                    tr(context, '显示详情', 'Show details'),
                    style: TextStyle(fontSize: 13, color: c.muted),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_sending) const LinearProgressIndicator(minHeight: 2),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 4,
            runSpacing: 5,
            children: [
              TextButton(
                style: button.copyWith(
                  foregroundColor: WidgetStatePropertyAll(c.error),
                ),
                onPressed: _sending ? null : () => _reply('reject'),
                child: _buttonLabel(
                  'close',
                  tr(context, '拒绝', 'Deny'),
                  c.error,
                ),
              ),
              if (saveLabels.isNotEmpty)
                OutlinedButton(
                  style: button,
                  onPressed: _sending ? null : () => _reply('always'),
                  child: _buttonLabel(
                    'time',
                    tr(context, '始终允许', 'Always allow'),
                    c.fg,
                  ),
                ),
              FilledButton(
                style: button,
                onPressed: _sending ? null : () => _reply('once'),
                child: _buttonLabel(
                  'check',
                  tr(context, '允许一次', 'Allow once'),
                  c.onPrimary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

Widget _buttonLabel(String icon, String label, Color color) => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    OcIcon(icon, size: 14, color: color),
    const SizedBox(width: 4),
    Text(label),
  ],
);

class _Question extends StatefulWidget {
  const _Question({
    required this.chat,
    required this.item,
    required this.maxHeight,
  });
  final ChatState chat;
  final Json item;
  final double maxHeight;
  @override
  State<_Question> createState() => _QuestionState();
}

class _QuestionState extends State<_Question> {
  bool _sending = false;
  int _step = 0;
  final _answers = <int, Set<String>>{};
  final _custom = <int, String>{};
  final _customActive = <int>{};

  List<String> _values(int index) => [
    ...?_answers[index],
    if (_customActive.contains(index) &&
        (_custom[index]?.trim() ?? '').isNotEmpty)
      _custom[index]!.trim(),
  ];

  Future<void> _finish(List<List<String>>? answers) async {
    if (_sending) return;
    final id = str(widget.item['id']);
    setState(() => _sending = true);
    try {
      if (answers == null) {
        await widget.chat.rejectQuestion(id);
      } else {
        await widget.chat.replyQuestion(id, answers);
      }
    } catch (e) {
      if (mounted) _notice(context, '$e');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = oc(context);
    final questions = rowsOf(widget.item['questions']);
    if (questions.isEmpty) {
      return _Failure(
        text: tr(context, '无法读取问题', 'Unable to read questions'),
        retry: widget.chat.refresh,
      );
    }
    final fields = rowsOf(widget.item['fields']);
    final index = math.min(_step, questions.length - 1);
    final question = questions[index];
    final header = str(question['header']);
    final description = str(question['question']);
    final options = rowsOf(question['options']);
    final multiple = question['multiple'] == true;
    final showCustom = options.isEmpty || _customActive.contains(index);
    final answers = _answers.putIfAbsent(index, () => <String>{});
    final last = index == questions.length - 1;
    final complete =
        _values(index).isNotEmpty ||
        fields.length > index && fields[index]['required'] != true;
    final kind = index < fields.length ? fields[index]['type'] : null;
    final numeric = kind == 'integer' || kind == 'number';
    void select(String value) {
      if (_sending) return;
      setState(() {
        if (!multiple) {
          answers.clear();
          _customActive.remove(index);
        }
        if (!answers.add(value)) answers.remove(value);
      });
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: math.max(100, math.min(320, widget.maxHeight - 98)),
          ),
          child: SingleChildScrollView(
            key: ValueKey(index),
            primary: false,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        header.isNotEmpty ? header : description,
                        style: TextStyle(
                          color: c.fg,
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    if (multiple)
                      Flexible(
                        child: Text(
                          tr(context, '可多选', 'Select multiple'),
                          textAlign: TextAlign.end,
                          style: TextStyle(color: c.muted, fontSize: 13),
                        ),
                      ),
                    if (questions.length > 1)
                      Text(
                        '  ${index + 1} / ${questions.length}',
                        style: TextStyle(fontSize: 13, color: c.muted),
                      ),
                  ],
                ),
                if (header.isNotEmpty &&
                    description.isNotEmpty &&
                    description != header)
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: _Markdown(description, compact: true),
                  ),
                const SizedBox(height: 6),
                for (final option in options)
                  Builder(
                    builder: (context) {
                      final label = str(option['label'], str(option['value']));
                      final value = widget.item['form'] == true
                          ? str(option['value'], label)
                          : label;
                      final display = kind == 'boolean'
                          ? value == 'true'
                                ? tr(context, '是', 'Yes')
                                : tr(context, '否', 'No')
                          : label;
                      return _ChoiceRow(
                        item: _Choice(
                          value,
                          display,
                          detail: str(option['description']),
                          icon: multiple
                              ? answers.contains(value)
                                    ? 'checkbox'
                                    : 'checkbox-blank'
                              : answers.contains(value)
                              ? 'record-circle'
                              : 'checkbox-blank-circle',
                          selected: answers.contains(value),
                        ),
                        onTap: () => select(value),
                      );
                    },
                  ),
                if (options.isNotEmpty && question['custom'] != false)
                  _ChoiceRow(
                    item: _Choice(
                      'custom',
                      tr(context, '其他…', 'Other…'),
                      selected: showCustom,
                      icon: 'edit',
                    ),
                    onTap: () => setState(() {
                      if (!multiple) answers.clear();
                      if (!_customActive.add(index)) {
                        _customActive.remove(index);
                      }
                    }),
                  ),
                if (showCustom)
                  TextFormField(
                    initialValue: _custom[index],
                    enabled: !_sending,
                    minLines: 1,
                    maxLines: numeric ? 1 : 4,
                    keyboardType: numeric
                        ? TextInputType.numberWithOptions(
                            signed: true,
                            decimal: kind == 'number',
                          )
                        : TextInputType.multiline,
                    onChanged: (v) => setState(() {
                      _customActive.add(index);
                      _custom[index] = v;
                    }),
                    decoration: InputDecoration(
                      hintText: tr(context, '你的答案', 'Your answer'),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (_sending) const LinearProgressIndicator(minHeight: 2),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            runSpacing: 4,
            children: [
              TextButton(
                onPressed: _sending ? null : () => _finish(null),
                child: Text(tr(context, '忽略', 'Dismiss')),
              ),
              if (index > 0)
                OutlinedButton(
                  onPressed: _sending
                      ? null
                      : () => setState(() => _step = index - 1),
                  child: Text(tr(context, '上一步', 'Back')),
                ),
              if (!last)
                OutlinedButton(
                  onPressed: _sending || !complete
                      ? null
                      : () => setState(() => _step = index + 1),
                  child: Text(tr(context, '下一个', 'Next')),
                )
              else
                FilledButton(
                  onPressed: _sending || !complete
                      ? null
                      : () => _finish(List.generate(questions.length, _values)),
                  child: _buttonLabel(
                    'check',
                    tr(context, '提交', 'Submit'),
                    c.onPrimary,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
