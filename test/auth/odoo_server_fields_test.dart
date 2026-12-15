import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:module_interface/module_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:super_app/features/auth/widgets/odoo_server_fields.dart';

/// Server Odoo 19 dengan dua database.
class _Odoo implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? s, Future<void>? c) async {
    final result = o.uri.path == '/web/database/list'
        ? ['alpha', 'beta']
        : {
            'server_version': '19.0',
            'server_version_info': [19, 0, 0, 'final', 0, ''],
          };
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
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 10));
  }
}

void main() {
  testWidgets('fields start from the remembered server and apply what the user typed', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'odoo_server': jsonEncode({'baseUrl': 'https://erp.example.id', 'database': 'alpha'}),
    });
    FlutterSecureStorage.setMockInitialValues({});
    final dio = Dio(BaseOptions(validateStatus: (_) => true))..httpClientAdapter = _Odoo();
    final client = OdooClient(dio: dio, baseUrl: '', database: '', version: 'auto', customServer: true);
    OdooClient.instance = client;
    await tester.runAsync(() => client.ready);

    final key = GlobalKey<OdooServerFieldsState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: Form(child: OdooServerFields(key: key))),
      ),
    );
    await _settle(tester);

    // Terisi dari server terakhir, dan versi server tampil setelah diperiksa.
    expect(find.text('https://erp.example.id'), findsOneWidget);
    expect(find.text('alpha'), findsOneWidget);
    expect(find.text('Odoo 19.0'), findsOneWidget);
    // Beberapa database: bisa dipilih dari menu.
    expect(find.byIcon(Icons.arrow_drop_down), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).first, 'other.example.id');
    await tester.enterText(find.byType(TextFormField).last, 'beta');
    final error = await tester.runAsync(() => key.currentState!.apply());
    expect(error, isNull);
    expect(client.baseUrl, 'https://other.example.id');
    expect(client.database, 'beta');

    await tester.enterText(find.byType(TextFormField).first, '');
    expect(await tester.runAsync(() => key.currentState!.apply()), 'Please enter the Odoo URL');
    // Lepaskan timer pemeriksaan URL yang tertunda.
    await tester.pump(const Duration(seconds: 1));
    await _settle(tester);
  });
}
