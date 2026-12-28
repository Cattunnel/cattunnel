import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:trusttunnel/common/extensions/context_extensions.dart';
import 'package:trusttunnel/common/logging/observers/logging_navigator_observer.dart';
import 'package:trusttunnel/common/router/app_route.dart';
import 'package:trusttunnel/common/router/app_routes.dart';
import 'package:trusttunnel/common/theme/aero_theme.dart';
import 'package:trusttunnel/common/theme/appearance_preferences.dart';
import 'package:trusttunnel/common/theme/y2k_theme.dart';
import 'package:trusttunnel/common/utils/navigation_utils.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/feature/deep_link/deep_link_scope.dart';
import 'package:trusttunnel/feature/menu_bar/widgets/tray_menu_scope.dart';
import 'package:trusttunnel/feature/navigation/widgets/custom_navigation_rail.dart';
import 'package:trusttunnel/feature/onboarding/widgets/intro_film.dart';
import 'package:trusttunnel/feature/onboarding/widgets/onboarding_tutorial.dart';
import 'package:trusttunnel/feature/onboarding/widgets/whats_new_dialog.dart';
import 'package:trusttunnel/feature/routing/routing/widgets/routing_screen.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/server_details_popup.dart';
import 'package:trusttunnel/feature/server/servers/widget/servers_screen.dart';
import 'package:trusttunnel/feature/settings/logs_manager/widgets/scope/logs_manager_scope.dart';
import 'package:trusttunnel/feature/settings/query_log/widgets/query_log_screen.dart';
import 'package:trusttunnel/feature/settings/settings/settings_screen.dart';
import 'package:trusttunnel/widgets/aero/aero_navigation_bar.dart';
import 'package:trusttunnel/widgets/aero/aero_widgets.dart';
import 'package:trusttunnel/widgets/common/scaffold_messenger_provider.dart';
import 'package:trusttunnel/widgets/scenes/plate_navigation_bar.dart';
import 'package:trusttunnel/widgets/scenes/plate_style.dart';
import 'package:trusttunnel/widgets/y2k/y2k_navigation_bar.dart';
import 'package:trusttunnel/widgets/y2k/y2k_widgets.dart';

class NavigationScreen extends StatefulWidget {
  const NavigationScreen({super.key});

  @override
  State<NavigationScreen> createState() => _NavigationScreenState();
}

class _NavigationScreenState extends State<NavigationScreen> {
  final ValueNotifier<int> _selectedTabNotifier = ValueNotifier(0);
  final _navigatorKey = GlobalKey<NavigatorState>();
  late final LoggingNavigatorObserver _navigatorObserver;

  ServerData? _deepLinkData;

  @override
  void initState() {
    super.initState();
    _navigatorObserver = LoggingNavigatorObserver(
      navigatorName: 'navigation',
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _showIntroDialogs();
      }
    });
  }

  /// Fresh installs: Marsik's intro film, then the onboarding; then what's
  /// new with the style pick.
  Future<void> _showIntroDialogs() async {
    await IntroFilm.maybeShow(context);
    if (!mounted) return;
    await OnboardingTutorial.maybeShow(context);
    if (mounted) await WhatsNewDialog.maybeShow(context);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final fetchedDeepLink = DeepLinkScope.of(context).deepLinkData;
    if (_deepLinkData != fetchedDeepLink) {
      _deepLinkData = fetchedDeepLink;
      if (_deepLinkData != null) {
        _navigatorKey.currentState?.popUntil((f) => f.isFirst);
        unawaited(
          _setTabRoute(
            0,
            deepLinkData: _deepLinkData,
            force: true,
          ),
        );
      }
    }
  }

  /// «Аэро»: the strip behind the status bar takes the sky's top color.
  Color get _aeroTop => AeroScene.of(AeroClock.phase.value).top;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: AppearancePreferences.cozyBackgroundListenable,
    builder: (context, _) {
      final cozyBg = AppearancePreferences.hasCozyBackground;

      return LogsManagerScope(
        child: TrayMenuScope(
          onRouteRequested: _openRouteFromTray,
          child: ColoredBox(
            color: context.isY2k ? Y2kColors.ink : (context.isAero ? _aeroTop : context.colors.background),
            child: SafeArea(
              // The picture styles run on under the status bar.
              top: !context.isPlate,
              right: false,
              bottom: false,
              left: false,
              child: Scaffold(
                primary: false,
                // Аэро: the pages' landscape runs on under the floating glass bar.
                extendBody: context.isAero || context.plateLook == PlateLook.aero2,
                backgroundColor: context.isY2k
                    ? Y2kColors.ink
                    : (context.isAero
                          ? AeroScene.of(AeroClock.phase.value).ground
                          : (cozyBg ? Colors.transparent : context.colors.backgroundSystem)),
            body: SafeArea(
              top: false,
              bottom: !context.isAero && context.plateLook != PlateLook.aero2,
              child: context.isMobileBreakpoint
                  ? _getContent()
                  : Row(
                      crossAxisAlignment: context.isPlate ? CrossAxisAlignment.stretch : CrossAxisAlignment.start,
                      children: [
                        ValueListenableBuilder(
                          valueListenable: _selectedTabNotifier,
                          builder: (context, index, _) => context.isPlate
                              ? PlateNavigationRail(
                                  selectedIndex: index,
                                  onDestinationSelected: _onDestinationSelected,
                                  destinations: [
                                    for (final d in NavigationUtils.getDestinations(context))
                                      (d['icon']! as IconData, d['label'].toString()),
                                  ],
                                )
                              : SafeArea(
                                  right: false,
                                  child: CustomNavigationRail(
                                    selectedIndex: index,
                                    onDestinationSelected: _onDestinationSelected,
                                    destinations: NavigationUtils.getNavigationRailDestinations(context),
                                  ),
                                ),
                        ),
                        Expanded(
                          child: _getContent(),
                        ),
                      ],
                    ),
            ),
            bottomNavigationBar: context.isMobileBreakpoint
                ? ValueListenableBuilder(
                    valueListenable: _selectedTabNotifier,
                    builder: (context, index, _) => context.isPlate
                        ? PlateNavigationBar(
                            selectedIndex: index,
                            onDestinationSelected: _onDestinationSelected,
                            destinations: [
                              for (final d in NavigationUtils.getDestinations(context))
                                (d['icon']! as IconData, d['label'].toString()),
                            ],
                          )
                        : context.isAero
                        ? AeroNavigationBar(
                            selectedIndex: index,
                            onDestinationSelected: _onDestinationSelected,
                            destinations: [
                              for (final d in NavigationUtils.getDestinations(context))
                                (d['icon']! as IconData, d['label'].toString()),
                            ],
                          )
                        : context.isY2k
                        ? Y2kNavigationBar(
                            selectedIndex: index,
                            onDestinationSelected: _onDestinationSelected,
                            destinations: [
                              for (final d in NavigationUtils.getDestinations(context))
                                (d['icon']! as IconData, d['label'].toString()),
                            ],
                          )
                        : SafeArea(
                            child: NavigationBar(
                              selectedIndex: index,
                              onDestinationSelected: _onDestinationSelected,
                              destinations: NavigationUtils.getBottomNavigationDestinations(context),
                            ),
                          ),
                  )
                : null,
          ),
        ),
      ),
    ),
  );
    },
  );

  // TODO: Make navigator works with deeplink in right way
  // Konstantin Gorynin <k.gorynin@adguard.com>, 31 March 2026
  Widget getScreenByIndex(
    int selectedIndex, {
    ServerData? deepLinkData,
  }) => switch (selectedIndex) {
    0 => ServersScreen(
      deepLinkData: deepLinkData,
    ),
    1 => const RoutingScreen(),
    2 => const SettingsScreen(),
    _ => throw Exception('Invalid index: $selectedIndex'),
  };

  Widget _getContent() => NavigatorPopHandler(
    onPopWithResult: (_) => _navigatorKey.currentState!.maybePop(),
    child: Navigator(
      key: _navigatorKey,
      observers: [_navigatorObserver],
      onGenerateInitialRoutes: (_, _) => [
        PageRouteBuilder(
          settings: AppRoutes.servers.settings,
          pageBuilder: (context, animation, secondaryAnimation) => const ServersScreen(),
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero,
        ),
      ],
    ),
  );

  void _onDestinationSelected(int selectedIndex, {ServerData? deepLinkData}) {
    unawaited(
      _setTabRoute(
        selectedIndex,
        deepLinkData: deepLinkData,
      ),
    );
  }

  Future<void> _openRouteFromTray(AppRoute route) async {
    await context.dependencyFactory.appWindowController.showMainWindow();

    switch (route) {
      case AppRoutes.servers:
        await _setTabRoute(
          0,
          force: true,
        );
      case AppRoutes.routing:
        await _setTabRoute(
          1,
          force: true,
        );
      case AppRoutes.settings:
        await _setTabRoute(
          2,
          force: true,
        );
      case AppRoutes.serverDetails:
        await _setTabRoute(
          0,
          force: true,
        );
        await _pushOnInnerNavigator(
          const ServerDetailsPopUp(),
          route: AppRoutes.serverDetails,
        );
      case AppRoutes.queryLog:
        await _setTabRoute(
          2,
          force: true,
        );
        await _pushOnInnerNavigator(
          const QueryLogScreen(),
          route: AppRoutes.queryLog,
        );
      default:
        return;
    }
  }

  Future<void> _setTabRoute(
    int selectedIndex, {
    ServerData? deepLinkData,
    bool force = false,
  }) async {
    final shouldNavigate = force || _selectedTabNotifier.value != selectedIndex || deepLinkData != null;
    if (!shouldNavigate) {
      return;
    }

    final navigatorState = _navigatorKey.currentState;
    if (navigatorState == null) {
      return;
    }

    _selectedTabNotifier.value = selectedIndex;
    // Y2K / Аэро: the new tab is drawn by the scan line (rises as a bubble)
    // over the old one, which is dropped once the transition is done.
    final scan = (context.isY2k || context.isAero) && !MediaQuery.of(context).disableAnimations;
    final aero = context.isAero;
    final route = PageRouteBuilder<void>(
      settings: AppRoutes.byNavigationIndex(selectedIndex).settings,
      pageBuilder:
          (
            context,
            animation,
            secondaryAnimation,
          ) => getScreenByIndex(
            selectedIndex,
            deepLinkData: deepLinkData,
          ),
      transitionDuration: scan ? Duration(milliseconds: aero ? 420 : 650) : Duration.zero,
      reverseTransitionDuration: Duration.zero,
      transitionsBuilder: (context, animation, secondaryAnimation, child) => scan
          ? (aero
                ? AeroPageTransitionsBuilder.bubbleIn(context, animation, child)
                : Y2kPageTransitionsBuilder.scanIn(context, animation, child))
          : child,
    );
    if (scan) {
      unawaited(navigatorState.push(route));
      void dropBelow(AnimationStatus status) {
        if (status != AnimationStatus.completed) return;
        route.animation?.removeStatusListener(dropBelow);
        while (route.isActive && !route.isFirst) {
          navigatorState.removeRouteBelow(route);
        }
      }

      route.animation?.addStatusListener(dropBelow);
    } else {
      unawaited(navigatorState.pushAndRemoveUntil(route, (_) => false));
    }

    await SchedulerBinding.instance.endOfFrame;
  }

  Future<T?> _pushOnInnerNavigator<T extends Object?>(
    Widget widget, {
    AppRoute? route,
  }) async {
    final navigatorState = _navigatorKey.currentState;
    if (navigatorState == null) {
      return null;
    }

    final parentScaffoldMessenger = ScaffoldMessenger.maybeOf(
      navigatorState.context,
    );

    return navigatorState.push<T>(
      MaterialPageRoute<T>(
        settings: route?.settings ?? RouteSettings(name: widget.runtimeType.toString()),
        builder: (innerContext) => ScaffoldMessengerProvider(
          value: parentScaffoldMessenger ?? ScaffoldMessenger.of(innerContext),
          child: widget,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _selectedTabNotifier.dispose();
    super.dispose();
  }
}
