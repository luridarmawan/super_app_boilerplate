import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:module_interface/module_interface.dart';

import '../../shared/widgets/workspace_icon.dart';
import 'screens/odoo_connect_screen.dart';

/// Odoo Connect: menampilkan server Odoo yang sedang dipakai dan aplikasi Odoo apa saja yang
/// bisa diakses user yang login.
///
/// Butuh `AUTH_PROVIDER="odoo"`. Aktifkan di `.env`:
/// ```
/// ENABLE_MODULE_ODOO_CONNECT=true
/// ```
class OdooConnectModule extends BaseModule {
  @override
  String get name => 'odoo_connect';

  @override
  String get version => '1.0.0';

  @override
  String get description => 'Odoo apps the signed-in user can access';

  @override
  String get displayName => 'Odoo Connect';

  @override
  IconData get icon => Icons.hub;

  @override
  List<RouteBase> get routes => [
    GoRoute(
      path: '/odoo-connect',
      name: 'odoo_connect',
      builder: (context, state) => const OdooConnectScreen(),
    ),
  ];

  @override
  Widget? get dashboardWidget => const WorkspaceIcon(
    pushUrl: '/odoo-connect',
    title: 'Odoo Connect',
    subTitle: 'Your Odoo apps',
    icon: Icons.hub,
  );

  @override
  DashboardWidgetConfig get dashboardConfig =>
      const DashboardWidgetConfig(columnSpan: 1, rowSpan: 1, order: 59);

  @override
  List<NavigationItem> get menuItems => [
    const NavigationItem(
      id: 'odoo_connect',
      label: 'Odoo Connect',
      icon: Icons.hub_outlined,
      selectedIcon: Icons.hub,
      route: '/odoo-connect',
      order: 59,
      requiresAuth: true,
    ),
  ];
}
