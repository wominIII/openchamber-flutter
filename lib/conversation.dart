import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show RenderProxySliver, RenderSliverList, SliverGeometry;
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:image_picker/image_picker.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:url_launcher/url_launcher.dart';

import 'back_navigation.dart';
import 'chat_state.dart';
import 'code_view.dart';
import 'data/chat_wire.dart' show Json, dataOf, jsonMap, millis, rowsOf, str;
import 'design.dart';

part 'conversation/controls.dart';
part 'conversation/draft.dart';
part 'conversation/starters.dart';
part 'conversation/goals.dart';
part 'conversation/composer.dart';
part 'conversation/completions.dart';
part 'conversation/attachments.dart';
part 'conversation/transcript.dart';
part 'conversation/requests.dart';

const _ease = Cubic(.3, .55, .05, 1);
const _morph = Duration(milliseconds: 255);
const _quick = Duration(milliseconds: 160);

/// The parent supplies the app bar, safe area and keyboard insets.
class Conversation extends StatelessWidget {
  const Conversation({super.key, required this.chat});

  final ChatState chat;

  @override
  Widget build(BuildContext context) =>
      _ConversationBody(key: ObjectKey(chat), chat: chat);
}

class _ConversationBody extends StatefulWidget {
  const _ConversationBody({super.key, required this.chat});
  final ChatState chat;

  @override
  State<_ConversationBody> createState() => _ConversationBodyState();
}

class _Draft {
  String text = '';
  List<Json> files = [];
  bool expanded = false;
  bool lead = false;
  bool goalArmed = false;
  String? permissionMode;
  final Map<String, String> skills = {};
  final Set<String> mentions = {};
  final Set<String> commands = {};
}

class _ConversationBodyState extends State<_ConversationBody> {
  final _composer = GlobalKey<_ComposerState>();
  final _timeline = GlobalKey<_TranscriptState>();
  final _drafts = <String?, _Draft>{};
  ChatState get chat => widget.chat;

  void _reply(String text) => _composer.currentState?.insert(text);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: chat,
    builder: (context, _) {
      final draft = _drafts.putIfAbsent(chat.sessionId, _Draft.new);
      return LayoutBuilder(
        builder: (context, constraints) {
          final height = constraints.maxHeight;
          final gap = (constraints.maxWidth * .025).clamp(12.0, 16.0);
          // A resizing Scaffold removes viewInsets from its body. The view
          // still reports IME visibility without applying those insets twice.
          final keyboard =
              View.of(context).viewInsets.bottom > 0 ||
              MediaQuery.viewInsetsOf(context).bottom > 0;
          // The shell contributes at least 16 logical pixels in addition to
          // the composer's padding. SafeArea already accounts for the inset.
          final view = View.of(context);
          final safe = view.padding.bottom / view.devicePixelRatio;
          final bottom = keyboard ? 12.0 : 16.0 + math.max(0.0, 16.0 - safe);
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 768),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTap: () =>
                          FocusManager.instance.primaryFocus?.unfocus(),
                      child: MotionEnter(
                        (chat.sessionId, chat.loading && chat.messages.isEmpty),
                        chat.sessionId == null
                            ? _Welcome(
                                chat: chat,
                                lead: draft.lead,
                                showStarters:
                                    !draft.expanded &&
                                    !keyboard &&
                                    !draft.goalArmed,
                                onStart: (token, id) =>
                                    _composer.currentState?.start(token, id),
                              )
                            : _Transcript(
                                key: _timeline,
                                chat: chat,
                                sessionId: chat.sessionId!,
                                gap: gap,
                                onReply: _reply,
                              ),
                      ),
                    ),
                  ),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: height),
                    child: SingleChildScrollView(
                      primary: false,
                      reverse: true,
                      padding: EdgeInsets.fromLTRB(gap, 0, gap, bottom),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (chat.error case final String error
                              when error.isNotEmpty)
                            _Failure(text: error, retry: chat.refresh),
                          if (chat.sessionId != null &&
                              (chat.permissions.isNotEmpty ||
                                  chat.questions.isNotEmpty))
                            _RequestDock(
                              chat: chat,
                              maxHeight: math.max(110, height * .53),
                            ),
                          if (chat.sessionId == null)
                            _DraftActions(
                              chat: chat,
                              lead: draft.lead,
                              onChange: (lead) =>
                                  setState(() => draft.lead = lead),
                            ),
                          _Composer(
                            key: _composer,
                            chat: chat,
                            draft: draft,
                            maxHeight: height,
                            keyboard: keyboard,
                            onExpand: (expanded) =>
                                setState(() => draft.expanded = expanded),
                            draftOf: (id) =>
                                _drafts.putIfAbsent(id, _Draft.new),
                            onSend: () => _timeline.currentState?.toEnd(),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

class _Failure extends StatelessWidget {
  const _Failure({required this.text, required this.retry});
  final String text;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) {
    final c = oc(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          OcIcon('error-warning', color: c.error, size: 16),
          const SizedBox(width: 8),
          Expanded(
            child: GestureDetector(
              onTap: () =>
                  _showDetails(context, tr(context, '错误', 'Error'), text),
              child: Text(
                text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: c.error),
              ),
            ),
          ),
          _Tap(
            label: tr(context, '重试', 'Retry'),
            onTap: retry,
            child: OcIcon('refresh', size: 16, color: c.muted),
          ),
        ],
      ),
    );
  }
}
