part of '../conversation.dart';

Map<String, String> _scope(ChatState chat) => {
  if (chat.directory.isNotEmpty) 'directory': chat.directory,
};

String _nameOf(String path) =>
    path
        .split(RegExp(r'[/\\]'))
        .where((entry) => entry.isNotEmpty)
        .lastOrNull ??
    path;

String _agentLabel(BuildContext context, String name) => switch (name) {
  '' => tr(context, '选择智能体', 'Select agent'),
  'build' => tr(context, '开发', 'Build'),
  'plan' => tr(context, '规划', 'Plan'),
  'general' => tr(context, '通用', 'General'),
  'explore' => tr(context, '探索', 'Explore'),
  _ => name.replaceFirstMapped(
    RegExp('^[a-z]'),
    (match) => match[0]!.toUpperCase(),
  ),
};

String _modelLabel(ChatState chat, String id, String provider) => str(
  chat.models
      .where((model) => model['id'] == id && model['providerId'] == provider)
      .firstOrNull?['name'],
  id,
);

Color _surface(BuildContext context) {
  final c = oc(context);
  return Theme.of(context).brightness == Brightness.dark
      ? Color.lerp(c.bg, c.elevated, .4)!
      : c.bg;
}

BoxDecoration _raised(
  BuildContext context, {
  double radius = 20,
  Color? accent,
}) {
  final c = oc(context);
  final dark = Theme.of(context).brightness == Brightness.dark;
  final fill = _surface(context);
  return BoxDecoration(
    color: fill,
    gradient: dark
        ? LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color.lerp(fill, c.fg, .01)!, fill],
            stops: const [0, .5],
          )
        : null,
    borderRadius: BorderRadius.circular(radius),
    boxShadow: [
      BoxShadow(
        color:
            accent?.withValues(alpha: .42) ??
            c.fg.withValues(alpha: dark ? .12 : .1),
        spreadRadius: 1,
      ),
      BoxShadow(
        color:
            accent?.withValues(alpha: .14) ??
            Colors.black.withValues(alpha: dark ? .24 : .07),
        blurRadius: accent == null ? 8 : 16,
        offset: const Offset(0, 3),
        spreadRadius: -2,
      ),
      BoxShadow(
        color: Colors.black.withValues(alpha: dark ? .18 : .04),
        blurRadius: 2,
        offset: const Offset(0, 1),
      ),
    ],
  );
}

void _notice(BuildContext context, String message) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger?.hideCurrentSnackBar();
  messenger?.showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 3),
      content: Text(message, maxLines: 5, overflow: TextOverflow.ellipsis),
    ),
  );
}

Future<void> _copy(BuildContext context, String content) async {
  await Clipboard.setData(ClipboardData(text: content));
  if (context.mounted) _notice(context, tr(context, '已复制', 'Copied'));
}

class _Tap extends StatelessWidget {
  const _Tap({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.label,
    this.width,
    this.height = 36,
    this.padding = EdgeInsets.zero,
  });
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final String? label;
  final double? width;
  final double height;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    enabled: onTap != null,
    child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        highlightColor: oc(context).hover,
        splashColor: Colors.transparent,
        onTap: onTap,
        onLongPress: onLongPress,
        canRequestFocus: false,
        child: MotionPress(
          depth: width == null && label == null ? .075 : .16,
          enabled: onTap != null || onLongPress != null,
          child: Container(
            width: width,
            height: height,
            constraints: const BoxConstraints(minWidth: 36),
            padding: padding,
            child: Center(widthFactor: 1, child: child),
          ),
        ),
      ),
    ),
  );
}

class _Choice<T> {
  const _Choice(
    this.value,
    this.label, {
    this.detail = '',
    this.icon,
    this.selected = false,
    this.destructive = false,
    this.group = '',
  });
  final T value;
  final String label;
  final String detail;
  final String? icon;
  final bool selected;
  final bool destructive;
  final String group;
}

Future<T?> _panel<T>(BuildContext context, String title, Widget child) {
  final c = oc(context);
  return showBackSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 512),
    backgroundColor: c.elevated,
    shape: RoundedRectangleBorder(
      side: BorderSide(color: c.edge),
      borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
    ),
    barrierColor: Colors.black.withValues(alpha: .38),
    sheetAnimationStyle: const AnimationStyle(
      duration: Duration(milliseconds: 365),
      reverseDuration: Duration(milliseconds: 240),
    ),
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: c.fg,
                      ),
                    ),
                  ),
                  _Tap(
                    label: tr(ctx, '关闭', 'Close'),
                    onTap: () => Navigator.pop(ctx),
                    child: OcIcon('close', size: 16, color: c.muted),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: c.edge),
            Flexible(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: math.min(520, MediaQuery.sizeOf(ctx).height * .7),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 16),
                  child: child,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Future<T?> _pick<T>(
  BuildContext context,
  String title,
  List<_Choice<T>> items, {
  bool search = false,
  String? empty,
}) => _panel<T>(
  context,
  title,
  _Choices(items: items, search: search, empty: empty),
);

class _Choices<T> extends StatefulWidget {
  const _Choices({required this.items, this.search = false, this.empty});
  final List<_Choice<T>> items;
  final bool search;
  final String? empty;

  @override
  State<_Choices<T>> createState() => _ChoicesState<T>();
}

class _ChoicesState<T> extends State<_Choices<T>> {
  String query = '';
  _Choice<T>? chosen;

  @override
  Widget build(BuildContext context) {
    final c = oc(context);
    final visible = query.isEmpty
        ? widget.items
        : widget.items
              .where(
                (e) => '${e.label} ${e.group} ${e.detail}'
                    .toLowerCase()
                    .contains(query),
              )
              .toList();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.search) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: TextField(
              onChanged: (text) =>
                  setState(() => query = text.toLowerCase().trim()),
              style: TextStyle(fontSize: 14, color: c.fg),
              decoration: InputDecoration(
                prefixIcon: OcIcon('search', size: 14, color: c.muted),
                prefixIconConstraints: const BoxConstraints(minWidth: 32),
                isDense: true,
                filled: false,
                border: InputBorder.none,
                hintText: tr(context, '搜索', 'Search'),
                hintStyle: TextStyle(color: c.muted),
              ),
            ),
          ),
          Divider(height: 1, color: c.edge),
        ],
        Flexible(
          child: visible.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    query.isEmpty && widget.empty != null
                        ? widget.empty!
                        : tr(context, '没有匹配结果', 'No matches'),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 14, color: c.muted),
                  ),
                )
              : ListView.builder(
                  shrinkWrap: true,
                  itemCount: visible.length,
                  itemBuilder: (context, index) {
                    final item = visible[index];
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (item.group.isNotEmpty &&
                            (index == 0 ||
                                visible[index - 1].group != item.group))
                          Padding(
                            padding: const EdgeInsets.fromLTRB(8, 10, 8, 6),
                            child: Text(
                              item.group.toUpperCase(),
                              style: TextStyle(
                                color: c.muted,
                                fontSize: 13,
                                letterSpacing: .5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        MotionRow(
                          index,
                          _ChoiceRow(
                            item: item,
                            selected: chosen == null
                                ? item.selected
                                : identical(chosen, item),
                            onTap: () {
                              if (chosen != null) return;
                              setState(() => chosen = item);
                              Navigator.pop(context, item.value);
                            },
                          ),
                        ),
                      ],
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _ChoiceRow<T> extends StatelessWidget {
  const _ChoiceRow({required this.item, required this.onTap, this.selected});
  final bool? selected;
  final _Choice<T> item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = oc(context);
    final textColor = item.destructive ? c.error : c.fg;
    final selected = this.selected ?? item.selected;
    return Material(
      borderRadius: BorderRadius.circular(6),
      color: selected ? c.hover : Colors.transparent,
      animationDuration: motionTime(context, 120),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: MotionPress(
          depth: .035,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            child: Row(
              children: [
                if (item.icon != null) ...[
                  OcIcon(
                    item.icon!,
                    size: 16,
                    color: item.destructive || selected ? textColor : c.muted,
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          color: textColor,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      if (item.detail.isNotEmpty)
                        Text(
                          item.detail,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, color: c.muted),
                        ),
                    ],
                  ),
                ),
                if (item.selected || selected)
                  AnimatedScale(
                    scale: selected ? 1 : 0,
                    duration: motionTime(context, 150),
                    curve: Curves.easeOutBack,
                    child: OcIcon(
                      'check',
                      size: 16,
                      color: selected ? c.primary : c.fg,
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

Future<void> _showDetails(BuildContext context, String title, String body) =>
    openCode(context, title, body, hint: title);
