import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'api.dart';
import 'back_navigation.dart';
import 'connection.dart';
import 'design.dart';

const _body = TextStyle(fontSize: 16, height: 23 / 16, letterSpacing: 0);

String machineAddress(BuildContext context, Machine machine) =>
    machine.viaRelay ? tr(context, '私有中继', 'Private Relay') : machine.url;

class ConnectView extends StatelessWidget {
  const ConnectView({
    super.key,
    required this.machines,
    required this.onConnect,
    required this.onRemove,
    required this.onScan,
    this.active,
    this.error,
    this.onClose,
    this.pending,
    this.onPassword,
    this.onCancelPassword,
  });
  final Machine? pending;
  final ValueChanged<String>? onPassword;
  final VoidCallback? onCancelPassword;
  final List<Machine> machines;
  final Machine? active;
  final String? error;
  final VoidCallback? onClose;
  final void Function(Machine machine, Machine? previous) onConnect;
  final ValueChanged<Machine> onRemove;
  final ValueChanged<String> onScan;

  Future<void> _form(BuildContext context, [Machine? machine]) async {
    final result = await panel<Machine>(
      context,
      AddressForm(original: machine),
    );
    if (result != null && context.mounted) onConnect(result, machine);
  }

  Future<void> _scan(BuildContext context) async {
    final code = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => const ScannerView(),
        fullscreenDialog: true,
      ),
    );
    if (code != null && context.mounted) onScan(code);
  }

  Widget _actions(
    BuildContext context,
    Machine machine,
  ) => PopupMenuButton<String>(
    icon: OcIcon('more', color: oc(context).muted),
    onSelected: (item) async {
      if (item == 'edit') {
        _form(context, machine);
        return;
      }
      final remove = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            tr(context, '删除 ${machine.label}？', 'Delete ${machine.label}?'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr(context, '取消', 'Cancel')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(
                tr(context, '删除', 'Delete'),
                style: TextStyle(color: oc(context).error),
              ),
            ),
          ],
        ),
      );
      if (remove == true && context.mounted) onRemove(machine);
    },
    itemBuilder: (context) => [
      if (machine.relay == null)
        PopupMenuItem(value: 'edit', child: Text(tr(context, '编辑', 'Edit'))),
      PopupMenuItem(value: 'delete', child: Text(tr(context, '删除', 'Delete'))),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final p = oc(context);
    final height = MediaQuery.sizeOf(context).height;
    final lead = active ?? machines.firstOrNull;
    final other = machines.where((m) => m.url != lead?.url);
    final hint = _body.copyWith(color: p.muted);
    final alert = error == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              error!,
              textAlign: TextAlign.center,
              style: _body.copyWith(color: p.error),
            ),
          );
    final options = Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: _WelcomeCard(
            'scan-2',
            tr(context, '扫描二维码', 'Scan QR code'),
            tr(context, '手机（二维码）', 'Phone (QR code)'),
            () => _scan(context),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _WelcomeCard(
            'link',
            tr(context, '通过地址连接', 'Connect by address'),
            tr(context, 'URL 和令牌', 'URL and token'),
            () => _form(context),
          ),
        ),
      ],
    );
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            if (onClose != null)
              SizedBox(
                height: 56,
                child: Row(
                  children: [
                    const SizedBox(width: 8),
                    OcButton(
                      'close',
                      tr(context, '关闭', 'Close'),
                      onClose,
                      color: p.muted,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      tr(context, '机器', 'Machines'),
                      style: _body.copyWith(fontWeight: FontWeight.w500),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 412),
                  child: CustomScrollView(
                    slivers: [
                      if (onClose == null && (lead != null || pending != null))
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
                            child: Row(
                              children: [
                                const OcLogo(size: 24),
                                const SizedBox(width: 8),
                                Text(
                                  'OpenChamber',
                                  style: _body.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (pending != null)
                        SliverToBoxAdapter(
                          child: _Unlock(
                            key: ValueKey(pending!.url),
                            machine: pending!,
                            onCancel: onCancelPassword!,
                            onSubmit: onPassword!,
                            error: error,
                          ),
                        )
                      else if (lead == null) ...[
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(
                              24,
                              16 + height * .1,
                              24,
                              24,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const OcLogo(size: 44),
                                const SizedBox(height: 12),
                                Text(
                                  tr(
                                    context,
                                    '你的智能体，随时随地。',
                                    'Your agents, wherever you are.',
                                  ),
                                  style: TextStyle(
                                    fontSize: 30,
                                    height: 1.2,
                                    letterSpacing: -.75,
                                    fontWeight: FontWeight.w400,
                                    color: p.fg,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  tr(
                                    context,
                                    '连接到电脑上运行的 OpenChamber。',
                                    'Connect to OpenChamber running on your computer.',
                                  ),
                                  style: hint,
                                ),
                              ],
                            ),
                          ),
                        ),
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                alert,
                                IntrinsicHeight(child: options),
                              ],
                            ),
                          ),
                        ),
                      ] else ...[
                        SliverPadding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          sliver: SliverList.list(
                            children: [
                              Material(
                                color: p.tile,
                                borderRadius: BorderRadius.circular(12),
                                child: Stack(
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.all(16),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          if (active == null)
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                bottom: 4,
                                              ),
                                              child: Text(
                                                tr(
                                                  context,
                                                  '上次连接',
                                                  'Last connected',
                                                ),
                                                style: hint.copyWith(
                                                  fontSize: 13,
                                                ),
                                              ),
                                            ),
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              right: 32,
                                            ),
                                            child: Text(
                                              lead.label,
                                              overflow: TextOverflow.ellipsis,
                                              style: _body.copyWith(
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              right: 32,
                                            ),
                                            child: Text(
                                              machineAddress(context, lead),
                                              overflow: TextOverflow.ellipsis,
                                              style: hint,
                                            ),
                                          ),
                                          const SizedBox(height: 12),
                                          if (active != null)
                                            Row(
                                              children: [
                                                CircleAvatar(
                                                  radius: 3,
                                                  backgroundColor: p.success,
                                                ),
                                                const SizedBox(width: 8),
                                                Flexible(
                                                  child: Text(
                                                    tr(
                                                      context,
                                                      '已连接 · 局域网',
                                                      'Connected · Direct',
                                                    ),
                                                    style: _body,
                                                  ),
                                                ),
                                              ],
                                            )
                                          else
                                            Align(
                                              alignment: Alignment.centerLeft,
                                              child: FilledButton(
                                                onPressed: () =>
                                                    onConnect(lead, null),
                                                child: Text(
                                                  tr(context, '连接', 'Connect'),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    Positioned(
                                      right: 6,
                                      top: 4,
                                      child: _actions(context, lead),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),
                              if (other.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.all(8),
                                  child: Text(
                                    tr(context, '其他', 'Other'),
                                    style: hint,
                                  ),
                                ),
                              for (final m in other)
                                ListTile(
                                  contentPadding: const EdgeInsets.only(
                                    left: 8,
                                  ),
                                  title: Text(m.label),
                                  subtitle: Text(
                                    machineAddress(context, m),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  trailing: _actions(context, m),
                                  onTap: () => onConnect(m, null),
                                ),
                            ],
                          ),
                        ),
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                alert,
                                OutlinedButton.icon(
                                  onPressed: () => _scan(context),
                                  icon: const OcIcon('scan-2', size: 16),
                                  label: Text(
                                    tr(context, '扫描二维码', 'Scan QR code'),
                                  ),
                                ),
                                TextButton(
                                  onPressed: () => _form(context),
                                  child: Text(
                                    onClose == null
                                        ? tr(
                                            context,
                                            '通过地址连接',
                                            'Connect by address',
                                          )
                                        : tr(
                                            context,
                                            '通过地址添加',
                                            'Add by address',
                                          ),
                                    style: hint,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Unlock extends StatefulWidget {
  const _Unlock({
    super.key,
    required this.machine,
    required this.onCancel,
    required this.onSubmit,
    this.error,
  });
  final Machine machine;
  final VoidCallback onCancel;
  final ValueChanged<String> onSubmit;
  final String? error;
  @override
  State<_Unlock> createState() => _UnlockState();
}

class _UnlockState extends State<_Unlock> {
  final password = TextEditingController();
  @override
  void dispose() {
    password.dispose();
    super.dispose();
  }

  void submit() {
    if (password.text.trim().isEmpty) return;
    FocusScope.of(context).unfocus();
    widget.onSubmit(password.text);
  }

  @override
  Widget build(BuildContext context) {
    final p = oc(context);
    return Padding(
      padding: const EdgeInsets.all(16).copyWith(top: 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: p.tile,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.machine.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _body.copyWith(fontWeight: FontWeight.w600),
                ),
                Text(
                  machineAddress(context, widget.machine),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _body.copyWith(color: p.muted),
                ),
              ],
            ),
          ),
          TextField(
            controller: password,
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            obscureText: true,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => submit(),
            decoration: InputDecoration(
              hintText: tr(context, 'OpenChamber 密码', 'OpenChamber password'),
            ),
          ),
          if (widget.error != null)
            Text(widget.error!, style: _body.copyWith(color: p.error)),
          Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              TextButton(
                onPressed: widget.onCancel,
                child: Text(tr(context, '使用其他服务器', 'Use a different server')),
              ),
              FilledButton(
                onPressed: password.text.trim().isEmpty ? null : submit,
                child: Text(tr(context, '解锁并连接', 'Unlock and connect')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _WelcomeCard extends StatelessWidget {
  const _WelcomeCard(this.icon, this.title, this.hint, this.tap);
  final String icon, title, hint;
  final VoidCallback tap;
  @override
  Widget build(BuildContext context) {
    final p = oc(context);
    return Material(
      color: p.tile,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: tap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              OcIcon(icon, color: p.muted),
              const SizedBox(height: 24),
              Text(title, style: _body.copyWith(fontWeight: FontWeight.w500)),
              Text(hint, style: _body.copyWith(color: p.muted)),
            ],
          ),
        ),
      ),
    );
  }
}

Future<T?> panel<T>(BuildContext context, Widget child) => showBackSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: oc(context).elevated,
  barrierColor: Colors.black54,
  constraints: const BoxConstraints(maxWidth: 512),
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
  ),
  sheetAnimationStyle: const AnimationStyle(
    duration: Duration(milliseconds: 200),
    reverseDuration: Duration(milliseconds: 200),
  ),
  builder: (context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SafeArea(top: false, child: child),
  ),
);

class SheetFrame extends StatelessWidget {
  const SheetFrame({super.key, required this.title, required this.child});
  final String title;
  final Widget child;
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(17, 12, 15, 12),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                overflow: TextOverflow.ellipsis,
                style: _body.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            OcButton(
              'close',
              tr(context, '关闭', 'Close'),
              () => Navigator.pop(context),
              iconSize: 16,
              size: 32,
              color: oc(context).muted,
            ),
          ],
        ),
      ),
      const Divider(height: 1),
      Flexible(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(13, 5, 19, 20),
          child: child,
        ),
      ),
    ],
  );
}

class AddressForm extends StatefulWidget {
  const AddressForm({super.key, this.original});
  final Machine? original;
  @override
  State<AddressForm> createState() => _AddressFormState();
}

class _AddressFormState extends State<AddressForm> {
  late final _url = TextEditingController(text: widget.original?.url);
  late final _name = TextEditingController(text: widget.original?.label);
  late final _secret = TextEditingController(text: widget.original?.token);
  late final _headers = [
    for (final row
        in widget.original?.headers.entries ??
            const <MapEntry<String, String>>[])
      (
        TextEditingController(text: row.key),
        TextEditingController(text: row.value),
      ),
  ];
  String? error;
  @override
  void dispose() {
    _url.dispose();
    _name.dispose();
    _secret.dispose();
    for (final (name, value) in _headers) {
      name.dispose();
      value.dispose();
    }
    super.dispose();
  }

  void _submit() {
    try {
      final url = normalizeUrl(_url.text);
      if (widget.original != null &&
          widget.original!.url != url &&
          (_secret.text.isNotEmpty || _headers.isNotEmpty)) {
        setState(
          () => error = tr(
            context,
            '使用新地址时，请先清空旧令牌和标头，再重新添加。',
            'Clear credentials and headers before changing the server address.',
          ),
        );
        return;
      }
      final machine = Machine(
        url,
        label: _name.text,
        token: _secret.text.trim(),
        serverId: widget.original?.url == url
            ? widget.original?.serverId
            : null,
        headers: {for (final (name, value) in _headers) name.text: value.text},
      );
      Navigator.pop(context, machine);
    } on FormatException catch (e) {
      setState(
        () => error = e.message == 'header'
            ? tr(context, '请检查附加标头。', 'Check additional headers.')
            : tr(context, '该服务器 URL 无效。', 'Invalid server URL.'),
      );
    }
  }

  Widget _field(
    TextEditingController controller,
    String label,
    String placeholder, {
    bool password = false,
    bool focus = false,
  }) {
    final p = oc(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (label.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Text(label, style: _body.copyWith(color: p.muted)),
          ),
          const SizedBox(height: 6),
        ],
        Container(
          constraints: const BoxConstraints(minHeight: 40),
          decoration: BoxDecoration(
            color: p.bg.withValues(alpha: .6),
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: p.edge),
          ),
          child: TextField(
            controller: controller,
            autofocus: focus,
            style: _body,
            obscureText: password,
            enableSuggestions: false,
            autocorrect: false,
            keyboardType: controller == _url
                ? TextInputType.url
                : TextInputType.text,
            textInputAction: TextInputAction.next,
            onChanged: (_) => setState(() => error = null),
            decoration: InputDecoration(
              hintText: placeholder,
              filled: false,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 7,
                vertical: 7,
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = oc(context);
    final editing = widget.original != null;
    return SheetFrame(
      title: editing
          ? tr(context, '编辑机器', 'Edit machine')
          : tr(context, '通过地址连接', 'Connect by address'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _field(
            _url,
            tr(context, '服务器 URL', 'Server URL'),
            'http://192.168.1.74:2606',
          ),
          const SizedBox(height: 12),
          _field(
            _name,
            tr(context, '名称', 'Name'),
            tr(context, '可选显示名称', 'Optional display name'),
          ),
          const SizedBox(height: 12),
          _field(
            _secret,
            tr(context, '客户端令牌', 'Client token'),
            tr(context, '粘贴访问令牌', 'Paste access token'),
            password: true,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 0, 12),
            child: Text(
              tr(
                context,
                '仅当服务器需要令牌而非密码时才需要填写。',
                'Only needed if your server requires a token instead of a password.',
              ),
              style: _body.copyWith(color: p.muted),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Text(
              tr(context, '附加标头 (Headers)', 'Additional headers'),
              style: _body.copyWith(fontWeight: FontWeight.w500),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 0, 8),
            child: Text(
              tr(
                context,
                '仅适用于此地址。Authorization 保留用于客户端令牌。',
                'Only for this address. Authorization is reserved for the client token.',
              ),
              style: _body.copyWith(color: p.muted),
            ),
          ),
          for (final pair in _headers)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      children: [
                        _field(pair.$1, '', tr(context, '标头名称', 'Header name')),
                        const SizedBox(height: 8),
                        _field(
                          pair.$2,
                          '',
                          tr(context, '标头值', 'Header value'),
                          password: true,
                        ),
                      ],
                    ),
                  ),
                  OcButton('close', tr(context, '移除', 'Remove'), () {
                    setState(() => _headers.remove(pair));
                    pair.$1.dispose();
                    pair.$2.dispose();
                  }),
                ],
              ),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                minimumSize: const Size(0, 36),
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              onPressed: () => setState(
                () => _headers.add((
                  TextEditingController(),
                  TextEditingController(),
                )),
              ),
              icon: const OcIcon('add', size: 16),
              label: Text(tr(context, '添加标头', 'Add header'), style: _body),
            ),
          ),
          if (error != null) Text(error!, style: TextStyle(color: p.error)),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              onPressed: _url.text.trim().isEmpty ? null : _submit,
              child: Text(
                editing
                    ? tr(context, '保存更改', 'Save changes')
                    : tr(context, '连接', 'Connect'),
                style: _body,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class ScannerView extends StatefulWidget {
  const ScannerView({super.key});
  @override
  State<ScannerView> createState() => _ScannerViewState();
}

class _ScannerViewState extends State<ScannerView> {
  bool finished = false;
  final _camera = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  @override
  void dispose() {
    _camera.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final window = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: math.min(288, size.shortestSide * .74),
      height: math.min(288, size.shortestSide * .74),
    );
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _camera,
            scanWindow: window,
            onDetect: (capture) {
              final code = capture.barcodes.firstOrNull?.rawValue;
              if (code == null || finished || !mounted) return;
              finished = true;
              Navigator.pop(context, code);
            },
            errorBuilder: (context, error) => Center(
              child: Padding(
                padding: const EdgeInsets.all(34),
                child: Text(
                  tr(
                    context,
                    '无法使用相机。请在设置中开启相机权限，或通过地址连接。',
                    'Camera unavailable. Enable camera access in Settings or connect by address.',
                  ),
                  style: const TextStyle(color: Colors.white),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ),
          Positioned.fromRect(
            rect: window,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.white70, width: 2),
                  borderRadius: BorderRadius.circular(22),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: OcButton(
                  'close',
                  tr(context, '关闭', 'Close'),
                  () => Navigator.pop(context),
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
