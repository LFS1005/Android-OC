import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'l10n/app_strings.dart';
import 'runtime/local_runtime.dart';
import 'state/appearance_state.dart';
import 'state/server_state.dart';
import 'theme/app_theme.dart';
import 'ui/connect_page.dart';
import 'ui/launch_splash.dart';
import 'ui/permission_guide_page.dart';
import 'ui/sessions_page.dart';

class OcPocketApp extends ConsumerStatefulWidget {
  const OcPocketApp({super.key});

  @override
  ConsumerState<OcPocketApp> createState() => _OcPocketAppState();
}

class _OcPocketAppState extends ConsumerState<OcPocketApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeLocales(List<Locale>? locales) {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final appearance = ref.watch(appearanceProvider);
    final language = resolveLanguageCode(
      ref.watch(appLanguageProvider),
      WidgetsBinding.instance.platformDispatcher.locale,
    );
    currentLanguageCode = language;
    OcColors.applyAccent(appearance.accent);
    OcGlass.apply(transparency: appearance.glassTransparency, highlight: appearance.glassHighlight);
    return AppLocaleScope(
      language: language,
      child: MaterialApp(
        title: 'And OC',
        debugShowCheckedModeBanner: false,
        theme: buildOcTheme(),
        builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
          value: const SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: Brightness.light,
            statusBarBrightness: Brightness.dark,
            systemNavigationBarColor: Colors.transparent,
            systemNavigationBarIconBrightness: Brightness.light,
            systemNavigationBarDividerColor: Colors.transparent,
            systemStatusBarContrastEnforced: false,
            systemNavigationBarContrastEnforced: false,
          ),
          child: child ?? const SizedBox.shrink(),
        ),
        home: const RootGate(),
      ),
    );
  }
}

enum _LaunchStage { checking, permissions, guide, splash }

/// Decides between the install guide (fresh install) and the launch animation
/// (existing Ubuntu container or an already completed setup).
class RootGate extends ConsumerStatefulWidget {
  const RootGate({super.key});

  @override
  ConsumerState<RootGate> createState() => _RootGateState();
}

class _RootGateState extends ConsumerState<RootGate> {
  _LaunchStage _stage = _LaunchStage.checking;
  bool _ensureRequested = false;
  bool _splashDone = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(_detect);
  }

  Future<void> _detect() async {
    var hasExisting = false;
    var permissionsDone = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      final onboarded = prefs.getBool('launch.onboarded') ?? false;
      permissionsDone = prefs.getBool('onboarding.permissions_done') ?? false;
      final remoteMode = prefs.getString('server.mode') == 'remote';
      final remoteUrl = prefs.getString('server.remoteUrl') ?? '';
      var rootfsReady = false;
      try {
        final status = await LocalRuntimeBridge().status();
        rootfsReady = status['rootfsReady'] == true;
      } catch (_) {}
      hasExisting = rootfsReady || onboarded || (remoteMode && remoteUrl.isNotEmpty);
    } catch (_) {}
    if (!mounted) return;
    if (hasExisting) {
      setState(() => _stage = _LaunchStage.splash);
      _ensureServer();
    } else if (!permissionsDone) {
      setState(() => _stage = _LaunchStage.permissions);
    } else {
      setState(() => _stage = _LaunchStage.guide);
    }
  }

  void _onPermissionsDone() {
    if (!mounted) return;
    if (ref.read(serverProvider).ready) {
      _beginSplash();
    } else {
      setState(() => _stage = _LaunchStage.guide);
    }
  }

  void _ensureServer() {
    if (_ensureRequested) return;
    _ensureRequested = true;
    Future.microtask(() async {
      try {
        final prefs = await SharedPreferences.getInstance();
        final remoteMode = prefs.getString('server.mode') == 'remote';
        final remoteUrl = prefs.getString('server.remoteUrl') ?? '';
        if (remoteMode && remoteUrl.isNotEmpty) return;
        final ctrl = ref.read(serverProvider.notifier);
        if (ref.read(serverProvider).ready || ref.read(serverProvider).loading) return;
        await ctrl.refreshLocalStatus();
        if (ref.read(serverProvider).ready || ref.read(serverProvider).loading) return;
        await ctrl.connectLocal();
      } catch (_) {}
    });
  }

  void _beginSplash() {
    if (!mounted || _stage == _LaunchStage.splash) return;
    setState(() {
      _stage = _LaunchStage.splash;
      _splashDone = false;
    });
  }

  void _onSplashCompleted() {
    if (!mounted || _stage != _LaunchStage.splash) return;
    setState(() => _splashDone = true);
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(appearanceProvider);
    final server = ref.watch(serverProvider);
    ref.listen<ServerState>(serverProvider, (previous, next) {
      if (_stage == _LaunchStage.guide && next.ready) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (_stage == _LaunchStage.guide && ref.read(serverProvider).ready) _beginSplash();
        });
      }
    });

    if (_stage == _LaunchStage.checking) {
      return const ColoredBox(color: Colors.black);
    }

    if (_stage == _LaunchStage.permissions) {
      return PermissionGuidePage(onDone: _onPermissionsDone);
    }

    if (_stage == _LaunchStage.guide) {
      if (server.ready) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _stage == _LaunchStage.guide && ref.read(serverProvider).ready) _beginSplash();
        });
      }
      return const ConnectPage();
    }

    if (!server.loading && !server.ready && server.error != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _stage == _LaunchStage.splash) {
          final current = ref.read(serverProvider);
          if (!current.loading && !current.ready && current.error != null) {
            setState(() => _stage = _LaunchStage.guide);
          }
        }
      });
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        const SessionsPage(),
        if (!_splashDone)
          LaunchSplash(
            key: const ValueKey('launch-splash'),
            ready: server.ready,
            accent: OcColors.accent,
            onCompleted: _onSplashCompleted,
          ),
      ],
    );
  }
}
