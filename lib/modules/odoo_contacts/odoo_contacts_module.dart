import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:module_interface/module_interface.dart';

import '../../shared/widgets/workspace_icon.dart';
import 'screens/contact_form_screen.dart';
import 'screens/contacts_screen.dart';

/// Contoh modul berbasis Odoo: daftar, cari, tambah, ubah, dan hapus kontak (`res.partner`).
///
/// `res.partner` milik modul `base`, yang ada di setiap instalasi Odoo, jadi contoh ini jalan di
/// server Odoo mana pun. Pakai sebagai acuan membuat modul di atas model Odoo lain.
///
/// Butuh `AUTH_PROVIDER="odoo"`. Aktifkan di `.env`:
/// ```
/// ENABLE_MODULE_ODOO_CONTACTS=true
/// ```
class OdooContactsModule extends BaseModule {
  @override
  String get name => 'odoo_contacts';

  @override
  String get version => '1.0.0';

  @override
  String get description => 'Example module on top of Odoo contacts (res.partner)';

  @override
  String get displayName => 'Odoo Contacts';

  @override
  IconData get icon => Icons.contacts;

  @override
  List<RouteBase> get routes => [
    GoRoute(
      path: '/odoo-contacts',
      name: 'odoo_contacts',
      builder: (context, state) => const OdooContactsScreen(),
    ),
    GoRoute(
      path: '/odoo-contacts/new',
      name: 'odoo_contacts_new',
      builder: (context, state) => const OdooContactFormScreen(),
    ),
    GoRoute(
      path: '/odoo-contacts/:id',
      name: 'odoo_contacts_edit',
      builder: (context, state) =>
          OdooContactFormScreen(id: int.tryParse(state.pathParameters['id'] ?? '')),
    ),
  ];

  // Ikon "Contacts" di Odoo Connect membuka modul ini.
  @override
  Map<String, String> get odooApps => const {'contacts': '/odoo-contacts'};

  @override
  Widget? get dashboardWidget => const WorkspaceIcon(
    pushUrl: '/odoo-contacts',
    title: 'Odoo Contacts',
    subTitle: 'res.partner',
    icon: Icons.contacts,
  );

  @override
  DashboardWidgetConfig get dashboardConfig =>
      const DashboardWidgetConfig(columnSpan: 1, rowSpan: 1, order: 60);

  @override
  List<NavigationItem> get menuItems => [
    const NavigationItem(
      id: 'odoo_contacts',
      label: 'Odoo Contacts',
      icon: Icons.contacts_outlined,
      selectedIcon: Icons.contacts,
      route: '/odoo-contacts',
      order: 60,
      requiresAuth: true,
    ),
  ];
}
