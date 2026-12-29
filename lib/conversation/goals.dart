part of '../conversation.dart';

const _goalLimit = 5000;
const _goalExitMs = 285;

// Let the outgoing label travel back towards the target. Keep its layout
// until the last frame, even when the new label has no text at all.
class _GoalLabel extends StatelessWidget {
  const _GoalLabel(this.value, this.child, {this.placeholder = false});
  final Object value;
  final Widget child;
  final bool placeholder;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return ClipRect(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: _goalExitMs),
        reverseDuration: const Duration(milliseconds: 215),
        switchInCurve: const Interval(.20, 1, curve: Curves.easeOutCubic),
        switchOutCurve: Curves.easeInOut,
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.centerLeft,
          children: [
            for (final old in previous)
              IgnorePointer(
                key: old.key,
                child: ExcludeSemantics(child: old),
              ),
            ?current,
          ],
        ),
        transitionBuilder: (item, animation) => AnimatedBuilder(
          animation: animation,
          child: item,
          builder: (_, child) {
            final t = animation.value;
            final out = animation.status == AnimationStatus.reverse;
            return Opacity(
              opacity: t,
              child: Transform.translate(
                offset: placeholder
                    ? Offset(0, (out ? -6 : 6) * (1 - t))
                    : Offset(-12 * (1 - t), 0),
                child: child,
              ),
            );
          },
        ),
        child: KeyedSubtree(key: ValueKey(value), child: child),
      ),
    );
  }
}

class _GoalButton extends StatelessWidget {
  const _GoalButton({
    super.key,
    required this.armed,
    required this.checking,
    required this.hasGoal,
    required this.onTap,
  });

  final bool armed, checking, hasGoal;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = oc(context);
    final engaged = checking || armed || hasGoal;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final label = checking
        ? tr(context, '正在检查目标，点按取消', 'Checking goal, tap to cancel')
        : armed
        ? tr(context, '取消目标模式', 'Turn off goal mode')
        : hasGoal
        ? tr(context, '管理会话目标', 'Manage session goal')
        : tr(context, '用下一条消息启动目标', 'Start a goal with the next message');
    return Semantics(
      toggled: armed || hasGoal,
      child: _Tap(
        width: 44,
        height: 48,
        label: label,
        onTap: onTap,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: engaged ? 1 : 0),
          duration: motionTime(context, engaged ? 420 : _goalExitMs),
          curve: engaged ? Curves.easeOutCubic : Curves.easeInOutCubic,
          builder: (context, t, _) {
            final pulse = math.sin(t * math.pi);
            final tint = Color.lerp(c.fg, c.primary, t)!;
            return Stack(
              alignment: Alignment.center,
              children: [
                if (engaged && t > 0 && t < 1)
                  Container(
                    width: 16 + 27 * t,
                    height: 16 + 27 * t,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: c.primary.withValues(alpha: .42 * pulse),
                        width: 1.5,
                      ),
                    ),
                  ),
                Container(
                  width: 22 + 9 * t,
                  height: 22 + 9 * t,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: c.primary.withValues(alpha: .12 * t),
                  ),
                  child: Transform.rotate(
                    angle: (engaged ? -.52 : .14) * pulse,
                    child: Transform.scale(
                      scale: 1 + (engaged ? .19 : -.13) * pulse,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          if (t < 1)
                            Opacity(
                              opacity: 1 - t,
                              child: OcIcon('target', size: 18, color: tint),
                            ),
                          if (t > 0)
                            Opacity(
                              opacity: t,
                              child: OcIcon(
                                'target-fill',
                                size: 18,
                                color: tint,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (!reduced)
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 140),
                    child: checking
                        ? SizedBox.square(
                            dimension: 30,
                            child: CircularProgressIndicator(
                              strokeWidth: 1.5,
                              color: c.primary,
                            ),
                          )
                        : null,
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

enum _GoalIssue { network, model }

class _GoalHint extends StatelessWidget {
  const _GoalHint({
    required this.checking,
    required this.issue,
    required this.onRetry,
    required this.armed,
    required this.busy,
    required this.length,
  });
  final bool checking, armed, busy;
  final _GoalIssue? issue;
  final VoidCallback onRetry;
  final int length;

  @override
  Widget build(BuildContext context) {
    final c = oc(context);
    if (issue != null) {
      final missing = issue == _GoalIssue.model;
      return Align(
        alignment: Alignment.centerLeft,
        child: Semantics(
          liveRegion: true,
          button: true,
          child: Tooltip(
            message: missing
                ? tr(
                    context,
                    '请登录模型提供商，或在「设置 → 会话」中选择小模型后重试。',
                    'Sign in to a provider or select a Small Model in Settings → Sessions, then retry.',
                  )
                : tr(context, '重新检查会话目标', 'Check the session goal again'),
            child: InkWell(
              key: const ValueKey('goal-retry'),
              onTap: onRetry,
              canRequestFocus: false,
              borderRadius: BorderRadius.circular(8),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Center(
                  widthFactor: 1,
                  child: Text(
                    missing
                        ? tr(context, '需设置小模型 · 重试', 'Set Small Model · Retry')
                        : tr(context, '检查失败 · 重试', 'Check failed · Retry'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: c.error, fontSize: 13),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    final label = checking
        ? tr(context, '检查中…', 'Checking…')
        : !armed
        ? ''
        : busy
        ? tr(context, '回复结束后可发送', 'Wait for reply')
        : tr(context, '目标模式', 'Goal mode');
    final count = armed && length > 0 && (!busy || length > _goalLimit);
    return LayoutBuilder(
      builder: (context, constraints) {
        final em = MediaQuery.textScalerOf(context).scale(13);
        final narrow = constraints.maxWidth < 11 * em;
        final title = narrow && count
            ? ''
            : narrow && busy && armed
            ? tr(context, '等待回复', 'Waiting')
            : label;
        return Align(
          alignment: Alignment.centerLeft,
          child: Semantics(
            liveRegion: true,
            label: title != label ? label : null,
            child: _GoalLabel(
              (checking, armed, busy && armed),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (title.isNotEmpty)
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: c.primary,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  if (count)
                    Flexible(
                      child: Padding(
                        padding: EdgeInsets.only(left: title.isEmpty ? 0 : 6),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '$length/$_goalLimit',
                            style: TextStyle(
                              fontSize: 12,
                              color: length > _goalLimit ? c.error : c.muted,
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
      },
    );
  }
}

Json _goalFrom(Json metadata) =>
    jsonMap(jsonMap(metadata['openchamber'])['goal']);

Future<Json> _readGoalMetadata(ChatState chat, String id) async {
  final response = jsonMap(
    dataOf(
      await chat.api.get(
        '/api/openchamber/sessions/${Uri.encodeComponent(id)}/metadata',
        query: _scope(chat),
      ),
    ),
  );
  if (response['metadata'] is! Map) {
    throw const FormatException('Missing session metadata');
  }
  return jsonMap(response['metadata']);
}

Future<void> _writeGoal(
  ChatState chat,
  String id,
  Json current,
  Json? patch,
) async {
  final result = jsonMap(
    dataOf(
      await chat.api.post(
        '/api/openchamber/sessions/${Uri.encodeComponent(id)}/metadata/compare-and-set',
        query: _scope(chat),
        body: {
          'expected': current,
          'patch': {
            'openchamber': {'goal': patch},
          },
        },
      ),
    ),
  );
  if (result['conflict'] != false || result['metadata'] is! Map) {
    throw StateError(
      'The session changed. Refresh it before updating this goal.',
    );
  }
}

Future<bool> _activateGoal(
  ChatState chat,
  String id,
  String objective,
  bool Function() current,
) async {
  final metadata = await _readGoalMetadata(chat, id);
  if (!current()) return false;
  if (_goalFrom(metadata).isNotEmpty) {
    throw StateError(
      'This session already has a goal. Open the goal controls to manage it.',
    );
  }
  final now = DateTime.now().millisecondsSinceEpoch;
  // Inline objectives are supported by OpenChamber and are committed with
  // the status in the same conditional write, avoiding stale file updates.
  await _writeGoal(chat, id, metadata, {
    'id':
        '${now.toRadixString(36)}${math.Random.secure().nextInt(2176782336).toRadixString(36).padLeft(6, '0')}',
    'objective': objective.trim(),
    'objectiveFile': false,
    'status': 'active',
    'tokenBudget': null,
    'tokensUsed': 0,
    'turnsUsed': 0,
    'blockedStreak': 0,
    'note': '',
    'statusReason': '',
    'lastAccountedMessageID': '',
    'createdAt': now,
    'updatedAt': now,
  });
  return current();
}

const _goalIntro = '''<system-reminder>
Goal mode is active. The user's message defines the objective. Work through it autonomously, check the results and continue until the objective is verified or further work needs the user's input. Respect the scope and do not take irreversible or external actions the objective does not request. Stop any background work you started that does not finish by itself. End your final reply in the user's language with four lines reporting what is done, how it was verified, what remains and what only the user can provide.
</system-reminder>''';

Future<void> _manageGoal(
  BuildContext context,
  ChatState chat,
  String id,
  Json metadata,
  String objective,
) async {
  final goal = _goalFrom(metadata);
  final path = chat.directory;
  bool current() =>
      context.mounted && chat.sessionId == id && chat.directory == path;
  final status = str(goal['status']);
  final active = status == 'active';
  final complete = status == 'complete';
  if (!current() || !context.mounted) return;
  final title = tr(context, '会话目标', 'Session Goal');
  final stateLabel = switch (status) {
    'active' => tr(context, '进行中', 'Active'),
    'complete' => tr(context, '已完成', 'Complete'),
    'paused' => tr(context, '已暂停', 'Paused'),
    'blocked' => tr(context, '受阻', 'Blocked'),
    'budgetLimited' => tr(context, '已达到预算上限', 'Budget reached'),
    _ => status,
  };
  final count =
      '${goal['tokensUsed'] ?? 0}${goal['tokenBudget'] == null ? '' : ' / ${goal['tokenBudget']}'}';
  final action = await _panel<String>(
    context,
    title,
    SingleChildScrollView(
      primary: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$stateLabel  ·  $count tokens',
              style: TextStyle(fontSize: 14, color: oc(context).muted),
            ),
            const SizedBox(height: 8),
            _Markdown(objective),
            const SizedBox(height: 12),
            if (str(goal['statusReason']).isNotEmpty)
              Text(str(goal['statusReason'])),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.end,
              children: [
                if (!active)
                  TextButton(
                    onPressed: () => Navigator.pop(context, 'clear'),
                    child: Text(
                      tr(context, '清除目标', 'Clear goal'),
                      style: TextStyle(color: oc(context).error),
                    ),
                  ),
                if (!complete)
                  OutlinedButton(
                    onPressed: () => Navigator.pop(context, 'complete'),
                    child: Text(tr(context, '标记为已完成', 'Mark complete')),
                  ),
                if (!complete)
                  FilledButton(
                    onPressed: () =>
                        Navigator.pop(context, active ? 'paused' : 'active'),
                    child: Text(
                      active
                          ? tr(context, '暂停', 'Pause')
                          : tr(context, '继续', 'Resume'),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
  if (!current() || action == null) return;
  await _writeGoal(
    chat,
    id,
    metadata,
    action == 'clear'
        ? null
        : {
            'status': action,
            'statusReason': switch (action) {
              'active' => 'resumed',
              'complete' => 'marked by user',
              _ => '',
            },
            'blockedStreak': 0,
            if (action == 'active') 'turnsUsed': 0,
            'updatedAt': DateTime.now().millisecondsSinceEpoch,
          },
  );
  if (!current()) return;
  if (action == 'paused' && chat.busy) await chat.stop();
  if (current()) await chat.refresh();
}
