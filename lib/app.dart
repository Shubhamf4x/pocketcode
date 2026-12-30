import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'screens/home_screen.dart';
import 'services/storage_service.dart';
import 'state/app_controller.dart';
import 'theme/app_theme.dart';

class PocketCodeApp extends StatefulWidget {
  const PocketCodeApp({super.key});

  @override
  State<PocketCodeApp> createState() => _PocketCodeAppState();

  static final ThemeData theme = AppTheme.light();
}

class _PocketCodeAppState extends State<PocketCodeApp> {
  late final Future<StorageService> _storage = StorageService.open();

  @override
  Widget build(BuildContext context) => FutureBuilder<StorageService>(
        future: _storage,
        builder: (context, snapshot) {
          if (snapshot.hasError) return const _StartupFrame();
          if (!snapshot.hasData) return const _LoadingFrame();
          return _AppWithController(storage: snapshot.data!);
        },
      );
}

class _LoadingFrame extends StatelessWidget {
  const _LoadingFrame();

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: PocketCodeApp.theme,
        home: Scaffold(body: Center(child: CircularProgressIndicator(strokeWidth: 2))),
      );
}

class _StartupFrame extends StatelessWidget {
  const _StartupFrame();

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: PocketCodeApp.theme,
        home: Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.error_outline_rounded, size: 42, color: AppColors.muted),
                  const SizedBox(height: 14),
                  const Text('PocketCode could not start', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  Text(
                    'Local storage is unavailable. Unlock your device and retry. Keep your app data intact.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppColors.muted, fontSize: 13),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

class _AppWithController extends StatefulWidget {
  const _AppWithController({required this.storage});

  final StorageService storage;

  @override
  State<_AppWithController> createState() => _AppWithControllerState();
}

class _AppWithControllerState extends State<_AppWithController> {
  late final AppController controller = AppController(widget.storage);
  late bool locked = widget.storage.locked;
  bool busy = false;
  Timer? pendingUnlock;
  void resume() {
    if (pendingUnlock?.isActive != true || !mounted) return;
    pendingUnlock?.cancel();
    setState(() => locked = false);
  }

  late final AppLifecycleListener lifecycle;
  Future<void> unlock() async {
    if (busy) return;
    busy = true;
    final ok = await widget.storage.authenticate();
    busy = false;
    if (!mounted) return;
    if (!ok) return;
    pendingUnlock?.cancel();
    pendingUnlock = Timer(const Duration(seconds: 3), () {
      pendingUnlock = null;
    });
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) resume();
  }

  void hide() {
    pendingUnlock?.cancel();
    controller.flush();
    if (widget.storage.locked && mounted) setState(() => locked = true);
  }

  bool _lastDarkMode = false;
  static final _darkTheme = AppTheme.dark();
  double _lastRebuiltScale = 0;

  @override
  void initState() {
    super.initState();
    controller.addListener(_onControllerChanged);
    controller.api.allowExtra = widget.storage.extras;
    lifecycle = AppLifecycleListener(onHide: hide, onPause: hide, onResume: resume);
    controller.initialize();
  }

  void _onControllerChanged() {
    final scale = controller.uiScale;
    if ((scale - _lastRebuiltScale).abs() > 0.0009 || _lastDarkMode != controller.darkMode) {
      _lastDarkMode = controller.darkMode;
      _lastRebuiltScale = scale;
      setState(() {});
    }
  }

  @override
  void dispose() {
    controller.removeListener(_onControllerChanged);
    pendingUnlock?.cancel();
    lifecycle.dispose();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'PocketCode',
        darkTheme: _darkTheme,
        themeMode: controller.darkMode ? ThemeMode.dark : ThemeMode.light,
        theme: PocketCodeApp.theme,
        builder: (context, child) {
          final osScale = MediaQuery.textScalerOf(context).scale(1.0);
          final combined = (osScale * controller.uiScale).clamp(0.8, 1.6);
          return MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(combined)),
            child: AnnotatedRegion<SystemUiOverlayStyle>(
              value: (controller.darkMode ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
                systemNavigationBarColor: AppPalette.of(context).background,
                systemNavigationBarIconBrightness: controller.darkMode ? Brightness.light : Brightness.dark,
              ),
              child: Stack(fit: StackFit.expand, children: [
                Offstage(offstage: locked, child: ExcludeFocus(excluding: locked, child: child!)),
                if (locked)
                  Material(
                      child: Center(
                          child: FilledButton.icon(
                              onPressed: unlock, icon: const Icon(Icons.lock), label: const Text('Unlock PocketCode'))))
              ]),
            ),
          );
        },
        home: HomeScreen(controller: controller),
      );
}
