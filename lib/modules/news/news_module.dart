import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_info.dart';
import '../module_base.dart';
import '../navigation_item.dart';
import '../quick_action_item.dart';
import 'screens/article_screen.dart';
import 'screens/news_screen.dart';
import 'widgets/news_dashboard_card.dart';

/// News Module
///
/// To enable this module, add to your .env file:
/// ```
/// ENABLE_MODULE_NEWS=true
/// ```
class NewsModule extends BaseModule {
  @override
  String get name => 'news';

  @override
  String get version => '1.0.0';

  @override
  String get description => 'News module';

  @override
  String get displayName => 'News';

  @override
  IconData get icon => Icons.widgets;

  @override
  List<RouteBase> get routes => [
    GoRoute(
      path: '/news',
      name: 'news',
      builder: (context, state) => const NewsScreen(),
    ),
    GoRoute(
      path: '/article/:slug',
      name: 'article_detail',
      builder: (context, state) {
        final slug = state.pathParameters['slug'] ?? '';
        return ArticleScreen(slug: slug);
      },
    ),
  ];

  @override
  Widget? get dashboardWidget =>
      AppInfo.workspaceWidgetNewsEnable ? const NewsDashboardCard() : null;

  @override
  DashboardWidgetConfig get dashboardConfig => const DashboardWidgetConfig(
    columnSpan: 1,
    rowSpan: 1,
    order: 100,
  );

  @override
  List<NavigationItem> get menuItems => [
    NavigationItem(
      id: 'news',
      label: 'News',
      icon: Icons.widgets_outlined,
      selectedIcon: Icons.widgets,
      route: '/news',
      order: 100,
      requiresAuth: true,
    ),
  ];

  @override
  List<QuickActionItem> get quickActions => [
    // Example: Route-based quick action
    // QuickActionItem(
    //   id: 'news_main',
    //   moduleId: name,
    //   icon: Icons.widgets_outlined,
    //   label: 'News',
    //   color: const Color(0xFF1565C0),
    //   route: '/news',
    //   order: 100,
    //   description: 'Open News module',
    // ),
  ];

  @override
  List<String> get dependencies => [];

  @override
  Future<void> initialize() async {
    debugPrint('NewsModule: Initializing...');
    // Add initialization logic here
  }

  @override
  Future<void> dispose() async {
    debugPrint('NewsModule: Disposing...');
    // Add cleanup logic here
  }

  @override
  Future<void> onUserLogin() async {
    debugPrint('NewsModule: User logged in');
    // Load user-specific data
  }

  @override
  Future<void> onUserLogout() async {
    debugPrint('NewsModule: User logged out');
    // Clear user-specific data
  }
}
