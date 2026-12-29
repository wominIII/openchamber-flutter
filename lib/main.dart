import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api.dart';
import 'chat_state.dart';
import 'connect_view.dart';
import 'connection.dart';
import 'design.dart';
import 'home.dart';
import 'relay/transport.dart';
import 'startup.dart';
import 'task_capsule.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  runApp(const OpenChamberApp());
}

class OpenChamberApp extends StatefulWidget {
  const OpenChamberApp({super.key, this.store});
  final MachineStore? store;
  @override
  State<OpenChamberApp> createState() => _OpenChamberAppState();
}

class _OpenChamberAppState extends State<OpenChamberApp> {
  ThemeMode themeMode = ThemeMode.system;
  String locale = 'system';
  final prefs = SharedPreferencesAsync();
  @override
  void initState() {
    super.initState();
    _restorePreferences();
  }

  Future<void> _restorePreferences() async {
    final values = await Future.wait([
      prefs.getString('theme'),
      prefs.getString('locale'),
    ]);
    if (!mounted) return;
    setState(() {
      themeMode =
          ThemeMode.values.where((v) => v.name == values[0]).firstOrNull ??
          ThemeMode.system;
      locale = values[1] ?? 'system';
    });
  }

  void update(ThemeMode mode, String lang) {
    setState(() {
      themeMode = mode;
      locale = lang;
    });
    unawaited(prefs.setString('theme', mode.name));
    unawaited(prefs.setString('locale', lang));
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'OpenChamber',
    debugShowCheckedModeBanner: false,
    theme: ocTheme(Brightness.light),
    darkTheme: ocTheme(Brightness.dark),
    themeMode: themeMode,
    themeAnimationDuration: const Duration(milliseconds: 180),
    locale: locale == 'system' ? null : Locale(locale),
    supportedLocales: const [Locale('en'), Locale('zh')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    builder: (context, child) {
      final dark = Theme.of(context).brightness == Brightness.dark;
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
            .copyWith(
              statusBarColor: Colors.transparent,
              systemNavigationBarColor: Colors.transparent,
              systemNavigationBarContrastEnforced: false,
            ),
        child: child!,
      );
    },
    home: ConnectionGate(
      store: widget.store,
      themeMode: themeMode,
      locale: locale,
      onPreferences: update,
    ),
  );
}

class ConnectionGate extends StatefulWidget {
  const ConnectionGate({
    super.key,
    this.store,
    required this.themeMode,
    required this.locale,
    required this.onPreferences,
  });
  final ThemeMode themeMode;
  final String locale;
  final void Function(ThemeMode, String) onPreferences;
  final MachineStore? store;
  @override
  State<ConnectionGate> createState() => _ConnectionGateState();
}

class _ConnectionGateState extends State<ConnectionGate> {
  late final store = widget.store ?? MachineStore();
  late final connector = Connector(store);
  final prefs = SharedPreferencesAsync();
  List<Machine> machines = [];
  Machine? active;
  Machine? pending, editing;
  ChatState? chat;
  LaunchStep step = LaunchStep.boot;
  bool switching = false;
  String? device, error;
  int epoch = 0;
  String? previousSession;
  bool storageAvailable = true;
  late final AppLifecycleListener lifecycle;
  final capsule = TaskCapsule();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    capsule.chinese = Localizations.localeOf(context).languageCode == 'zh';
    capsule.sync(chat);
  }

  @override
  void initState() {
    super.initState();
    lifecycle = AppLifecycleListener(
      onResume: () {
        if (step == LaunchStep.ready && !switching && chat?.loading == false) {
          unawaited(chat!.refresh());
        }
      },
    );
    _boot();
  }

  Future<void> _boot() async {
    final icons = OcIcon.load();
    try {
      machines = await store.read();
    } catch (_) {
      storageAvailable = false;
    }
    await icons;
    if (!mounted) return;
    if (machines.isNotEmpty) {
      _connect(machines.first);
      return;
    }
    setState(() {
      step = LaunchStep.ready;
      if (!storageAvailable) {
        error = tr(
          context,
          '无法读取安全存储，本次连接仅在当前运行期间有效。',
          'Secure storage unavailable. This connection will only last for this run.',
        );
      }
    });
  }

  void _disposeChat() {
    final retired = chat;
    if (retired == null) return;
    retired.removeListener(_chatChanged);
    capsule.sync(null);
    chat = null;
    active = null;
    previousSession = null;
    retired.dispose();
    retired.api.close();
  }

  @override
  void dispose() {
    epoch++;
    lifecycle.dispose();
    _disposeChat();
    super.dispose();
  }

  String get _sessionKey => 'lastSession.${active!.serverId ?? active!.url}';
  void _chatChanged() {
    // The Flutter view may be paused in the background, so don't wait for a frame.
    capsule.sync(chat);
    final current = chat?.sessionId;
    if (active == null || previousSession == current) return;
    previousSession = current;
    if (current == null) {
      unawaited(prefs.remove(_sessionKey));
    } else {
      unawaited(prefs.setString(_sessionKey, current));
    }
  }

  Future<void> _restore(ChatState state) async {
    final key = _sessionKey;
    final last = prefs.getString(key);
    await state.init();
    final id = await last;
    if (!mounted ||
        state != chat ||
        state.sessionId != null ||
        id == null ||
        id.isEmpty) {
      return;
    }
    final record = state.sessions.where((s) => s['id'] == id).firstOrNull;
    if (record != null && record['time']?['archived'] == null) {
      await state.selectSession(id, record['directory'] ?? state.directory);
    }
  }

  Future<void> _persist() async {
    if (!storageAvailable) return;
    try {
      await store.write(machines);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr(context, '无法保存机器。', 'Could not save machine.')),
          ),
        );
      }
    }
  }

  Future<void> _refreshRoutes(Machine machine, ChatState state) async {
    try {
      final report = await state.api.get(
        '/api/client-auth/connection/candidates',
      );
      if (!mounted || chat != state || active != machine) return;
      final next = machine.withCandidates(report);
      if (next == machine) return;
      setState(() {
        active = next;
        machines = [for (final item in machines) item == machine ? next : item];
      });
      await _persist();
    } catch (_) {
      // Older hosts may not publish candidates. Keep the verified route.
    }
  }

  Future<void> _remove(Machine machine) async {
    setState(() {
      machines = machines.where((m) => m.url != machine.url).toList();
      if (machine.url == active?.url) {
        _disposeChat();
        switching = false;
      }
      error = null;
    });
    await _persist();
  }

  Future<void> _connect(
    Machine? target, {
    String? qr,
    String? password,
    Machine? previous,
  }) async {
    final serial = ++epoch;
    setState(() {
      step = qr != null ? LaunchStep.scanning : LaunchStep.connecting;
      device = target?.label;
      error = null;
    });
    Machine result;
    OcApi api;
    try {
      final pairing = qr == null ? null : Pairing.parse(qr);
      final connected = await connector.establish(
        pairing?.candidates.first ?? target!,
        password: password,
        pairing: pairing,
      );
      result = connected.machine;
      api = connected.api;
    } on NeedsPassword catch (pending) {
      if (!mounted || serial != epoch) return;
      setState(() {
        this.pending = pending.machine;
        editing = previous;
        step = LaunchStep.ready;
      });
      return;
    } catch (failure) {
      if (!mounted || serial != epoch) return;
      setState(() {
        error = switch (failure) {
          RelayException(code: 4029) => tr(
            context,
            '此设备的私有中继已达到用量上限。',
            'The private relay usage limit has been reached.',
          ),
          RelayException(code: 4010) => tr(
            context,
            '中继授权已失效。请在电脑端生成新二维码。',
            'Relay access expired. Generate a new QR code on the computer.',
          ),
          RelayException() => tr(
            context,
            '无法通过私有中继连接。请确认电脑在线且 OpenChamber 正在运行。',
            'Private relay unavailable. Check the computer and OpenChamber are online.',
          ),
          ApiException(status: 401 || 403 || 410) when qr != null => tr(
            context,
            '配对码已过期、已使用或未获授权，请重新生成二维码。',
            'This code expired, was used or was refused. Generate a new QR code.',
          ),
          FormatException(message: 'expired') => tr(
            context,
            '二维码已过期。',
            'QR code has expired.',
          ),
          FormatException() => tr(
            context,
            '该二维码不是 OpenChamber 连接码。',
            'This is not an OpenChamber QR code.',
          ),
          ApiException(status: 409) => tr(
            context,
            '服务器身份已改变，连接已停止。',
            'Server identity changed. Connection stopped.',
          ),
          ApiException(status: 401 || 403) => tr(
            context,
            '无法解锁该服务器。请检查密码或客户端令牌。',
            'Check the password or client token.',
          ),
          _ => tr(
            context,
            '无法连接到该 OpenChamber 服务器。',
            'Could not reach the OpenChamber server.',
          ),
        };
        step = LaunchStep.ready;
      });
      return;
    }
    if (!mounted || serial != epoch) {
      api.close();
      return;
    }
    final state = ChatState(api);
    setState(() {
      pending = null;
      editing = null;
      _disposeChat();
      active = result;
      chat = state;
      switching = false;
      machines = [
        result,
        ...machines.where(
          (m) => !m.sameMachine(result) && m.url != previous?.url,
        ),
      ];
      state.addListener(_chatChanged);
      step = LaunchStep.restoring;
    });
    unawaited(_persist());
    try {
      await _restore(
        state,
      ).timeout(const Duration(seconds: 15), onTimeout: () {});
    } finally {
      if (mounted && serial == epoch) {
        setState(() => step = LaunchStep.ready);
        if (result.relay != null) unawaited(_refreshRoutes(result, state));
      }
    }
  }

  void _cancel() {
    epoch++;
    setState(() {
      step = LaunchStep.ready;
      error = null;
      if (pending == null) {
        switching = false;
      }
      pending = null;
      editing = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: step == LaunchStep.ready && !switching && pending == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _cancel();
      },
      child: StartupOverlay(
        step: step,
        device: device,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (chat != null)
              MobileHome(
                key: ObjectKey(chat),
                chat: chat!,
                machine: active!,
                onMachines: () => setState(() => switching = true),
                themeMode: widget.themeMode,
                locale: widget.locale,
                onPreferences: widget.onPreferences,
              ),
            if (chat == null || switching)
              ConnectView(
                machines: machines,
                active: active,
                error: error,
                onClose: switching ? _cancel : null,
                pending: pending,
                onCancelPassword: _cancel,
                onPassword: (password) =>
                    _connect(pending!, password: password, previous: editing),
                onConnect: (machine, previous) =>
                    _connect(machine, previous: previous),
                onScan: (code) => _connect(null, qr: code),
                onRemove: _remove,
              ),
          ],
        ),
      ),
    );
  }
}
