import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'chat_state.dart';
import 'design.dart';

/// Only a phase and locale cross the platform channel, never prompt or tool data.
class TaskCapsule {
  static const channel = OptionalMethodChannel('dev.openchamber/task_capsule');
  bool chinese = false;
  (String, bool)? _published;

  static bool _completed(Object? time) =>
      time is Map && (time['completed'] != null || time['end'] != null);

  static String? _stage(ChatState? chat) {
    if (chat == null || !chat.locallyStarted || !chat.busy) return null;
    if (chat.reconnecting) return 'reconnecting';
    if (chat.permissions.isNotEmpty) return 'permission';
    if (chat.questions.isNotEmpty) return 'question';
    final message = chat.localTaskMessage;
    final info = message?['info'];
    final parts = message?['parts'];
    if (info is Map &&
        info['role'] == 'assistant' &&
        !_completed(info['time']) &&
        parts is List) {
      final part = parts.lastOrNull;
      if (part is Map) {
        switch (part['type']) {
          case 'tool':
            if (part['state'] case {
              'status': 'pending' || 'running' || 'streaming',
            }) {
              return 'tools';
            }
          case 'reasoning':
            if (!_completed(part['time'])) {
              return 'thinking';
            }
          case 'text':
            return 'writing';
        }
      }
    }
    return 'working';
  }

  void sync(ChatState? chat) {
    final stage = _stage(chat);
    final next = stage == null ? null : (stage, chinese);
    if (_published == next) return;
    _published = next;
    unawaited(_send(next));
  }

  Future<void> _send((String, bool)? next) async {
    try {
      await channel.invokeMethod<void>('update', {
        'stage': next?.$1,
        'zh': chinese,
      });
    } on PlatformException {
      // Notification restrictions must not interrupt the underlying task.
      if (_published == next) _published = null;
    }
  }
}

class TaskCapsuleSettings extends StatefulWidget {
  const TaskCapsuleSettings({super.key});

  @override
  State<TaskCapsuleSettings> createState() => _TaskCapsuleSettingsState();
}

class _TaskCapsuleSettingsState extends State<TaskCapsuleSettings> {
  Map<String, bool>? _state;
  bool _pending = false;
  bool _denied = false;
  String? _feedback;
  late final AppLifecycleListener _lifecycle;
  bool get _chinese => Localizations.localeOf(context).languageCode == 'zh';

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: () => _run('status'));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_state == null) unawaited(_run('status'));
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _run(String method) async {
    if (_pending) return;
    setState(() {
      _pending = true;
      _feedback = null;
    });
    const channel = TaskCapsule.channel;
    final args = {'zh': _chinese};
    try {
      if (method == 'settings') {
        if (await channel.invokeMethod<bool>(method, args) != true && mounted) {
          _feedback = tr(
            context,
            '请在系统设置中打开应用通知',
            'Open notifications in system settings.',
          );
        }
        return;
      }
      final preview = method == 'preview';
      if (preview) {
        final posted = await channel.invokeMethod<bool>('preview', args);
        if (posted == true) {
          await Future<void>.delayed(const Duration(milliseconds: 850));
        }
        if (!mounted) return;
      }
      final state = await channel.invokeMapMethod<String, bool>(
        preview ? 'status' : method,
        args,
      );
      if (!mounted || state == null) return;
      _state = state;
      if (method == 'enable') _denied = state['allowed'] != true;
      if (state['allowed'] == true || method == 'disable') _denied = false;
      if (preview) {
        _feedback = switch (state) {
          {'busy': true} => tr(
            context,
            '正在跟踪当前任务，测试不会替换它。',
            'Finish the current task before testing.',
          ),
          {'promoted': true} => tr(
            context,
            '系统已将测试通知设为实时活动，请查看屏幕顶部。',
            'Test notification promoted. Check the status bar.',
          ),
          {'testing': true} => tr(
            context,
            '测试通知已发出，系统暂未显示为实时活动。',
            'Test posted. The system has not promoted it yet.',
          ),
          _ => tr(
            context,
            '未检测到测试通知，请检查通知权限。',
            'No test notification detected. Check permissions.',
          ),
        };
      }
    } on PlatformException {
      if (mounted) {
        _feedback = tr(
          context,
          '无法更新，请检查系统通知设置。',
          'Check system notification settings.',
        );
      }
    } finally {
      if (mounted) setState(() => _pending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    if (state == null) return const SizedBox.shrink();
    final enabled = state['enabled'] == true;
    final allowed = state['allowed'] == true;
    final detail = _denied || enabled && !allowed
        ? tr(
            context,
            '请先允许 OpenChamber 发送通知。',
            'Allow OpenChamber to post notifications.',
          )
        : enabled && state['promotion'] != true
        ? tr(
            context,
            '系统未允许实时活动，目前只显示普通通知。',
            'Live Updates are off in system settings. Only regular notifications are available.',
          )
        : tr(
            context,
            '仅显示本机发起的任务进度，不显示聊天内容。',
            'Track tasks you start here. Only the stage is shown, never chat content.',
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile.adaptive(
          key: const ValueKey('task-capsule'),
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          title: Text(tr(context, '任务胶囊 · 流体云', 'Task capsule · Live Updates')),
          subtitle: Text(detail),
          value: enabled,
          onChanged: _pending
              ? null
              : (value) => _run(value ? 'enable' : 'disable'),
        ),
        if (enabled || _denied)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Wrap(
              children: [
                if (enabled && allowed)
                  TextButton.icon(
                    onPressed: _pending ? null : () => _run('preview'),
                    icon: const OcIcon('notification-3', size: 16),
                    label: Text(tr(context, '测试 8 秒', 'Test for 8s')),
                  ),
                TextButton(
                  onPressed: _pending ? null : () => _run('settings'),
                  child: Text(tr(context, '系统设置', 'System settings')),
                ),
              ],
            ),
          ),
        if (_feedback != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Text(
              _feedback!,
              style: TextStyle(color: oc(context).muted, fontSize: 13),
            ),
          ),
      ],
    );
  }
}
