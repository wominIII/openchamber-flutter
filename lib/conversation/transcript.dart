part of '../conversation.dart';

String _messageId(Json message) => str(message['info']?['id']);

// A reverse viewport naturally follows the latest text. For a short thread,
// place the single sliver at the top without shrink-wrapping the whole list.
class _TopAlignedHistory extends SingleChildRenderObjectWidget {
  const _TopAlignedHistory({required super.child});

  @override
  RenderProxySliver createRenderObject(BuildContext context) =>
      _HistoryLayout();
}

class _HistoryLayout extends RenderProxySliver {
  @override
  void performLayout() {
    super.performLayout();
    final result = geometry!;
    final gap = constraints.remainingPaintExtent - result.scrollExtent;
    if (gap > 0 &&
        constraints.scrollOffset == 0 &&
        result.scrollOffsetCorrection == null) {
      geometry = result.copyWith(paintOrigin: gap);
    }
  }
}

class _HistoryList extends SliverList {
  _HistoryList({
    required this.readingOffset,
    required super.itemCount,
    required super.findChildIndexCallback,
    required super.itemBuilder,
  }) : super.builder();

  final double Function() readingOffset;

  @override
  RenderSliverList createRenderObject(BuildContext context) => _ReadingList(
    childManager: context as SliverMultiBoxAdaptorElement,
    readingOffset: readingOffset,
  );
}

// In a reversed list, each row's top is its far edge measured from the bottom.
// Remember where it would be at scroll offset zero, so a drag or fling is
// never part of the correction.
class _ReadingList extends RenderSliverList {
  _ReadingList({required super.childManager, required this.readingOffset});

  final double Function() readingOffset;
  RenderBox? _anchor;
  double _top = 0;

  // Measure only the mounted rows through the reading position. Letting the
  // list recycle first can evict that position on a large streaming update.
  double _correctionFor(RenderBox anchor) {
    if (anchor.parent != this || firstChild == null) return 0;
    final start = childScrollOffset(firstChild!);
    if (start == null) return 0;
    final boxConstraints = constraints.asBoxConstraints();
    var top = constraints.viewportMainAxisExtent - start;
    for (var row = firstChild; row != null; row = childAfter(row)) {
      row.layout(boxConstraints, parentUsesSize: true);
      top -= paintExtentOf(row);
      if (row == anchor) return _top - top;
    }
    return 0;
  }

  @override
  void performLayout() {
    final previous = _anchor;
    _anchor = null;
    // The viewport applies this before painting, without interrupting the
    // current scroll activity. Do not move off the bottom while following.
    final offset = readingOffset();
    if (previous != null && offset > precisionErrorTolerance) {
      final delta = _correctionFor(previous);
      if (delta.abs() > precisionErrorTolerance) {
        geometry = SliverGeometry(
          scrollOffsetCorrection: math.max(-offset, delta),
        );
        return;
      }
    }

    super.performLayout();
    if (geometry!.scrollOffsetCorrection != null) return;
    for (var row = firstChild; row != null; row = childAfter(row)) {
      if (indexOf(row) == 0) continue; // Animated working indicator.
      final edge = childScrollOffset(row)! + paintExtentOf(row);
      if (edge > constraints.scrollOffset) {
        _anchor = row;
        _top = constraints.viewportMainAxisExtent - edge;
        break;
      }
    }
  }
}

class _Transcript extends StatefulWidget {
  const _Transcript({
    super.key,
    required this.sessionId,
    required this.chat,
    required this.gap,
    required this.onReply,
  });
  final String sessionId;
  final ChatState chat;
  final double gap;
  final ValueChanged<String> onReply;

  @override
  State<_Transcript> createState() => _TranscriptState();
}

class _TranscriptState extends State<_Transcript> {
  final _scroll = ScrollController(keepScrollOffset: false);
  Map<String, int> _indices = const {};
  final _atEnd = ValueNotifier(true);
  bool _older = false;
  bool _returning = false;
  String? _arriving;
  ChatState get chat => widget.chat;

  @override
  void initState() {
    super.initState();
    if (chat.sending && chat.messages.isNotEmpty) {
      _arriving = _messageId(chat.messages.last);
    }
    _scroll.addListener(_onScroll);
  }

  void _onScroll() {
    if (_scroll.hasClients) _atEnd.value = _scroll.offset < 56;
  }

  @override
  void didUpdateWidget(_Transcript oldWidget) {
    super.didUpdateWidget(oldWidget);
    _arriving = null;
    if (oldWidget.sessionId == widget.sessionId &&
        !chat.loading &&
        chat.messages.isNotEmpty) {
      final last = chat.messages.last;
      final id = _messageId(last);
      final role = jsonMap(last['info'])['role'];
      if (_readingOffset() <= precisionErrorTolerance &&
          (role == 'user' || role == 'assistant' && chat.busy) &&
          !_indices.containsKey(id) &&
          (_indices.isNotEmpty || chat.busy)) {
        _arriving = id;
      }
    }
    if (oldWidget.sessionId != widget.sessionId) {
      _older = false;
      if (_scroll.hasClients) _scroll.jumpTo(0);
      _atEnd.value = true;
    }
  }

  double _readingOffset() =>
      _returning || !_scroll.hasClients ? 0 : _scroll.offset;

  @override
  void dispose() {
    _scroll.dispose();
    _atEnd.dispose();
    super.dispose();
  }

  Future<void> toEnd() async {
    if (!_scroll.hasClients || _returning) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(0);
    } else {
      _returning = true;
      try {
        await _scroll.animateTo(0, duration: _morph, curve: _ease);
      } finally {
        _returning = false;
      }
    }
  }

  Future<void> _loadOlder() async {
    if (_older) return;
    final id = widget.sessionId;
    setState(() => _older = true);
    try {
      await chat.loadOlderMessages();
    } finally {
      if (mounted && widget.sessionId == id) setState(() => _older = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = oc(context);
    final messages = chat.messages;
    _indices = {
      for (var i = 0; i < messages.length; i++)
        _messageId(messages[i]): messages.length - i,
    };
    if (messages.isEmpty && chat.loading) return const _Skeleton();
    if (messages.isEmpty && !chat.busy) return const SizedBox.expand();
    return Stack(
      fit: StackFit.expand,
      children: [
        // Layout corrections change metrics without sending scroll events.
        NotificationListener<ScrollMetricsNotification>(
          onNotification: (notification) {
            if (notification.depth == 0) _onScroll();
            return false;
          },
          child: CustomScrollView(
            key: ValueKey(widget.sessionId),
            reverse: true,
            controller: _scroll,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              _TopAlignedHistory(
                child: SliverPadding(
                  padding: EdgeInsets.fromLTRB(widget.gap, 16, widget.gap, 10),
                  sliver: _HistoryList(
                    readingOffset: _readingOffset,
                    itemCount: messages.length + 2,
                    findChildIndexCallback: (key) =>
                        key is ValueKey<String> ? _indices[key.value] : null,
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        return MotionFold(chat.busy, const _Working());
                      }
                      if (index > messages.length) {
                        return chat.hasOlderMessages
                            ? Center(
                                child: TextButton(
                                  onPressed: _older ? null : _loadOlder,
                                  child: Text(
                                    _older
                                        ? tr(context, '正在加载…', 'Loading…')
                                        : tr(
                                            context,
                                            '加载更早的消息',
                                            'Load older messages',
                                          ),
                                  ),
                                ),
                              )
                            : const SizedBox.shrink();
                      }
                      final i = messages.length - index;
                      final id = _messageId(messages[i]);
                      final next = i + 1 < messages.length
                          ? jsonMap(messages[i + 1]['info'])
                          : null;
                      return _MessageCell(
                        key: ValueKey(id),
                        animate:
                            _arriving == id &&
                            !MediaQuery.disableAnimationsOf(context),
                        models: chat.models,
                        child: _Message(
                          message: messages[i],
                          chat: chat,
                          nextId: str(next?['id']),
                          terminal: next?['role'] != 'assistant',
                          streaming: index == 1 && chat.busy,
                          onReply: widget.onReply,
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
        Positioned(
          left: widget.gap,
          bottom: 8,
          child: ValueListenableBuilder<bool>(
            valueListenable: _atEnd,
            builder: (context, atEnd, _) => IgnorePointer(
              ignoring: atEnd,
              child: AnimatedOpacity(
                opacity: atEnd ? 0 : 1,
                duration: const Duration(milliseconds: 100),
                child: DecoratedBox(
                  decoration: _raised(context, radius: 18),
                  child: _Tap(
                    label: tr(context, '滚动到底部', 'Scroll to bottom'),
                    onTap: toEnd,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 36,
                          child: Center(
                            child: OcIcon(
                              'arrow-down',
                              size: 16,
                              color: c.muted,
                            ),
                          ),
                        ),
                        if (chat.busy)
                          Padding(
                            padding: const EdgeInsets.only(right: 10),
                            child: Text(
                              tr(context, '工作中…', 'Working…'),
                              style: TextStyle(fontSize: 13, color: c.muted),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Only a newly arrived bubble needs a ticker. Keep unchanged Markdown trees
/// mounted across deltas, and release them when the sliver evicts the row.
class _MessageCell extends StatefulWidget {
  const _MessageCell({
    super.key,
    required this.child,
    required this.models,
    required this.animate,
  });
  final _Message child;
  final List<Json> models;
  final bool animate;
  @override
  State<_MessageCell> createState() => _MessageCellState();
}

class _MessageCellState extends State<_MessageCell> {
  late _Message message = widget.child;
  late final bool entering = widget.animate;

  @override
  void didUpdateWidget(_MessageCell oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.child;
    if (!identical(next.message, message.message) ||
        oldWidget.models != widget.models ||
        next.terminal != message.terminal ||
        next.nextId != message.nextId ||
        next.streaming != message.streaming ||
        next.onReply != message.onReply) {
      message = next;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!entering) return message;
    final user = message.message['info']?['role'] == 'user';
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: motionTime(context, user ? 390 : 290),
      child: message,
      builder: (_, time, child) {
        final t = Curves.easeOutCubic.transform(time);
        final spring = Curves.easeOutBack.transform(time);
        return ClipRect(
          child: Align(
            alignment: user ? Alignment.bottomRight : Alignment.bottomLeft,
            heightFactor: user ? t : 1,
            child: Opacity(
              opacity: t,
              child: Transform.translate(
                offset: Offset(
                  (user ? 12 : -8) * (1 - t),
                  (user ? 26 : 12) * (1 - t),
                ),
                child: Transform.scale(
                  alignment: user ? Alignment.bottomRight : Alignment.topLeft,
                  scale: user ? .86 + .14 * spring : .985 + .015 * t,
                  child: child,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Working extends StatelessWidget {
  const _Working();
  @override
  Widget build(BuildContext context) {
    final c = oc(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          OcLogo(size: 18, animated: true, color: c.muted),
          const SizedBox(width: 7),
          Text(
            tr(context, '工作中…', 'Working…'),
            style: TextStyle(fontSize: 13, color: c.muted),
          ),
        ],
      ),
    );
  }
}

class _Skeleton extends StatelessWidget {
  const _Skeleton();
  @override
  Widget build(BuildContext context) {
    Widget block(double width, [bool circle = false]) => Container(
      width: width,
      height: circle ? 14 : 16,
      decoration: BoxDecoration(
        color: oc(context).fg.withValues(alpha: .055),
        borderRadius: BorderRadius.circular(circle ? 8 : 5),
      ),
    );
    return SingleChildScrollView(
      primary: false,
      padding: const EdgeInsets.fromLTRB(28, 36, 28, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < 3; i++) ...[
            for (var j = 0; j < (i == 0 ? 3 : 2); j++)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    block(14, true),
                    const SizedBox(width: 8),
                    block(j.isEven ? 96 : 80),
                    const SizedBox(width: 8),
                    Flexible(child: block(j.isEven ? 208 : 144)),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            block(i.isOdd ? 80 : 96),
            const SizedBox(height: 6),
            for (final width in [.92 - i * .04, .78 - i * .07])
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: FractionallySizedBox(
                  widthFactor: width,
                  child: block(double.infinity),
                ),
              ),
            const SizedBox(height: 34),
          ],
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.message,
    required this.chat,
    required this.terminal,
    required this.nextId,
    required this.streaming,
    required this.onReply,
  });
  final ChatState chat;
  final Json message;
  final bool terminal;
  final bool streaming;
  final String nextId;
  final ValueChanged<String> onReply;

  Future<void> _actions(
    BuildContext context,
    String text,
    bool user,
    Json info,
  ) async {
    final sid = chat.sessionId;
    final time = millis(jsonMap(info['time'])['created']);
    final clock = time > 0
        ? MaterialLocalizations.of(context).formatTimeOfDay(
            TimeOfDay.fromDateTime(DateTime.fromMillisecondsSinceEpoch(time)),
            alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
          )
        : '';
    final title = tr(context, '更多操作', 'More actions');
    final option = await _pick<String>(
      context,
      clock.isEmpty ? title : '$title  ·  $clock',
      [
        if (text.isNotEmpty) ...[
          _Choice(
            'copy',
            user
                ? tr(context, '复制消息', 'Copy message')
                : tr(context, '复制回答', 'Copy answer'),
            icon: 'file-copy',
          ),
          _Choice(
            'reply',
            tr(context, '引用回复', 'Quote reply'),
            icon: 'double-quotes-l',
          ),
          if (user)
            _Choice(
              'edit',
              tr(context, '重新编辑', 'Edit and resend'),
              icon: 'edit',
            ),
        ],
        if (!chat.loading && sid != null)
          _Choice(
            'fork',
            tr(context, '从此处分叉', 'Fork from here'),
            icon: 'git-branch',
          ),
        _Choice(
          'details',
          tr(context, '消息详情', 'Message details'),
          icon: 'information',
        ),
      ],
    );
    if (option == null || !context.mounted || sid != chat.sessionId) return;
    switch (option) {
      case 'copy':
        await _copy(context, text);
      case 'reply':
        onReply('${text.split('\n').map((line) => '> $line').join('\n')}\n\n');
      case 'edit':
        onReply(text);
      case 'details':
        await _showDetails(
          context,
          tr(context, '消息详情', 'Message details'),
          _pretty(info),
        );
      case 'fork':
        if (sid == null) return;
        try {
          final before = user ? str(info['id']) : nextId;
          final fork = jsonMap(
            dataOf(
              await chat.api.post(
                '/api/session/${Uri.encodeComponent(sid)}/fork',
                query: _scope(chat),
                body: {if (before.isNotEmpty) 'before': before},
              ),
            ),
          );
          if (!context.mounted || chat.sessionId != sid) return;
          final id = str(fork['id']);
          if (id.isEmpty) throw const FormatException('Missing session id');
          await chat.selectSession(id, str(fork['directory'], chat.directory));
          if (user &&
              chat.sessionId == id &&
              chat.error == null &&
              text.isNotEmpty) {
            onReply(text);
          }
        } catch (error) {
          if (context.mounted) _notice(context, '$error');
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = oc(context);
    final info = jsonMap(message['info']);
    final user = info['role'] == 'user';
    final parts = (message['parts'] as List? ?? const [])
        .whereType<Json>()
        .where(
          (p) =>
              p['ignored'] != true &&
              p['synthetic'] != true &&
              p['hidden'] != true,
        )
        .toList();
    final text = parts
        .where((p) => p['type'] == 'text')
        .map((part) => str(part['text']))
        .join('\n\n')
        .trim();
    final files = parts.where((p) => p['type'] == 'file').toList();
    final more = _Tap(
      label: tr(context, '更多操作', 'More actions'),
      onTap: () => _actions(context, text, user, info),
      child: OcIcon('more', size: 14, color: c.muted),
    );
    if (user) {
      if (text.isEmpty && files.isEmpty) return const SizedBox.shrink();
      return LayoutBuilder(
        builder: (context, constraints) => Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Container(
                constraints: BoxConstraints(
                  maxWidth: constraints.maxWidth * .85,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: c.elevated,
                  border: Border.all(color: c.primary.withValues(alpha: .05)),
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(12),
                    topRight: Radius.circular(12),
                    bottomLeft: Radius.circular(12),
                    bottomRight: Radius.circular(4),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (files.isNotEmpty) _AttachmentStrip(files: files),
                    if (files.isNotEmpty && text.isNotEmpty)
                      const SizedBox(height: 8),
                    if (text.isNotEmpty)
                      SelectableText(
                        text,
                        style: TextStyle(
                          fontSize: 16,
                          height: 1.625,
                          color: c.fg.withValues(alpha: .9),
                        ),
                      ),
                  ],
                ),
              ),
              SizedBox(height: 44, child: more),
            ],
          ),
        ),
      );
    }
    final content = <Widget>[];
    for (final part in parts) {
      switch (part['type']) {
        case 'text':
          final value = str(part['text']).trim();
          final report = _backgroundTrace(context, value, info);
          if (report != null) {
            content.add(
              _Trace(
                key: ValueKey(part['id'] ?? content.length),
                part: report,
                streaming: false,
              ),
            );
          } else if (value.isNotEmpty) {
            content.add(
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: _Markdown(value),
              ),
            );
          }
        case 'reasoning':
          final body = _thoughtText(part);
          final time = jsonMap(part['time']);
          final running =
              streaming &&
              time['end'] == null &&
              time['completed'] == null &&
              jsonMap(info['time'])['completed'] == null &&
              identical(part, parts.last);
          final duration = _duration(time);
          if (body.isNotEmpty || running || duration.isNotEmpty) {
            content.add(
              _Thought(
                key: ValueKey(str(part['id'], 'thought:${content.length}')),
                text: body,
                running: running,
                duration: duration,
              ),
            );
          }
        case 'tool':
          content.add(
            _Trace(
              key: ValueKey(
                str(part['id'], str(part['callID'], '${content.length}')),
              ),
              part: part,
              streaming: streaming,
            ),
          );
        case 'file':
          content.add(
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: _FileTile(file: part),
            ),
          );
        case 'patch':
          final paths = part['files'];
          if (paths is List) {
            content.add(
              Wrap(
                spacing: 6,
                runSpacing: 5,
                children: [
                  for (final p in paths)
                    Chip(
                      avatar: const OcIcon('file-edit', size: 14),
                      label: Text(
                        _nameOf('$p'),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
              ),
            );
          }
        case 'compaction' || 'retry' || 'subtask':
          final title = switch (part['type']) {
            'compaction' => tr(context, '已压缩对话', 'Conversation compacted'),
            'retry' => tr(context, '正在重试…', 'Retrying…'),
            _ => str(part['description'], str(part['agent'])),
          };
          content.add(
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                title,
                style: TextStyle(fontSize: 14, color: c.muted),
              ),
            ),
          );
      }
    }
    if (info['error'] != null) {
      final error = jsonMap(info['error']);
      final details = str(
        jsonMap(error['data'])['message'],
        str(error['message'], str(error['name'], _pretty(info['error']))),
      );
      content.add(
        Container(
          margin: const EdgeInsets.symmetric(vertical: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: c.error.withValues(alpha: .07),
            borderRadius: BorderRadius.circular(12),
          ),
          child: SelectableText(
            details,
            style: TextStyle(fontSize: 14, color: c.error),
          ),
        ),
      );
    }
    if (content.isEmpty) return const SizedBox.shrink();
    if (terminal &&
        (!streaming || jsonMap(info['time'])['completed'] != null)) {
      final provider = str(info['providerID']);
      final model = _modelLabel(chat, str(info['modelID']), provider);
      final agent = str(info['agent']);
      final elapsed = _duration(jsonMap(info['time']));
      final facts = [
        if (model.isNotEmpty)
          '$model${str(info['variant']).isEmpty ? '' : ' / ${info['variant']}'}',
        if (agent.isNotEmpty) _agentLabel(context, agent),
        if (elapsed.isNotEmpty) elapsed,
      ];
      content.add(
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 4),
          child: Row(
            children: [
              if (model.isNotEmpty) ...[
                OcIcon(
                  modelIcon(
                    str(info['modelID']),
                    model,
                    fallback: _providerIcon(provider),
                  ),
                  size: 13,
                  color: c.muted,
                ),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(
                  facts.join('  ·  '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, color: c.muted),
                ),
              ),
              more,
            ],
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: content,
    );
  }
}

String _duration(Json time) {
  final start = millis(time['start'] ?? time['created']);
  final end = millis(time['end'] ?? time['completed']);
  if (end < start || start <= 0) return '';
  final diff = Duration(milliseconds: end - start);
  if (diff.inSeconds == 0) return '${diff.inMilliseconds}ms';
  return '${diff.inMinutes > 0 ? '${diff.inMinutes}m ' : ''}${diff.inSeconds % 60}s';
}

String _pretty(Object? value) => switch (value) {
  null => '',
  String text => text,
  _ => const JsonEncoder.withIndent('  ').convert(value),
};

class _CodeBuilder extends MarkdownElementBuilder {
  @override
  Widget visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) {
    final code = element.children?.whereType<md.Element>().firstOrNull;
    final hint = code?.attributes['class']?.replaceFirst('language-', '') ?? '';
    return CodeCard(element.textContent, hint: hint);
  }
}

class _Markdown extends StatelessWidget {
  const _Markdown(this.data, {this.compact = false});
  final String data;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = oc(context);
    final base = TextStyle(
      fontSize: compact ? 14 : 16,
      height: 1.625,
      color: compact ? c.muted : c.fg.withValues(alpha: .9),
    );
    final heading = base.copyWith(fontWeight: FontWeight.w600, height: 1.35);
    return MarkdownBody(
      data: data,
      builders: {'pre': _CodeBuilder()},
      selectable: true,
      softLineBreak: true,
      fitContent: true,
      styleSheet: MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
        p: base,
        listBullet: base,
        tableBody: base.copyWith(fontSize: 14),
        tableHead: heading.copyWith(fontSize: 14),
        h1: heading.copyWith(fontSize: 24),
        h2: heading.copyWith(fontSize: 20),
        h3: heading.copyWith(fontSize: 18),
        h4: heading,
        h5: heading,
        h6: heading,
        blockSpacing: compact ? 6 : 11,
        listIndent: 22,
        a: TextStyle(
          color: c.primary,
          decoration: TextDecoration.underline,
          decorationColor: c.primary.withValues(alpha: .5),
        ),
        code: TextStyle(
          fontSize: compact ? 13 : 14,
          height: 1.55,
          fontFamily: 'monospace',
          color: c.fg,
          backgroundColor: c.tile,
        ),
        codeblockDecoration: const BoxDecoration(),
        blockquote: base.copyWith(color: c.muted),
        blockquotePadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 4,
        ),
        blockquoteDecoration: BoxDecoration(
          border: Border(left: BorderSide(color: c.edge, width: 3)),
        ),
        tableBorder: TableBorder.all(color: c.edge),
        tableCellsPadding: const EdgeInsets.symmetric(
          horizontal: 8,
          vertical: 6,
        ),
      ),
      onTapLink: (text, href, title) {
        if (href != null) {
          _openLink(context, href, title.isNotEmpty ? title : text);
        }
      },
      imageBuilder: (uri, title, alt) => _FileTile(
        file: {
          'filename': alt ?? title ?? tr(context, '图片', 'Image'),
          'url': uri.toString(),
          'mime': 'image/*',
        },
      ),
    );
  }
}

// Match only a complete system envelope. The command is raw shell text and
// may contain quotes, newlines and redirections, so it isn't XML.
final _report = RegExp(
  r'^<(background-result|shell|subagent)\b([^>]*?\bcommand="[\s\S]*?"(?=>\r?\n)|[^>]*)>([\s\S]*)</\1>$',
);
final _reportField = RegExp(r'\b(kind|state)="([^"]+)"');

Json? _backgroundTrace(BuildContext context, String text, Json info) {
  if (!text.startsWith('<') || info['role'] == 'user') return null;
  final match = _report.firstMatch(text);
  if (match == null) return null;
  final attrs = match[2]!;
  final split = attrs.indexOf('command="');
  final fields = {
    for (final field in _reportField.allMatches(
      split < 0 ? attrs : attrs.substring(0, split),
    ))
      field[1]: field[2],
  };
  final kind = match[1] == 'background-result' ? fields['kind'] : match[1];
  if (!const {'shell', 'subagent', 'codemode', 'video'}.contains(kind)) {
    return null;
  }
  final metadata = jsonMap(info['metadata']);
  final body = match[3]!.trim();
  final command = split < 0 || !attrs.endsWith('"') || attrs.length <= split + 9
      ? ''
      : attrs.substring(split + 9, attrs.length - 1);
  final state = fields['state'] ?? metadata['state'];
  final failed =
      state == 'error' ||
      state == 'failed' ||
      metadata['timeout'] == true ||
      metadata['signal'] != null ||
      (metadata['exit'] is num && metadata['exit'] != 0);
  final label = failed
      ? tr(context, '执行失败', 'Failed')
      : switch (state) {
          'completed' => tr(context, '已完成', 'Completed'),
          'cancelled' => tr(context, '已取消', 'Cancelled'),
          _ => tr(context, '后台结果', 'Background result'),
        };
  return {
    'tool': kind,
    'state': {
      'status': failed ? 'error' : 'completed',
      'title': [
        label,
        if (str(info['description']).isNotEmpty) str(info['description']),
      ].join(' · '),
      if (command.isNotEmpty) 'raw': command,
      'output': body,
    },
  };
}

// Some providers send a placeholder or serialized timing data before the
// first piece of display text. Never treat those as an expandable message.
final _thoughtPlaceholder = RegExp(
  r'^(?:thinking|timing|reasoning|思考中|正在思考|\[redacted\])[.…。\s]*$',
  caseSensitive: false,
);

String _thoughtText(Json part) {
  var text = str(part['text'], str(part['content'])).trim();
  if (text.isEmpty) return '';
  if (text.startsWith('{') && text.endsWith('}') && text.contains('"timing"')) {
    try {
      final value = jsonMap(jsonDecode(text));
      if (value.containsKey('timing') &&
          value.keys.every(
            const {'timing', 'time', 'text', 'content', 'summary'}.contains,
          )) {
        text = str(
          value['text'],
          str(value['content'], str(value['summary'])),
        ).trim();
      }
    } on FormatException {
      // An incomplete stream or an ordinary code example is still readable.
    }
  }
  final body = text.replaceAll(RegExp(r'^> ?', multiLine: true), '').trim();
  return _thoughtPlaceholder.hasMatch(body) ? '' : body;
}

class _Thought extends StatefulWidget {
  const _Thought({
    super.key,
    required this.text,
    required this.duration,
    required this.running,
  });
  final String text, duration;
  final bool running;

  @override
  State<_Thought> createState() => _ThoughtState();
}

class _ThoughtState extends State<_Thought> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final c = oc(context);
    final available = widget.text.isNotEmpty;
    final open = _open && available;
    final title = widget.running
        ? tr(context, '思考中', 'Thinking…')
        : tr(context, '思考', 'Thinking');
    final first = widget.text.indexOf('\n');
    final summary = widget.text
        .substring(0, first < 0 ? null : first)
        .replaceAll(RegExp(r'[*#`]'), '')
        .trim();
    final tint = widget.running
        ? c.primary
        : open
        ? c.fg
        : c.muted;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: available,
          expanded: available ? open : null,
          child: InkWell(
            onTap: available ? () => setState(() => _open = !_open) : null,
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              height: 38,
              child: Row(
                children: [
                  OcIcon('brain-ai-3', size: 15, color: tint),
                  const SizedBox(width: 7),
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 14,
                      color: tint,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: AnimatedOpacity(
                      duration: motionTime(context, 170),
                      opacity: open ? 0 : 1,
                      child: Text(
                        summary,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: c.muted),
                      ),
                    ),
                  ),
                  if (widget.duration.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: Text(
                        widget.duration,
                        style: TextStyle(fontSize: 12, color: c.muted),
                      ),
                    ),
                  if (available) ...[
                    const SizedBox(width: 5),
                    AnimatedRotation(
                      turns: open ? .25 : 0,
                      duration: motionTime(context, 250),
                      curve: ocEase,
                      child: OcIcon('arrow-right-s', size: 16, color: c.muted),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        MotionFold(
          open,
          Container(
            margin: const EdgeInsets.fromLTRB(7, 0, 2, 10),
            padding: const EdgeInsets.fromLTRB(14, 1, 2, 4),
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  color: widget.running
                      ? c.primary.withValues(alpha: .48)
                      : c.muted.withValues(alpha: .28),
                  width: 1.5,
                ),
              ),
            ),
            width: double.infinity,
            child: _Markdown(widget.text, compact: true),
          ),
        ),
      ],
    );
  }
}

class _Trace extends StatefulWidget {
  const _Trace({super.key, required this.part, required this.streaming});
  final Json part;
  final bool streaming;
  @override
  State<_Trace> createState() => _TraceState();
}

class _TraceState extends State<_Trace> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final c = oc(context);
    final part = widget.part;
    final state = jsonMap(part['state']);
    final running =
        widget.streaming &&
        const ['pending', 'running', 'streaming'].contains(state['status']);
    final error = state['status'] == 'error';
    final input = jsonMap(state['input']);
    final tool = str(part['tool'], str(part['name'], 'Tool'));
    final icon = switch (tool) {
      'bash' || 'shell' || 'powershell' => 'terminal-box',
      'read' => 'book-open',
      'edit' || 'write' || 'apply_patch' => 'file-edit',
      'grep' || 'glob' || 'search' => 'search',
      'webfetch' || 'websearch' => 'global',
      'task' => 'ai-agent',
      'todowrite' || 'todoread' => 'list-check-2',
      'skill' => 'book',
      _ => 'tools',
    };
    final title = tool.replaceFirstMapped(
      RegExp('^[a-z]'),
      (m) => m[0]!.toUpperCase(),
    );
    final summary = str(
      state['title'],
      [
            for (final key in [
              'description',
              'filePath',
              'command',
              'pattern',
              'url',
              'name',
              'path',
            ])
              if (str(input[key]).isNotEmpty) str(input[key]),
          ].firstOrNull ??
          '',
    );
    final duration = _duration(jsonMap(state['time']));
    final tint = error
        ? c.error
        : running
        ? c.primary
        : c.muted;
    List<Widget> sections() {
      final parts = <Widget>[];
      void add(
        String label,
        Object? value, {
        String hint = '',
        bool error = false,
      }) {
        final text = _pretty(value);
        if (text.isEmpty) return;
        if (parts.isNotEmpty) parts.add(const SizedBox(height: 8));
        parts.add(
          CodeCard(
            text,
            key: ValueKey(label),
            label: label,
            hint: value is String ? hint : 'json',
            error: error,
          ),
        );
      }

      final file = str(input['filePath'], str(input['path']));
      final other = Map<String, dynamic>.of(input);
      final command =
          other.remove('command') ?? (input.isEmpty ? state['raw'] : null);
      add(
        tr(context, '命令', 'Command'),
        command,
        hint: tool == 'shell' ? 'bash' : tool,
      );
      add(tr(context, '补丁', 'Patch'), other.remove('patchText'), hint: 'diff');
      for (final field in ['content', 'oldString', 'newString']) {
        if (other[field] is String) {
          add(
            field == 'content'
                ? tr(context, '内容', 'Contents')
                : field == 'oldString'
                ? tr(context, '修改前', 'Before')
                : tr(context, '修改后', 'After'),
            other.remove(field),
            hint: file,
          );
        }
      }
      if (other.isNotEmpty) add(tr(context, '参数', 'Input'), other);
      add(tr(context, '输出', 'Output'), state['output'], hint: file);
      add(tr(context, '错误', 'Error'), state['error'], error: true);
      add(
        tr(context, '变更', 'Changes'),
        jsonMap(state['metadata'])['diff'],
        hint: 'diff',
      );
      if (parts.isEmpty) add(tr(context, '详情', 'Details'), state);
      if (state['attachments'] is List) {
        parts.add(_AttachmentStrip(files: rowsOf(state['attachments'])));
      }
      return parts;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: _open,
          child: InkWell(
            onTap: () => setState(() => _open = !_open),
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              height: 36,
              child: Row(
                children: [
                  if (running && !MediaQuery.disableAnimationsOf(context))
                    SizedBox.square(
                      dimension: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.5,
                        color: tint,
                      ),
                    )
                  else
                    MotionLabel(
                      _open,
                      OcIcon(
                        _open ? 'arrow-down-s' : icon,
                        size: 14,
                        color: tint,
                      ),
                    ),
                  const SizedBox(width: 6),
                  Flexible(
                    flex: 2,
                    child: Text(
                      title,
                      style: TextStyle(
                        fontSize: 14,
                        color: tint,
                        fontWeight: FontWeight.w500,
                      ),
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    flex: 5,
                    child: Text(
                      summary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, color: c.muted),
                    ),
                  ),
                  if (duration.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: Text(
                        duration,
                        style: TextStyle(fontSize: 12, color: c.muted),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        MotionFold(
          _open,
          Builder(
            builder: (context) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: sections(),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
