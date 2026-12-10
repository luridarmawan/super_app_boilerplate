import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'navigation_item.dart';
import 'quick_action_item.dart';

/// Base abstract class for all pluggable modules.
abstract class BaseModule {
  String get name;
  String get version;
  String get description;
  String get displayName => name.substring(0, 1).toUpperCase() + name.substring(1);
  IconData get icon => Icons.extension;
  List<RouteBase> get routes => [];
  List<Override> get providerOverrides => [];
  Widget? get dashboardWidget => null;

  /// List of dashboard widgets for this module.
  /// Override this to provide multiple workspace cards.
  /// Falls back to [dashboardWidget] if not overridden.
  List<Widget> get dashboardWidgets {
    final single = dashboardWidget;
    return single != null ? [single] : [];
  }

  /// List of dashboard widget configs corresponding to [dashboardWidgets].
  /// Should have same length as [dashboardWidgets].
  List<DashboardWidgetConfig> get dashboardConfigs {
    return dashboardWidgets.map((_) => dashboardConfig).toList();
  }

  DashboardWidgetConfig get dashboardConfig => const DashboardWidgetConfig();
  List<NavigationItem> get menuItems => [];
  List<QuickActionItem> get quickActions => [];
  List<String> get dependencies => [];

  /// Aplikasi Odoo yang ditangani modul ini: nama teknis modul Odoo → rute layar di aplikasi,
  /// mis. `{'contacts': '/odoo-contacts'}`. Odoo Connect membuka rute itu saat ikon aplikasi
  /// Odoo yang bersangkutan diketuk.
  ///
  /// Kunci `*` berarti "semua aplikasi yang tidak ditangani modul lain" (viewer generik);
  /// `{menuId}` di rutenya diganti id menu aplikasi yang diketuk.
  Map<String, String> get odooApps => const {};
  Future<void> initialize() async {}
  Future<void> dispose() async {}
  Future<void> onUserLogin() async {}
  Future<void> onUserLogout() async {}
  String? validate() => null;

  @override
  String toString() => 'Module($name v$version)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BaseModule &&
          runtimeType == other.runtimeType &&
          name == other.name;

  @override
  int get hashCode => name.hashCode;
}

/// A dashboard widget that is shown only while it has something to show (e.g. a card for
/// event officials, only for users with an assignment). The dashboard leaves hidden widgets
/// out of the grid, so they leave no empty cell.
abstract interface class ConditionalDashboardWidget {
  /// Watch providers through [ref] so the dashboard rebuilds when visibility changes.
  bool isVisible(WidgetRef ref);
}

class DashboardWidgetConfig {
  final int columnSpan;
  final int rowSpan;
  final int order;
  final double? minHeight;
  final double? maxHeight;

  const DashboardWidgetConfig({
    this.columnSpan = 1,
    this.rowSpan = 1,
    this.order = 100,
    this.minHeight,
    this.maxHeight,
  });
}
