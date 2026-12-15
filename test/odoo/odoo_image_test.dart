import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:module_interface/module_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Menjawab setiap GET dengan [body]; menghitung jumlah unduhan.
class _Files implements HttpClientAdapter {
  _Files(this.body);
  final List<int> body;
  int downloads = 0;

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? s, Future<void>? c) async {
    downloads++;
    return ResponseBody.fromBytes(body, 200);
  }

  @override
  void close({bool force = false}) {}
}

// PNG 1x1 transparan.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

Future<OdooClient> _client(_Files files) async {
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues({});
  final dio = Dio(BaseOptions(validateStatus: (_) => true))..httpClientAdapter = files;
  final client = OdooClient(dio: dio, baseUrl: 'https://erp.example.id', database: 'erp', version: '19');
  await client.adoptSession(
    const OdooSession(token: 'sid', baseUrl: 'https://erp.example.id', db: 'erp', uid: 7, major: 19),
  );
  return client;
}

/// Biarkan unduhan (I/O sungguhan) dan microtask widget selesai bergantian.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 10));
  }
}

void main() {
  setUp(OdooImage.clearCache);

  testWidgets('an SVG placeholder shows the fallback and is not decoded or re-downloaded', (
    tester,
  ) async {
    final files = _Files(utf8.encode('<?xml version="1.0"?><svg xmlns="http://www.w3.org/2000/svg"/>'));
    final client = await tester.runAsync(() => _client(files));

    Widget build(Key key) => Directionality(
      textDirection: TextDirection.ltr,
      child: OdooImage.record('res.partner', 1, key: key, client: client, fallback: const Text('none')),
    );

    await tester.pumpWidget(build(const ValueKey('a')));
    await _settle(tester);
    expect(find.text('none'), findsOneWidget);
    expect(find.byType(Image), findsNothing);

    // Widget baru untuk record yang sama memakai penanda di cache.
    await tester.pumpWidget(build(const ValueKey('b')));
    await _settle(tester);
    expect(files.downloads, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a PNG is shown', (tester) async {
    final files = _Files(_png);
    final client = await tester.runAsync(() => _client(files));

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: OdooImage.record('res.partner', 2, client: client, fallback: const Text('none')),
      ),
    );
    await _settle(tester);
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('none'), findsNothing);
  });
}
