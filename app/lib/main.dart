import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'app_state.dart';
import 'core/bridge.dart';
import 'ui/dashboard_page.dart';
import 'ui/logs_page.dart';
import 'ui/profiles_page.dart';
import 'ui/scanner_page.dart';
import 'ui/settings_page.dart';
import 'widgets/ambient.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState(CoreBridge.create());
  await state.load();
  runApp(ShavixApp(state: state));
}

class ShavixApp extends StatefulWidget {
  const ShavixApp({super.key, required this.state});
  final AppState state;

  @override
  State<ShavixApp> createState() => _ShavixAppState();
}

class _ShavixAppState extends State<ShavixApp> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () => widget.state.setForeground(true),
      onPause: () => widget.state.setForeground(false),
      onExitRequested: () async {
        await widget.state.shutdown();
        return AppExitResponse.exit;
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.state,
      builder: (context, _) {
        final st = widget.state;
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          title: 'Shavix',
          theme: st.theme.toThemeData(),
          locale: Locale(st.lang),
          supportedLocales: const [Locale('fa'), Locale('en')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          scrollBehavior: const _AnyPointerScroll(),
          home: HomeShell(state: st),
        );
      },
    );
  }
}

class _AnyPointerScroll extends MaterialScrollBehavior {
  const _AnyPointerScroll();
  @override
  Set<PointerDeviceKind> get dragDevices => {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
      };
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.state});
  final AppState state;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final st = widget.state;
    final s = st.s;
    final t = st.theme;

    // Surface transient messages from the controller.
    final msg = st.takeMessage();
    if (msg != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
        );
      });
    }

    final pages = <Widget>[
      DashboardPage(state: st, onOpenProfiles: () => setState(() => _index = 1)),
      ProfilesPage(state: st),
      ScannerPage(state: st),
      LogsPage(state: st),
      SettingsPage(state: st),
    ];
    final items = <(IconData, IconData, String)>[
      (Icons.blur_circular_outlined, Icons.blur_circular_rounded, s.t('home')),
      (Icons.layers_outlined, Icons.layers_rounded, s.t('profiles')),
      (Icons.radar_outlined, Icons.radar_rounded, s.t('scanner')),
      (Icons.receipt_long_outlined, Icons.receipt_long_rounded, s.t('logs')),
      (Icons.tune_outlined, Icons.tune_rounded, s.t('settings')),
    ];

    final energy = (st.status.downRate / (256 * 1024)).clamp(0.0, 1.0);
    final body = AnimatedSwitcher(
      duration: const Duration(milliseconds: 380),
      switchInCurve: Curves.easeOutCubic,
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: SlideTransition(
          position: Tween<Offset>(begin: const Offset(0, 0.02), end: Offset.zero).animate(anim),
          child: child,
        ),
      ),
      child: KeyedSubtree(key: ValueKey(_index), child: pages[_index]),
    );

    return Directionality(
      textDirection: s.isFa ? TextDirection.rtl : TextDirection.ltr,
      child: LayoutBuilder(builder: (context, c) {
        final wide = c.maxWidth >= 900;
        return Scaffold(
          backgroundColor: t.background.first,
          extendBody: true,
          body: Stack(
            children: [
              Positioned.fill(child: AmbientBackground(theme: t, animate: st.motion, energy: energy)),
              SafeArea(
                bottom: false,
                child: wide
                    ? Row(children: [
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: GlassCard(
                            theme: t,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: NavigationRail(
                              selectedIndex: _index,
                              onDestinationSelected: (i) => setState(() => _index = i),
                              labelType: NavigationRailLabelType.all,
                              leading: Padding(
                                padding: const EdgeInsets.only(bottom: 18),
                                child: _Logo(color: t.primary),
                              ),
                              destinations: [
                                for (final it in items)
                                  NavigationRailDestination(
                                    icon: Icon(it.$1),
                                    selectedIcon: Icon(it.$2, color: t.primary),
                                    label: Text(it.$3),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        Expanded(child: body),
                      ])
                    : body,
              ),
            ],
          ),
          bottomNavigationBar: wide
              ? null
              : Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  child: SafeArea(
                    top: false,
                    child: GlassCard(
                      theme: t,
                      padding: EdgeInsets.zero,
                      radius: 28,
                      child: NavigationBar(
                        height: 66,
                        selectedIndex: _index,
                        labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected,
                        onDestinationSelected: (i) {
                          st.haptic();
                          setState(() => _index = i);
                        },
                        destinations: [
                          for (final it in items)
                            NavigationDestination(
                              icon: Icon(it.$1),
                              selectedIcon: Icon(it.$2, color: t.primary),
                              label: it.$3,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
        );
      }),
    );
  }
}

class _Logo extends StatelessWidget {
  const _Logo({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: [Colors.white, color, color.withValues(alpha: 0.2)]),
        boxShadow: [BoxShadow(color: color.withValues(alpha: 0.5), blurRadius: 18)],
      ),
      child: const Center(
        child: Text('S', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 22, color: Colors.black87)),
      ),
    );
  }
}
