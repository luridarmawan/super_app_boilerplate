import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:module_interface/module_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:super_app/modules/module_registry.dart';
import 'package:super_app/modules/odoo_connect/screens/odoo_connect_screen.dart';
import 'package:super_app/modules/odoo_contacts/odoo_contacts_module.dart';

/// Odoo 19: menjawab `load_menus`; ikon modul tidak tersedia (404).
class _Odoo implements HttpClientAdapter {
  int menuLoads = 0;

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? s, Future<void>? c) async {
    if (!o.uri.path.endsWith('/ir.ui.menu/load_menus')) return ResponseBody.fromString('', 404);
    menuLoads++;
    return ResponseBody.fromString(
      jsonEncode({
        'jsonrpc': '2.0',
        'id': 1,
        'result': {
          'root': {'id': false, 'name': 'root', 'children': [199, 437, 509]},
          '199': {'id': 199, 'name': 'Contacts', 'xmlid': 'contacts.menu_contacts'},
          '437': {'id': 437, 'name': 'Sales', 'xmlid': 'sale.sale_menu_root'},
          '509': {'id': 509, 'name': 'Device Management Long Name', 'xmlid': 'device_management.menu_root'},
        },
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 10));
  }
}

Future<void> _open(WidgetTester tester, {Widget? app}) async {
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues({});
  OdooImage.clearCache();
  final dio = Dio(BaseOptions(validateStatus: (_) => true))..httpClientAdapter = _Odoo();
  final client = OdooClient(dio: dio, baseUrl: 'https://erp.example.id', database: 'erp', version: '19');
  OdooClient.instance = client;
  await tester.runAsync(
    () => client.adoptSession(
      const OdooSession(
        token: 'sid',
        baseUrl: 'https://erp.example.id',
        db: 'erp',
        uid: 7,
        major: 19,
        name: 'Budi Santoso',
        login: 'budi',
      ),
    ),
  );
  await tester.pumpWidget(app ?? const MaterialApp(home: OdooConnectScreen()));
  await _settle(tester);
}

void main() {
  testWidgets('tapping an app opens its module when there is one', (tester) async {
    dotenv.testLoad(fileInput: 'ENABLE_MODULE_ODOO_CONTACTS=true\n');
    ModuleRegistry.clear();
    ModuleRegistry.register(OdooContactsModule());
    addTearDown(ModuleRegistry.clear);
    expect(ModuleRegistry.odooAppRoute('contacts'), '/odoo-contacts');
    expect(ModuleRegistry.odooAppRoute('sale'), isNull);

    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (context, state) => const OdooConnectScreen()),
        GoRoute(
          path: '/odoo-contacts',
          builder: (context, state) => const Scaffold(body: Text('contacts module')),
        ),
      ],
    );
    await _open(tester, app: MaterialApp.router(routerConfig: router));

    // Belum ada modulnya: tetap di layar ini, dengan pemberitahuan.
    await tester.tap(find.text('Sales'));
    await tester.pump();
    expect(find.text('Sales is not available in this app yet.'), findsOneWidget);
    expect(find.text('contacts module'), findsNothing);

    await tester.tap(find.text('Contacts'));
    await tester.pumpAndSettle();
    expect(find.text('contacts module'), findsOneWidget);

    // Modul yang dimatikan di .env tidak dibuka.
    dotenv.testLoad(fileInput: 'ENABLE_MODULE_ODOO_CONTACTS=false\n');
    expect(ModuleRegistry.odooAppRoute('contacts'), isNull);
  });

  testWidgets('MODULE_ODOO_CONNECT_LABEL_VISIBLE hides the server labels', (tester) async {
    dotenv.testLoad(fileInput: 'MODULE_ODOO_CONNECT_LABEL_VISIBLE="false"\n');
    await _open(tester);
    expect(find.text('Budi Santoso'), findsOneWidget);
    expect(find.text('Sales'), findsOneWidget);
    expect(find.text('erp.example.id'), findsNothing);
    expect(find.text('Odoo 19'), findsNothing);
    expect(find.text('Internal user'), findsNothing);

    // Baku (tidak diisi) dan nilai lain: tampil.
    for (final env in ['APP_NAME=x\n', 'MODULE_ODOO_CONNECT_LABEL_VISIBLE=true\n']) {
      dotenv.testLoad(fileInput: env);
      await tester.pumpWidget(const SizedBox());
      await _open(tester);
      expect(find.text('Odoo 19'), findsOneWidget, reason: env);
    }
  });

  testWidgets('shows the server and the apps the user can access', (tester) async {
    dotenv.testLoad(fileInput: 'APP_NAME=x\n');
    // Layar HP sempit dengan huruf diperbesar: ubin aplikasi tidak boleh meluap.
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    OdooImage.clearCache();
    final server = _Odoo();
    final dio = Dio(BaseOptions(validateStatus: (_) => true))..httpClientAdapter = server;
    final client = OdooClient(dio: dio, baseUrl: 'https://erp.example.id', database: 'erp', version: '19');
    OdooClient.instance = client;
    await tester.runAsync(
      () => client.adoptSession(
        const OdooSession(
          token: 'sid',
          baseUrl: 'https://erp.example.id',
          db: 'erp',
          uid: 7,
          major: 19,
          name: 'Budi Santoso',
          login: 'budi',
        ),
      ),
    );

    await tester.pumpWidget(const MaterialApp(home: OdooConnectScreen()));
    await _settle(tester);

    expect(find.text('Budi Santoso'), findsOneWidget);
    expect(find.text('erp.example.id'), findsOneWidget);
    expect(find.text('Odoo 19'), findsOneWidget);
    expect(find.text('Internal user'), findsOneWidget);
    expect(find.text('Contacts'), findsOneWidget);
    expect(find.text('Sales'), findsOneWidget);
    expect(find.text('sale'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    // Server, database, versi, dan peran ada di satu baris yang bisa digulir ke samping.
    final tops = [
      for (final label in ['erp.example.id', 'erp', 'Odoo 19', 'Internal user'])
        tester.getCenter(find.text(label)).dy,
    ];
    expect(tops.toSet().length, 1);
    final row = find.ancestor(
      of: find.text('Odoo 19'),
      matching: find.byWidgetPredicate(
        (w) => w is SingleChildScrollView && w.scrollDirection == Axis.horizontal,
      ),
    );
    expect(row, findsOneWidget);
    expect(server.menuLoads, 1);
    expect(tester.takeException(), isNull);
  });
}
