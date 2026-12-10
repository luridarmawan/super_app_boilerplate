import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:module_interface/module_interface.dart';

import 'screens/app_menu_screen.dart';
import 'screens/record_detail_screen.dart';
import 'screens/record_list_screen.dart';

/// Viewer generik (baca saja) untuk aplikasi Odoo yang belum punya modul sendiri.
///
/// Tampilannya dibuat otomatis dari definisi yang dikirim server: menu aplikasi → daftar record
/// → detail record. Dibuka dari Odoo Connect; tidak punya kartu dashboard sendiri. Aplikasi
/// yang punya modul khusus (mis. Contacts) tetap membuka modul itu.
///
/// Butuh `AUTH_PROVIDER="odoo"`. Aktifkan di `.env`:
/// ```
/// ENABLE_MODULE_ODOO_VIEWER=true
/// ```
class OdooViewerModule extends BaseModule {
  @override
  String get name => 'odoo_viewer';

  @override
  String get version => '1.0.0';

  @override
  String get description => 'Read-only generic viewer for Odoo apps';

  @override
  String get displayName => 'Odoo Viewer';

  @override
  IconData get icon => Icons.auto_awesome_mosaic;

  // "*" = semua aplikasi Odoo yang tidak ditangani modul lain.
  @override
  Map<String, String> get odooApps => const {'*': '/odoo-view/app/{menuId}'};

  @override
  List<RouteBase> get routes => [
    GoRoute(
      path: '/odoo-view/app/:menuId',
      name: 'odoo_view_app',
      builder: (context, state) =>
          OdooAppMenuScreen(menuId: int.tryParse(state.pathParameters['menuId'] ?? '') ?? 0),
    ),
    GoRoute(
      path: '/odoo-view/action/:actionId',
      name: 'odoo_view_action',
      builder: (context, state) => OdooRecordListScreen(
        actionId: int.tryParse(state.pathParameters['actionId'] ?? '') ?? 0,
        title: state.uri.queryParameters['title'],
      ),
    ),
    GoRoute(
      path: '/odoo-view/record/:model/:id',
      name: 'odoo_view_record',
      builder: (context, state) => OdooRecordDetailScreen(
        model: state.pathParameters['model'] ?? '',
        id: int.tryParse(state.pathParameters['id'] ?? '') ?? 0,
        viewId: int.tryParse(state.uri.queryParameters['view'] ?? ''),
      ),
    ),
  ];
}
