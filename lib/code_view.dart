import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'code_syntax.dart';
import 'back_navigation.dart';
import 'design.dart';

class CodeView extends StatefulWidget {
  const CodeView(
    this.text, {
    super.key,
    this.hint = '',
    this.wrap = false,
    this.limit,
  });
  final String text, hint;
  final bool wrap;
  final int? limit;
  @override
  State<CodeView> createState() => _CodeViewState();
}

class _CodeViewState extends State<CodeView> {
  late List<String> lines;
  late String language;
  late int columns;
  final cache = <(int, bool), List<List<TextSpan>>>{};
  void _read() {
    cache.clear();
    language = codeLanguage(widget.hint, widget.text);
    final split = LineSplitter.split(widget.text);
    lines = (widget.limit == null ? split : split.take(widget.limit!)).toList();
    columns = 0;
    for (final line in lines) {
      var count = 0;
      for (final unit in line.codeUnits) {
        count += unit == 9
            ? 8
            : unit >= 0x2e80
            ? 2
            : 1;
      }
      columns = max(columns, count);
    }
  }

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void didUpdateWidget(CodeView old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text ||
        old.hint != widget.hint ||
        old.limit != widget.limit) {
      _read();
    }
  }

  List<TextSpan>? _tokens(int i, bool dark) {
    if (language == 'text' || language == 'diff') return null;
    const batch = 48;
    final start = i ~/ batch * batch;
    final rows = cache.putIfAbsent((start, dark), () {
      return highlightLines(
        lines.sublist(start, min(lines.length, start + batch)),
        language,
        dark,
      );
    });
    if (cache.length > 12) cache.remove(cache.keys.first);
    return rows.isEmpty ? null : rows[i - start];
  }

  @override
  Widget build(BuildContext context) {
    final c = oc(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final style = TextStyle(
      fontFamily: 'monospace',
      fontSize: 13,
      height: 1.62,
      color: c.fg,
    );
    final em = MediaQuery.textScalerOf(context).scale(13);
    final gutter = lines.length.toString().length * em * .65 + 20;
    Widget row(int i) {
      final line = lines[i];
      final tint = language == 'diff'
          ? (line.startsWith('@@') ||
                    line.startsWith('+++ ') ||
                    line.startsWith('--- ')
                ? c.primary
                : line.startsWith('+')
                ? c.success
                : line.startsWith('-')
                ? c.error
                : null)
          : null;
      final spans = _tokens(i, dark);
      return ColoredBox(
        color: tint?.withValues(alpha: .09) ?? Colors.transparent,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SelectionContainer.disabled(
              child: Container(
                width: gutter,
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.only(right: 9),
                decoration: BoxDecoration(
                  border: Border(right: BorderSide(color: c.edge)),
                ),
                child: Text('${i + 1}', style: style.copyWith(color: c.muted)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: spans == null || spans.isEmpty
                  ? Text(
                      line.isEmpty ? ' ' : line,
                      softWrap: widget.wrap,
                      style: style.copyWith(color: tint),
                    )
                  : Text.rich(
                      TextSpan(children: spans),
                      style: style,
                      softWrap: widget.wrap,
                    ),
            ),
            const SizedBox(width: 12),
          ],
        ),
      );
    }

    Widget body() => widget.limit != null
        ? Column(
            mainAxisSize: MainAxisSize.min,
            children: List.generate(lines.length, row),
          )
        : ListView.builder(
            primary: false,
            padding: const EdgeInsets.symmetric(vertical: 10),
            itemCount: lines.length,
            itemBuilder: (_, i) => row(i),
          );
    return Directionality(
      textDirection: TextDirection.ltr,
      child: SelectionArea(
        child: LayoutBuilder(
          builder: (_, box) {
            final width = columns * em * .63 + gutter + 24;
            if (widget.wrap || width <= box.maxWidth) return body();
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              primary: false,
              child: SizedBox(
                width: width,
                height: widget.limit == null ? box.maxHeight : null,
                child: body(),
              ),
            );
          },
        ),
      ),
    );
  }
}

Future<void> openCode(
  BuildContext context,
  String title,
  String text, {
  String hint = '',
  bool wrap = false,
}) {
  final duration = motionTime(context);
  return Navigator.of(context).push<void>(
    OcPageRoute(
      transitionDuration: duration,
      reverseTransitionDuration: duration,
      transitionsBuilder: (_, animation, _, child) => SlideTransition(
        position: animation
            .drive(CurveTween(curve: Curves.easeInOutCubic))
            .drive(Tween(begin: const Offset(0, 1), end: Offset.zero)),
        child: child,
      ),
      pageBuilder: (ctx, _, _) => StatefulBuilder(
        builder: (ctx, update) => Scaffold(
          appBar: AppBar(
            title: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 16),
            ),
            actions: [
              ..._actions(ctx, text, wrap, () => update(() => wrap = !wrap)),
            ],
          ),
          body: SafeArea(
            child: CodeView(text, hint: hint, wrap: wrap),
          ),
        ),
      ),
    ),
  );
}

List<Widget> _actions(
  BuildContext context,
  String text,
  bool wrap,
  VoidCallback toggle,
) => [
  OcButton(
    'text-wrap',
    tr(context, '自动换行', 'Word wrap'),
    toggle,
    size: 36,
    iconSize: 16,
    color: wrap ? oc(context).primary : oc(context).muted,
  ),
  OcButton(
    'file-copy',
    tr(context, '复制完整内容', 'Copy all'),
    () async {
      await Clipboard.setData(ClipboardData(text: text));
      if (context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(tr(context, '已复制', 'Copied')),
              duration: const Duration(seconds: 1),
            ),
          );
      }
    },
    size: 36,
    iconSize: 16,
    color: oc(context).muted,
  ),
];

class CodeCard extends StatefulWidget {
  const CodeCard(
    this.text, {
    super.key,
    this.hint = '',
    this.label = '',
    this.error = false,
  });
  final String text, hint, label;
  final bool error;
  @override
  State<CodeCard> createState() => _CodeCardState();
}

class _CodeCardState extends State<CodeCard> {
  bool expanded = false, wrap = false;
  late int count;
  late String lang;
  void _read() {
    count = LineSplitter.split(widget.text).length;
    lang = codeLanguage(widget.hint, widget.text);
  }

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void didUpdateWidget(CodeCard old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text || old.hint != widget.hint) _read();
  }

  @override
  Widget build(BuildContext context) {
    final c = oc(context);
    final title = [
      if (widget.label.isNotEmpty) widget.label,
      if (lang != 'text' || widget.label.isEmpty) lang.toUpperCase(),
    ].join(' · ');
    void full() =>
        openCode(context, title, widget.text, hint: widget.hint, wrap: wrap);
    return Material(
      color: c.tile,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: c.edge),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ColoredBox(
            color: c.fg.withValues(alpha: .035),
            child: Row(
              children: [
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: widget.error ? c.error : c.fg,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                ..._actions(
                  context,
                  widget.text,
                  wrap,
                  () => setState(() => wrap = !wrap),
                ),
                OcButton(
                  'fullscreen',
                  tr(context, '全屏查看', 'Full screen'),
                  full,
                  size: 36,
                  iconSize: 16,
                  color: c.muted,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: MotionSize(
              duration: motionTime(context, 260),
              curve: ocEase,
              alignment: Alignment.topCenter,
              child: CodeView(
                widget.text,
                hint: widget.hint,
                wrap: wrap,
                limit: expanded ? 80 : 10,
              ),
            ),
          ),
          if (count > 10) ...[
            Divider(height: 1, color: c.edge),
            InkWell(
              onTap: () => setState(() => expanded = !expanded),
              child: SizedBox(
                height: 36,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AnimatedRotation(
                        turns: expanded ? 0.5 : 0,
                        duration: motionTime(context),
                        child: OcIcon(
                          'arrow-down-s',
                          size: 16,
                          color: c.primary,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        expanded
                            ? tr(context, '收起', 'Collapse')
                            : count > 80
                            ? tr(context, '展开前 80 行', 'Show first 80 lines')
                            : tr(
                                context,
                                '展开全部 $count 行',
                                'Show all $count lines',
                              ),
                        style: TextStyle(color: c.primary, fontSize: 13),
                      ),
                      if (count > 80)
                        TextButton(
                          onPressed: full,
                          child: Text(
                            tr(context, '共 $count 行', 'All $count lines'),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
