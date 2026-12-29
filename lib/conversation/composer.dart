part of '../conversation.dart';

class _Composer extends StatefulWidget {
  const _Composer({
    super.key,
    required this.chat,
    required this.draft,
    required this.maxHeight,
    required this.onSend,
    required this.onExpand,
    required this.draftOf,
    required this.keyboard,
  });
  final ChatState chat;
  final _Draft draft;
  final double maxHeight;
  final VoidCallback onSend;
  final ValueChanged<bool> onExpand;
  final _Draft Function(String id) draftOf;
  final bool keyboard;

  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  final _focus = FocusNode();
  late final _text = TextEditingController(text: widget.draft.text);
  bool _open = false;
  bool _submitting = false;
  bool _goalEnabled = true;
  Object? _goalCheck;
  _GoalIssue? _goalIssue;
  bool get _checkingGoal => _goalCheck != null;
  bool _picking = false;
  int _modal = 0;

  ChatState get chat => widget.chat;
  _Draft get draft => widget.draft;
  bool get _hasContent =>
      draft.files.isNotEmpty || _text.text.trim().isNotEmpty;
  String get _mode {
    final session = chat.sessions
        .where((s) => s['id'] == chat.sessionId)
        .firstOrNull;
    return draft.permissionMode ??
        str(
          jsonMap(jsonMap(session?['metadata'])['permissions'])['mode'],
          'ask',
        );
  }

  @override
  void initState() {
    super.initState();
    _focus.addListener(_focusChange);
    _text.addListener(_save);
    _readPreferences();
  }

  Future<void> _readPreferences() async {
    try {
      final preferences = jsonMap(
        dataOf(
          await chat.api.get(
            '/api/config/settings',
            query: const {'surface': 'mobile'},
          ),
        ),
      );
      if (mounted && preferences['sessionGoalEnabled'] == false) {
        setState(() {
          _goalEnabled = false;
          _goalCheck = null;
          _goalIssue = null;
          draft.goalArmed = false;
        });
      }
    } catch (_) {
      // Follow the default on servers without mobile preferences.
    }
  }

  Future<void> _goal() async {
    if (_submitting || !_goalEnabled) return;
    // A second tap cancels immediately, even on a slow relay. An old response
    // must not re-arm the composer or open a dialog in another conversation.
    if (_checkingGoal || draft.goalArmed) {
      setState(() {
        _goalCheck = null;
        draft.goalArmed = false;
      });
      return;
    }
    final check = Object();
    final current = draft;
    final id = chat.sessionId;
    final path = chat.directory;
    bool active() =>
        mounted &&
        _goalCheck == check &&
        current == draft &&
        id == chat.sessionId &&
        path == chat.directory;
    setState(() {
      _goalIssue = null;
      _goalCheck = check;
    });
    const timeout = Duration(seconds: 8);
    // Read-only checks can share one network round trip. An existing goal
    // must still open if the model check fails or is slow.
    Future<bool?> checkModel() async {
      try {
        final response = await chat.api
            .get('/api/small-model', query: _scope(chat))
            .timeout(timeout);
        return jsonMap(dataOf(response))['available'] as bool?;
      } catch (_) {
        return null;
      }
    }

    try {
      final model = _hasGoal ? null : checkModel();
      if (id != null) {
        final metadata = await _readGoalMetadata(chat, id).timeout(timeout);
        if (!active() || !mounted) return;
        final goal = _goalFrom(metadata);
        if (goal.isNotEmpty) {
          var objective = str(goal['objective']);
          if (goal['objectiveFile'] == true) {
            final response = await chat.api
                .get('/api/goals/objective/${Uri.encodeComponent(id)}')
                .timeout(timeout);
            if (!active() || !mounted) return;
            objective = str(jsonMap(dataOf(response))['content']);
          }
          setState(() => _goalCheck = null);
          await _hold(
            () => _manageGoal(context, chat, id, metadata, objective),
          );
          return;
        }
      }
      final available = await (model ?? checkModel());
      if (!active() || !mounted) return;
      if (available != true) {
        _goalIssue = available == false ? _GoalIssue.model : _GoalIssue.network;
        return;
      }
      draft.goalArmed = true;
    } catch (_) {
      if (active()) _goalIssue = _GoalIssue.network;
    } finally {
      if (mounted && _goalCheck == check) setState(() => _goalCheck = null);
    }
  }

  @override
  void didUpdateWidget(_Composer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.keyboard && !widget.keyboard && _open && _modal == 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !widget.keyboard && _modal == 0) _collapse();
      });
    }
    if (oldWidget.draft != draft) {
      _goalCheck = null;
      _goalIssue = null;
      oldWidget.draft.expanded = false;
      _open = false;
      _focus.unfocus();
      _text.value = TextEditingValue(
        text: draft.text,
        selection: TextSelection.collapsed(offset: draft.text.length),
      );
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  void _save() {
    if (draft.text == _text.text) return;
    setState(() => draft.text = _text.text);
  }

  void _focusChange() {
    if (!_focus.hasFocus && _modal == 0 && _open) _collapse();
  }

  void _expand() {
    if (!_open) {
      setState(() => _open = true);
      widget.onExpand(true);
    }
    _focus.requestFocus();
  }

  void _collapse() {
    if (_open) {
      setState(() {
        _open = false;
        _goalCheck = null;
        _goalIssue = null;
      });
      widget.onExpand(false);
    }
    _focus.unfocus();
  }

  void start(String token, String? id) {
    if (_submitting || _picking || chat.sessionId != null || draft.goalArmed) {
      return;
    }
    final skill = token.startsWith(r'$');
    final name = token.substring(1);
    if (skill) {
      draft.skills[name] = id ?? name;
    } else {
      draft.commands.add(name);
    }
    final body = _text.text.trim();
    _text.text = body.isEmpty ? token : '$token${skill ? '\n' : ' '}$body';
    if (!chat.loading && !chat.busy) unawaited(_send());
  }

  void insert(String value) {
    final selected = _text.selection;
    final start = selected.isValid ? selected.start : _text.text.length;
    final end = selected.isValid ? selected.end : start;
    _text.value = TextEditingValue(
      text: _text.text.replaceRange(start, end, value),
      selection: TextSelection.collapsed(offset: start + value.length),
    );
    _expand();
  }

  Future<void> _hold(Future<void> Function() action) async {
    final current = draft;
    final restore = _open && _focus.hasFocus;
    _modal++;
    try {
      await action();
    } catch (error) {
      if (mounted && draft == current) _notice(context, '$error');
    } finally {
      _modal--;
      if (mounted && draft == current && restore && _open) {
        _focus.requestFocus();
      }
    }
  }

  Future<void> _permission() async {
    final sid = chat.sessionId;
    final initial = draft;
    final path = chat.directory;
    final next = await _pick<String>(context, tr(context, '权限', 'Permissions'), [
      _Choice(
        'ask',
        tr(context, '每次询问', 'Ask every time'),
        selected: _mode == 'ask',
        icon: 'shield-user',
        detail: tr(
          context,
          '智能体权限中设为“Ask”的每个工具都会等待你的答复。',
          'Every tool set to Ask waits for your response.',
        ),
      ),
      _Choice(
        'auto',
        tr(context, '全部接受', 'Accept everything'),
        selected: _mode == 'auto',
        icon: 'shield-check',
        detail: tr(
          context,
          '设为“Ask”的工具会直接运行。设为“Deny”的工具仍被阻止。',
          'Tools set to Ask run without asking. Tools set to Deny stay blocked.',
        ),
      ),
    ]);
    bool current() =>
        mounted &&
        draft == initial &&
        chat.sessionId == sid &&
        chat.directory == path;
    if (!current() || next == null || next == _mode) return;
    if (next == 'auto') {
      final hook = jsonMap(
        dataOf(
          await chat.api.get(
            '/api/config/external-opencode-plugin',
            query: _scope(chat),
          ),
        ),
      );
      if (!current()) return;
      if (hook['delivery'] == 'remote' ||
          !const ['file', 'restart'].contains(hook['delivery']) &&
              (hook['loadedInDirectory'] ?? hook['inGlobalConfig']) != true) {
        if (mounted) {
          _notice(
            context,
            tr(
              context,
              '“全部接受”需要 OpenChamber 插件。',
              'Accept everything requires the OpenChamber plugin.',
            ),
          );
        }
        return;
      }
    }
    if (sid != null) {
      final changed = jsonMap(
        dataOf(
          await chat.api.post(
            '/api/openchamber/sessions/${Uri.encodeComponent(sid)}/metadata',
            query: _scope(chat),
            body: {
              'patch': {
                'permissions': {'mode': next},
              },
            },
          ),
        ),
      );
      if (!current()) return;
      if (jsonMap(jsonMap(changed['metadata'])['permissions'])['mode'] !=
          next) {
        if (mounted) {
          _notice(
            context,
            tr(context, '无法更新权限', 'Could not update permissions'),
          );
        }
        return;
      }
    }
    setState(() => initial.permissionMode = next);
  }

  Future<void> _attachments() async {
    if (_picking) return;
    final target = draft;
    final option =
        await _pick<String>(context, tr(context, '添加附件', 'Add attachment'), [
          _Choice('camera', tr(context, '拍照', 'Take photo'), icon: 'camera'),
          _Choice(
            'file',
            tr(context, '附加文件', 'Attach files'),
            icon: 'attachment-2',
          ),
          _Choice(
            'github',
            tr(context, '关联 GitHub Issue 或 PR', 'Link GitHub Issue or PR'),
            icon: 'github',
          ),
        ]);
    if (!mounted || draft != target || option == null) return;
    if (option == 'github') {
      final url = await _panel<String>(
        context,
        tr(context, '关联 GitHub Issue 或 PR', 'Link GitHub Issue or PR'),
        const _ReferenceField(),
      );
      if (url != null && mounted && draft == target) insert('$url ');
      return;
    }
    setState(() => _picking = true);
    try {
      final picked = await _selectFiles(camera: option == 'camera');
      if (!mounted || picked.isEmpty) return;
      setState(() => target.files.addAll(picked));
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _send() async {
    if (!_hasContent ||
        _submitting ||
        _checkingGoal ||
        draft.goalArmed &&
            (chat.busy ||
                _text.text.trim().isEmpty ||
                _text.text.length > _goalLimit) ||
        _picking ||
        chat.loading ||
        chat.busy && chat.sessionId == null) {
      return;
    }
    final source = draft;
    final state = chat;
    final originalId = chat.sessionId;
    final originalPath = chat.directory;
    String? createdId;
    void observeCreation() {
      // ChatState selects its own new session while submitting. Manual
      // navigation resets busy and marks the selection as loading first.
      if (state.busy && !state.loading && state.directory == originalPath) {
        createdId ??= state.sessionId;
      } else if (state.sessionId != null && createdId == null) {
        state.removeListener(observeCreation);
      }
    }

    final text = source.text;
    final files = [...source.files];
    final queue = chat.busy;
    bool success = false;
    setState(() => _submitting = true);
    _collapse();
    if (!queue) widget.onSend();
    if (originalId == null) state.addListener(observeCreation);
    try {
      success = await _submit(
        chat,
        source,
        text,
        files,
        queue,
        () => mounted,
        (id) => createdId = id,
      );
      if (!mounted) return;
      if (originalId == null &&
          createdId == null &&
          (chat.sessionId != null || chat.directory != originalPath)) {
        return;
      }
      if (success) {
        if (source.text == text) {
          source.text = '';
          source.skills.clear();
          source.commands.clear();
          source.mentions.clear();
        }
        source.files.removeWhere(files.contains);
        source.lead = false;
        source.goalArmed = false;
        if (originalId == null) source.permissionMode = null;
        if (draft == source && _text.text == text) _text.clear();
        if (!queue && (originalId ?? createdId) == chat.sessionId) {
          widget.onSend();
        }
      }
    } catch (error) {
      if (mounted && (originalId ?? createdId) == chat.sessionId) {
        _notice(context, '$error');
      }
    } finally {
      if (originalId == null) state.removeListener(observeCreation);
      if (mounted && !success && createdId != null && source.text == text) {
        final target = widget.draftOf(createdId!);
        if (target.text.isEmpty && target.files.isEmpty) {
          target.files.addAll(files);
          target.commands.addAll(source.commands);
          target.skills.addAll(source.skills);
          target.mentions.addAll(source.mentions);
          target.text = text;
          target.permissionMode = source.permissionMode;
          target.goalArmed = source.goalArmed;
          source.goalArmed = false;
          source.text = '';
          source.files.removeWhere(files.contains);
          source.skills.clear();
          source.commands.clear();
          source.mentions.clear();
          source.permissionMode = null;
          source.lead = false;
          if (draft == target) _text.text = text;
        }
      }
      if (mounted) setState(() => _submitting = false);
    }
  }

  bool get _hasGoal =>
      chat.sessionId != null &&
      _goalFrom(
        jsonMap(
          chat.sessions
              .where((s) => s['id'] == chat.sessionId)
              .firstOrNull?['metadata'],
        ),
      ).isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final c = oc(context);
    final compact = draft.goalArmed
        ? tr(context, '输入目标，发送后开始执行', 'Describe your goal, then send')
        : tr(context, '规划、构建或提问', 'Plan, build, or ask');
    final mode = _mode;
    final enabled =
        _hasContent &&
        !_submitting &&
        !_checkingGoal &&
        (!draft.goalArmed ||
            (!chat.busy &&
                _text.text.trim().isNotEmpty &&
                _text.text.length <= _goalLimit)) &&
        !chat.loading &&
        !_picking &&
        (!chat.busy || chat.sessionId != null);
    return PopScope(
      canPop: !_open,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _collapse();
      },
      child: TextFieldTapRegion(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_open)
              _Completions(
                chat: chat,
                draft: draft,
                controller: _text,
                maxHeight: math.max(54, math.min(270, widget.maxHeight - 186)),
                onSelect: _expand,
              ),
            AnimatedContainer(
              key: const ValueKey('mobile-composer'),
              duration: motionTime(context, _goalExitMs),
              curve: draft.goalArmed ? ocEase : Curves.easeInOutCubic,
              decoration: _raised(
                context,
                accent: draft.goalArmed ? c.primary : null,
              ),
              child: MotionSize(
                duration: _morph,
                curve: _ease,
                alignment: Alignment.bottomCenter,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_picking)
                      const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 8,
                        ),
                        child: LinearProgressIndicator(minHeight: 2),
                      ),
                    if (draft.files.isNotEmpty)
                      _AttachmentStrip(
                        files: draft.files,
                        onRemove: (file) {
                          setState(() => draft.files.remove(file));
                        },
                      ),
                    if (_open)
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: 52,
                          maxHeight: math.max(52, widget.maxHeight - 155),
                        ),
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final full = tr(
                              context,
                              r'规划、构建或提问。@ 提及，$ 技能，/ 命令',
                              r'Plan, build, or ask. @ to mention, $ for skills, / for commands',
                            );
                            final style = TextStyle(
                              color: c.fg,
                              height: 1.625,
                              fontSize: 16,
                            );
                            final measure =
                                TextPainter(
                                  text: TextSpan(text: full, style: style),
                                  maxLines: 1,
                                  textDirection: Directionality.of(context),
                                  textScaler: MediaQuery.textScalerOf(context),
                                )..layout(
                                  maxWidth: math.max(
                                    0,
                                    constraints.maxWidth - 24,
                                  ),
                                );
                            final hint =
                                draft.goalArmed || measure.didExceedMaxLines
                                ? compact
                                : full;
                            measure.dispose();
                            return TextField(
                              key: const ValueKey('chat-input'),
                              controller: _text,
                              focusNode: _focus,
                              textCapitalization: TextCapitalization.sentences,
                              textInputAction: TextInputAction.newline,
                              keyboardType: TextInputType.multiline,
                              minLines: 1,
                              maxLines: 16,
                              style: style,
                              textAlignVertical: TextAlignVertical.top,
                              onTapOutside: (_) {
                                if (_modal == 0) _collapse();
                              },
                              decoration: InputDecoration(
                                contentPadding: const EdgeInsets.fromLTRB(
                                  12,
                                  16,
                                  12,
                                  10,
                                ),
                                hint: _GoalLabel(
                                  draft.goalArmed,
                                  Text(
                                    hint,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  placeholder: true,
                                ),
                                hintMaxLines: 1,
                                hintStyle: style.copyWith(
                                  color: c.muted.withValues(alpha: .4),
                                ),
                                border: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                filled: false,
                                isDense: true,
                              ),
                            );
                          },
                        ),
                      ),
                    SizedBox(
                      height: 48,
                      child: Row(
                        children: [
                          const SizedBox(width: 4),
                          _Tap(
                            key: const ValueKey('chat-attach'),
                            height: 44,
                            label: tr(context, '添加附件', 'Add attachment'),
                            onTap: () => _hold(_attachments),
                            child: OcIcon('add-circle', size: 18, color: c.fg),
                          ),
                          if (_open) ...[
                            _Tap(
                              label: mode == 'auto'
                                  ? tr(context, '全部接受', 'Accept everything')
                                  : tr(context, '权限', 'Permissions'),
                              onTap: () => _hold(_permission),
                              child: OcIcon(
                                switch (mode) {
                                  'auto' => 'shield-check',
                                  'safety' => 'shield-star',
                                  _ => 'shield-user',
                                },
                                size: 18,
                                color: mode == 'auto'
                                    ? c.primary
                                    : mode == 'safety'
                                    ? c.success
                                    : c.fg,
                              ),
                            ),
                            if (_goalEnabled)
                              _GoalButton(
                                key: const ValueKey('chat-goal'),
                                armed: draft.goalArmed,
                                checking: _checkingGoal,
                                hasGoal: _hasGoal,
                                onTap: _submitting ? null : _goal,
                              ),
                            Expanded(
                              child: _GoalHint(
                                checking: _checkingGoal,
                                issue: _goalIssue,
                                onRetry: _goal,
                                armed: draft.goalArmed,
                                busy: chat.busy,
                                length: _text.text.length,
                              ),
                            ),
                          ] else
                            Expanded(
                              child: GestureDetector(
                                key: const ValueKey('chat-pill'),
                                onTap: _expand,
                                behavior: HitTestBehavior.opaque,
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Padding(
                                    padding: const EdgeInsets.only(
                                      left: 2,
                                      right: 6,
                                    ),
                                    child: Row(
                                      children: [
                                        if (draft.goalArmed)
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              right: 6,
                                            ),
                                            child: OcIcon(
                                              'target-fill',
                                              size: 16,
                                              color: c.primary,
                                            ),
                                          ),
                                        Expanded(
                                          child: Text(
                                            _text.text.trim().isEmpty
                                                ? compact
                                                : _text.text.replaceAll(
                                                    '\n',
                                                    ' ',
                                                  ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 16,
                                              color: _text.text.trim().isEmpty
                                                  ? c.muted.withValues(
                                                      alpha: .4,
                                                    )
                                                  : c.fg,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          _QueueBadge(chat: chat),
                          if (chat.busy)
                            _Tap(
                              height: 44,
                              width: 44,
                              label: tr(context, '停止生成', 'Stop generating'),
                              onTap: chat.stop,
                              child: _ActionDisc(
                                active: false,
                                bare: _hasContent,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: c.error,
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                  child: const SizedBox.square(dimension: 12),
                                ),
                              ),
                            ),
                          MotionFold(
                            _hasContent || _open && !chat.busy,
                            horizontal: true,
                            _Tap(
                              key: const ValueKey('chat-submit'),
                              height: 44,
                              width: 44,
                              label: chat.busy
                                  ? tr(context, '将消息加入队列', 'Queue message')
                                  : tr(context, '发送消息', 'Send message'),
                              onTap: enabled ? _send : null,
                              child: AnimatedScale(
                                scale: _submitting ? .72 : 1,
                                duration: motionTime(context, 130),
                                curve: ocEase,
                                child: _ActionDisc(
                                  active: enabled,
                                  child: OcIcon(
                                    chat.busy ? 'time' : 'arrow-up',
                                    size: 16,
                                    color: enabled
                                        ? _surface(context)
                                        : c.muted,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                      ),
                    ),
                    _ModelRow(chat: chat, hold: _hold),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QueueBadge extends StatelessWidget {
  const _QueueBadge({required this.chat});
  final ChatState chat;

  Future<void> _show(BuildContext context) async {
    final sid = chat.sessionId;
    final cancelling = <String>{};
    await _panel<void>(
      context,
      tr(context, '待发消息', 'Pending messages'),
      StatefulBuilder(
        builder: (ctx, update) => ListenableBuilder(
          listenable: chat,
          builder: (ctx, _) {
            final items = chat.queued;
            if (chat.sessionId != sid || items.isEmpty) {
              return Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  tr(ctx, '没有待发消息', 'No pending messages'),
                  style: TextStyle(color: oc(ctx).muted),
                ),
              );
            }
            return ListView.builder(
              shrinkWrap: true,
              itemCount: items.length,
              itemBuilder: (_, i) {
                final item = items[i];
                final id = str(item['id']);
                final payload = jsonMap(item['payload']);
                final files = rowsOf(payload['files']);
                final text = [
                  str(payload['text']),
                  for (final file in files)
                    str(file['name'], tr(ctx, '附件', 'Attachment')),
                ].where((s) => s.isNotEmpty).join('\n');
                return ListTile(
                  key: ValueKey(id),
                  leading: OcIcon('time', size: 16, color: oc(ctx).primary),
                  title: Text(
                    text,
                    style: TextStyle(fontSize: 15, color: oc(ctx).fg),
                  ),
                  trailing: TextButton(
                    onPressed: cancelling.contains(id)
                        ? null
                        : () async {
                            update(() => cancelling.add(id));
                            try {
                              await chat.cancelQueued(id);
                            } catch (error) {
                              if (context.mounted) _notice(context, '$error');
                            } finally {
                              if (ctx.mounted) {
                                update(() => cancelling.remove(id));
                              }
                            }
                          },
                    child: Text(tr(ctx, '撤回', 'Cancel')),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final count = chat.queued.length;
    final c = oc(context);
    return MotionFold(
      count > 0,
      horizontal: true,
      _Tap(
        key: const ValueKey('queue-badge'),
        width: 46,
        height: 44,
        label: tr(context, '待发消息 $count 条', '$count pending messages'),
        onTap: () => _show(context),
        child: Container(
          width: 43,
          height: 25,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: c.primary.withValues(alpha: .11),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              OcIcon('time', size: 14, color: c.primary),
              const SizedBox(width: 3),
              SizedBox(
                width: 16,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: MotionLabel(
                    count,
                    Text(
                      count > 99 ? '99+' : '${math.max(1, count)}',
                      style: TextStyle(
                        color: c.primary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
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

class _ActionDisc extends StatelessWidget {
  const _ActionDisc({
    required this.child,
    required this.active,
    this.bare = false,
  });
  final bool active;
  final bool bare;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = oc(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return AnimatedContainer(
      duration: motionTime(context, 185),
      width: 28,
      height: 28,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: bare
            ? Colors.transparent
            : active
            ? c.fg
            : c.fg.withValues(alpha: dark ? .09 : .07),
      ),
      child: child,
    );
  }
}

class _ModelRow extends StatelessWidget {
  const _ModelRow({required this.chat, required this.hold});
  final ChatState chat;
  final Future<void> Function(Future<void> Function()) hold;

  Future<void> _model(BuildContext context) async {
    final grouped = <String, List<Json>>{};
    for (final entry in chat.models) {
      grouped
          .putIfAbsent(
            str(entry['providerName'], str(entry['providerId'])),
            () => [],
          )
          .add(entry);
    }
    final model = await _pick<Json>(
      context,
      tr(context, '选择模型', 'Select model'),
      [
        for (final group in grouped.entries)
          for (final m in group.value)
            _Choice(
              m,
              str(m['name'], str(m['id'])),
              group: group.key,
              icon: modelIcon(
                str(m['id']),
                str(m['name']),
                fallback: _providerIcon(str(m['providerId'])),
              ),
              selected:
                  m['id'] == chat.modelId && m['providerId'] == chat.providerId,
            ),
      ],
      search: true,
      empty: tr(context, '没有可用模型', 'No models available'),
    );
    if (context.mounted && model != null) {
      chat.setModel(str(model['providerId']), str(model['id']));
    }
  }

  Future<void> _agent(BuildContext context) async {
    final value = await _pick<String>(
      context,
      tr(context, '选择智能体', 'Select agent'),
      [
        for (final row in chat.agents)
          _Choice(
            str(row['name']),
            _agentLabel(context, str(row['name'])),
            detail: str(row['description']),
            selected: row['name'] == chat.agent,
            icon: 'ai-agent',
          ),
      ],
      search: chat.agents.length > 7,
      empty: tr(context, '没有可用智能体', 'No agents available'),
    );
    if (context.mounted && value != null) chat.setAgent(value);
  }

  List<String> get _variants =>
      {'', ...chat.variants.where((v) => v != 'default')}.toList();

  Future<void> _variant(BuildContext context) async {
    final value = await _pick<String>(context, tr(context, '思考', 'Thinking'), [
      for (final variant in _variants)
        _Choice(
          variant,
          variant.isEmpty ? tr(context, '默认', 'Default') : variant,
          selected: variant == chat.variant,
          icon: 'brain',
        ),
    ]);
    if (context.mounted && value != null) chat.setVariant(value);
  }

  @override
  Widget build(BuildContext context) {
    final c = oc(context);
    final auto = chat.modelId == 'auto' || chat.providerId == 'auto';
    final model = _modelLabel(chat, chat.modelId, chat.providerId);
    final effort = chat.variant.isEmpty
        ? tr(context, '默认', 'default')
        : chat.variant.toLowerCase();
    final effortColor = switch (effort) {
      'medium' || 'high' => c.warning,
      'max' || 'xhigh' => c.error,
      _ => chat.variant.isEmpty ? c.muted : c.primary,
    };
    final agentColor = Color.lerp(
      c.muted,
      chat.agent == 'build' ? c.success : c.primary,
      .55,
    );
    const style = TextStyle(
      fontSize: 16,
      height: 1.4,
      fontWeight: FontWeight.w500,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: LayoutBuilder(
        builder: (context, box) => SizedBox(
          height: 36,
          child: Transform.translate(
            offset: const Offset(0, -3),
            child: Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: _Tap(
                          key: const ValueKey('chat-model'),
                          onTap: () => hold(() => _model(context)),
                          child: MotionLabel(
                            (chat.providerId, chat.modelId),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (chat.providerId.isNotEmpty && !auto) ...[
                                  OcIcon(
                                    modelIcon(
                                      chat.modelId,
                                      model,
                                      fallback: _providerIcon(chat.providerId),
                                    ),
                                    size: 16,
                                    color: c.fg,
                                  ),
                                  const SizedBox(width: 4),
                                ],
                                Flexible(
                                  child: Text(
                                    auto
                                        ? tr(context, '自动', 'Auto')
                                        : model.isEmpty
                                        ? tr(context, '选择模型', 'Select model')
                                        : model,
                                    overflow: TextOverflow.ellipsis,
                                    maxLines: 1,
                                    style: style.copyWith(
                                      color: c.fg.withValues(alpha: .8),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      MotionFold(
                        chat.variants.isNotEmpty && !auto,
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: box.maxWidth * .32,
                          ),
                          child: _Tap(
                            key: const ValueKey('chat-variant'),
                            onTap: () {
                              final values = _variants;
                              chat.setVariant(
                                values[(values.indexOf(chat.variant) + 1) %
                                    values.length],
                              );
                            },
                            onLongPress: () => hold(() => _variant(context)),
                            padding: const EdgeInsets.symmetric(horizontal: 7),
                            child: MotionLabel(
                              effort,
                              Text.rich(
                                TextSpan(
                                  style: style.copyWith(
                                    color: c.muted.withValues(alpha: .6),
                                  ),
                                  children: [
                                    const TextSpan(text: '/ '),
                                    TextSpan(
                                      text: effort,
                                      style: TextStyle(
                                        color: effortColor.withValues(
                                          alpha: .8,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ),
                        horizontal: true,
                      ),
                    ],
                  ),
                ),
                if (!auto) ...[
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: box.maxWidth * .32),
                    child: _Tap(
                      key: const ValueKey('chat-agent'),
                      onTap: () {
                        if (chat.agents.length <= 1) {
                          hold(() => _agent(context));
                          return;
                        }
                        final index = chat.agents.indexWhere(
                          (item) => item['name'] == chat.agent,
                        );
                        chat.setAgent(
                          str(
                            chat.agents[(index + 1) %
                                chat.agents.length]['name'],
                          ),
                        );
                      },
                      onLongPress: () => hold(() => _agent(context)),
                      child: MotionLabel(
                        chat.agent,
                        Text(
                          _agentLabel(context, chat.agent),
                          key: ValueKey(chat.agent),
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                          style: style.copyWith(
                            color: chat.agent.isEmpty ? c.muted : agentColor,
                          ),
                        ),
                        align: Alignment.centerRight,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// Match the mobile client's bundled provider marks, including model aliases.
String _providerIcon(String provider) {
  const bundled = {
    'anthropic',
    'bailian-coding-plan',
    'claude-code',
    'cline',
    'command-code',
    'cursor',
    'evroc',
    'exe-dev',
    'github-copilot',
    'gocode',
    'google',
    'kimi-for-coding',
    'llmapi',
    'llmapi-detailed',
    'lmstudio',
    'minimax-cn-coding-plan',
    'minimax-coding-plan',
    'nano-gpt',
    'ollama',
    'openai',
    'openrouter',
    'typesafe',
    'wafer.ai',
    'xai',
    'zai-coding-plan',
    'zhipuai-coding-plan',
  };
  final id = provider
      .trim()
      .toLowerCase()
      .replaceFirst(RegExp(r'^(models\.)?(provider\.)?'), '')
      .replaceAll(RegExp(r'\s+'), '-')
      .split(RegExp('[/:]'))
      .first;
  final key = switch (id) {
    'codex' || 'chatgpt' => 'openai',
    'claude' => 'anthropic',
    'claude-agent' => 'claude-code',
    'cline-pass' => 'cline',
    'gemini' => 'google',
    'evroc-ai' || 'evrocai' => 'evroc',
    'ollama-cloud' => 'ollama',
    'wafer-ai' || 'wafer' => 'wafer.ai',
    'copilot' => 'github-copilot',
    'glm' || 'zhipu-ai' => 'zhipuai-coding-plan',
    'grok' || 'x-ai' => 'xai',
    'kimi' || 'moonshotai' || 'moonshot-ai' => 'kimi-for-coding',
    'minimax' => 'minimax-coding-plan',
    'minimax-cn' => 'minimax-cn-coding-plan',
    'bailian' => 'bailian-coding-plan',
    'lm-studio' => 'lmstudio',
    'open-router' => 'openrouter',
    _ when id.startsWith('exe-') => 'exe-dev',
    _ when id.startsWith('gocode-') => 'gocode',
    _ => id,
  };
  if (bundled.contains(key)) return 'provider:$key';
  return switch (key) {
    'github' => 'github',
    'opencode' || 'opencode-go' => 'opencode',
    _ => 'ai-agent',
  };
}
