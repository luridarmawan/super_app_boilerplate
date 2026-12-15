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
import 'package:super_app/modules/odoo_contacts/odoo_contacts_module.dart';
import 'package:super_app/modules/odoo_viewer/odoo_viewer_module.dart';

/// Odoo 19 tiruan dengan aplikasi Sales: menu, action, tampilan, dan dua pesanan.
class _Odoo implements HttpClientAdapter {
  final List<RequestOptions> requests = [];

  Map<String, dynamic> kwargs(String suffix) {
    final request = requests.lastWhere((r) => r.uri.path.endsWith(suffix));
    return ((request.data as Map)['params'] as Map)['kwargs'] as Map<String, dynamic>;
  }

  static const _fields = {
    'name': {'type': 'char', 'string': 'Order Reference'},
    'display_name': {'type': 'char', 'string': 'Display Name'},
    'partner_id': {'type': 'many2one', 'string': 'Customer', 'relation': 'res.partner'},
    'amount_total': {'type': 'monetary', 'string': 'Total'},
    'state': {
      'type': 'selection',
      'string': 'Status',
      'selection': [
        ['draft', 'Quotation'],
        ['sale', 'Sales Order'],
      ],
    },
    'note': {'type': 'html', 'string': 'Terms'},
    'tag_ids': {'type': 'many2many', 'string': 'Tags', 'relation': 'crm.tag'},
    'locked': {'type': 'boolean', 'string': 'Locked'},
    'client_order_ref': {'type': 'char', 'string': 'Customer Reference'},
  };

  Object? _answer(RequestOptions o) {
    final path = o.uri.path;
    final params = ((o.data as Map?)?['params'] as Map?) ?? const {};
    if (path.endsWith('/ir.ui.menu/load_menus')) {
      return {
        'root': {'id': false, 'name': 'root', 'children': [191]},
        '191': {'id': 191, 'name': 'Sales', 'xmlid': 'sale.sale_menu_root', 'action_id': false, 'children': [192, 204]},
        '192': {'id': 192, 'name': 'Orders', 'action_id': false, 'action_model': false, 'children': [194]},
        '194': {'id': 194, 'name': 'Orders', 'action_id': 315, 'action_model': 'ir.actions.act_window', 'children': []},
        '204': {'id': 204, 'name': 'Reporting', 'action_id': 400, 'action_model': 'ir.actions.client', 'children': []},
      };
    }
    if (path == '/web/action/load') {
      return {
        'id': params['action_id'],
        'name': 'Sales Orders',
        'type': 'ir.actions.act_window',
        'res_model': 'sale.order',
        'views': [
          [945, 'list'],
          [949, 'form'],
        ],
        'domain': false,
        'context': "{'search_default_sales' : 1}",
        'search_view_id': [950, 'sale.order.search'],
      };
    }
    if (path.endsWith('/sale.order/get_views')) {
      return {
        'views': {
          'list': {
            'arch':
                '<list><field name="currency_id" column_invisible="True"/><field name="name" string="Number"/>'
                '<field name="partner_id"/><field name="amount_total" widget="monetary"/>'
                '<field name="state" widget="badge" optional="hide"/></list>',
          },
          'search': {
            'arch': '<search><filter name="sales" domain="[(\'state\', \'=\', \'sale\')]"/></search>',
          },
          'form': {
            'arch':
                '<form><header><field name="state" widget="statusbar"/></header><sheet>'
                '<group><group string="Order"><field name="partner_id"/><field name="state"/>'
                '<field name="client_order_ref" invisible="state == \'sale\'"/></group></group>'
                '<notebook><page string="Other Info"><field name="tag_ids" widget="many2many_tags"/>'
                '<field name="note"/><field name="locked"/></page></notebook></sheet><chatter/></form>',
          },
        },
        'models': {
          'sale.order': {'fields': _fields},
        },
      };
    }
    if (path.endsWith('/sale.order/web_search_read')) {
      return {
        'length': 2,
        'records': [
          {'id': 11, 'display_name': 'S00011', 'name': 'S00011', 'partner_id': {'id': 3, 'display_name': 'PT Maju'}, 'amount_total': 1500000.0},
          {'id': 12, 'display_name': 'S00012', 'name': 'S00012', 'partner_id': false, 'amount_total': 0.0},
        ],
      };
    }
    if (path.endsWith('/sale.order/web_read')) {
      return [
        {
          'id': 11,
          'display_name': 'S00011',
          'partner_id': {'id': 3, 'display_name': 'PT Maju'},
          'state': 'sale',
          'client_order_ref': 'PO-77',
          'tag_ids': [
            {'id': 1, 'display_name': 'VIP'},
            {'id': 2, 'display_name': 'Retail'},
          ],
          'note': '<p>Bayar 30 hari</p>',
          'locked': false,
        },
      ];
    }
    return null;
  }

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? s, Future<void>? c) async {
    requests.add(o);
    final result = _answer(o);
    if (result == null) return ResponseBody.fromString('', 404);
    return ResponseBody.fromString(
      jsonEncode({'jsonrpc': '2.0', 'id': 1, 'result': result}),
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
  for (var i = 0; i < 12; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 10));
  }
}

void main() {
  testWidgets('menu, list and detail are built from the Odoo view definitions', (tester) async {
    // Bilah navigasi sistem 48: layar tetap sampai ke tepi bawah, daftar diberi padding 48.
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    tester.view.viewPadding = const FakeViewPadding(bottom: 48);
    tester.view.padding = const FakeViewPadding(bottom: 48);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    OdooImage.clearCache();
    final server = _Odoo();
    final dio = Dio(BaseOptions(validateStatus: (_) => true))..httpClientAdapter = server;
    final client = OdooClient(dio: dio, baseUrl: 'https://erp.example.id', database: 'erp', version: '19');
    OdooClient.instance = client;
    await tester.runAsync(
      () => client.adoptSession(
        const OdooSession(token: 'sid', baseUrl: 'https://erp.example.id', db: 'erp', uid: 7, major: 19),
      ),
    );

    final router = GoRouter(
      initialLocation: '/odoo-view/app/191',
      routes: OdooViewerModule().routes,
    );
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await _settle(tester);

    // Menu aplikasi: kelompok, menu yang bisa dibuka, dan yang tidak didukung.
    expect(find.text('Sales'), findsOneWidget);
    expect(find.text('Orders'), findsNWidgets(2));
    expect(find.text('Not supported in the viewer'), findsOneWidget);

    await tester.tap(find.widgetWithText(ListTile, 'Orders'));
    await _settle(tester);

    final list = tester.widget<ListView>(find.byType(ListView));
    expect(tester.getRect(find.byType(ListView)).bottom, 800);
    expect((list.padding as EdgeInsets).bottom, 24 + 48);

    // Daftar: kolom dari tampilan list, filter bawaan dari search_default_sales.
    expect(find.text('2 record(s)'), findsOneWidget);
    expect(find.text('S00011'), findsOneWidget);
    expect(find.textContaining('Customer: PT Maju'), findsOneWidget);
    expect(find.textContaining('Total: 1,500,000.00'), findsOneWidget);
    final search = server.kwargs('/sale.order/web_search_read');
    expect(search['domain'], [
      ['state', '=', 'sale'],
    ]);
    expect((search['specification'] as Map).keys, containsAll(['display_name', 'name', 'partner_id', 'amount_total']));
    expect((search['specification'] as Map).containsKey('state'), isFalse);

    await tester.tap(find.text('S00011'));
    await _settle(tester);

    // Detail: grup dan tab menjadi bagian; field kosong dan yang "invisible" tidak tampil.
    expect(find.text('Order'), findsOneWidget);
    expect(find.text('Other Info'), findsOneWidget);
    expect(find.text('PT Maju'), findsOneWidget);
    expect(find.text('Sales Order'), findsOneWidget);
    expect(find.text('Customer Reference'), findsNothing);
    expect(find.text('VIP'), findsOneWidget);
    expect(find.text('Retail'), findsOneWidget);
    expect(find.text('Bayar 30 hari'), findsOneWidget);
    expect(find.text('Locked'), findsOneWidget);
    final views = server.requests.lastWhere((r) => r.uri.path.endsWith('/sale.order/get_views'));
    expect((((views.data as Map)['params'] as Map)['kwargs'] as Map)['views'], [
      [949, 'form'],
    ]);
    expect(tester.takeException(), isNull);
  });

  test('the viewer is the fallback; a dedicated module wins', () {
    dotenv.testLoad(fileInput: 'ENABLE_MODULE_ODOO_CONTACTS=true\nENABLE_MODULE_ODOO_VIEWER=true\n');
    ModuleRegistry.clear();
    ModuleRegistry.register(OdooViewerModule());
    ModuleRegistry.register(OdooContactsModule());
    addTearDown(ModuleRegistry.clear);

    expect(ModuleRegistry.odooAppRoute('contacts', menuId: 292), '/odoo-contacts');
    expect(ModuleRegistry.hasDedicatedOdooApp('contacts'), isTrue);
    expect(ModuleRegistry.odooAppRoute('sale', menuId: 191), '/odoo-view/app/191');
    expect(ModuleRegistry.hasDedicatedOdooApp('sale'), isFalse);
    // Menu tanpa id eksternal tetap bisa dibuka lewat viewer.
    expect(ModuleRegistry.odooAppRoute('', menuId: 5), '/odoo-view/app/5');

    dotenv.testLoad(fileInput: 'ENABLE_MODULE_ODOO_CONTACTS=true\n');
    expect(ModuleRegistry.odooAppRoute('sale', menuId: 191), isNull);
  });
}
