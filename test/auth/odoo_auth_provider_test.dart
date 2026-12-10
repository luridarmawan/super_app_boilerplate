import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:module_interface/module_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:super_app/core/auth/odoo_auth_provider.dart';

typedef _Reply = ({Object? result, Map<String, dynamic>? error, String? cookie});

/// Server Odoo palsu: mencatat request dan menjawab dengan envelope JSON-RPC.
class _FakeOdoo implements HttpClientAdapter {
  final List<RequestOptions> requests = [];
  final Map<String, _Reply> routes = {};

  void on(String path, {Object? result, Map<String, dynamic>? error, String? cookie}) {
    routes[path] = (result: result, error: error, cookie: cookie);
  }

  RequestOptions last(String path) => requests.lastWhere((r) => r.uri.path == path);

  Map<String, dynamic> params(String path) =>
      (last(path).data as Map<String, dynamic>)['params'] as Map<String, dynamic>;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final hit = routes[options.uri.path];
    if (hit == null) {
      return ResponseBody.fromString('<html>Not found</html>', 404, headers: {
        Headers.contentTypeHeader: ['text/html'],
      });
    }
    final body = <String, dynamic>{'jsonrpc': '2.0', 'id': 1};
    if (hit.error != null) {
      body['error'] = hit.error;
    } else {
      body['result'] = hit.result;
    }
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
        if (hit.cookie != null)
          'set-cookie': ['session_id=${hit.cookie}; Expires=Fri, 01 Jan 2027 00:00:00 GMT; HttpOnly; Path=/'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

const _base = 'https://erp.example.id';
const _usersRead = '/web/dataset/call_kw/res.users/read';

Map<String, dynamic> _sessionInfo({int major = 19}) => {
  'uid': 7,
  'name': 'Budi Santoso',
  'username': 'budi',
  'partner_id': 12,
  'db': 'erp',
  'server_version': '$major.0',
  'server_version_info': [major, 0, 0, 'final', 0, ''],
  'user_context': {'lang': 'id_ID', 'tz': 'Asia/Jakarta', 'uid': 7},
  'user_companies': {'current_company': 1},
};

Map<String, dynamic> _rpcError(String name, String message, {int code = 200}) => {
  'code': code,
  'message': code == 100 ? 'Odoo Session Expired' : 'Odoo Server Error',
  'data': {'name': name, 'message': message, 'debug': 'Traceback...'},
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _FakeOdoo server;
  late OdooClient client;
  late OdooAuthProvider auth;

  OdooClient newClient({String database = 'erp', String version = '19'}) {
    final dio = Dio(BaseOptions(validateStatus: (_) => true))..httpClientAdapter = server;
    return OdooClient(dio: dio, baseUrl: '$_base/', database: database, version: version);
  }

  Future<void> start({String database = 'erp', String version = '19'}) async {
    client = newClient(database: database, version: version);
    auth = OdooAuthProvider(client: client);
    // Biarkan sesi dan user tersimpan selesai dimuat.
    await client.ready;
    await Future<void>.delayed(Duration.zero);
  }

  Future<void> signIn() async {
    server.on('/web/session/authenticate', result: _sessionInfo(), cookie: 'sid-1');
    server.on(_usersRead, result: [
      {'id': 7, 'name': 'Budi Santoso', 'login': 'budi', 'email': 'budi@example.id'},
    ]);
    final result = await auth.signInWithEmailAndPassword(email: ' budi ', password: 'pw');
    expect(result.success, isTrue, reason: result.errorMessage);
  }

  setUp(() async {
    dotenv.testLoad(fileInput: 'APP_NAME=Test App\n');
    SharedPreferences.setMockInitialValues({});
    server = _FakeOdoo();
    await start();
  });

  test('sign-in keeps the session cookie and maps the Odoo user', () async {
    await signIn();

    final login = server.params('/web/session/authenticate');
    expect(login, {'db': 'erp', 'login': 'budi', 'password': 'pw'});
    expect(server.last('/web/session/authenticate').headers['Cookie'], isNull);

    final user = auth.currentUser!;
    expect(user.uid, '7');
    expect(user.email, 'budi@example.id');
    expect(user.displayName, 'Budi Santoso');
    expect(auth.accessToken, 'sid-1');
    expect(client.session!.major, 19);
    expect(client.session!.companyId, 1);

    // Pemanggilan model membawa cookie sesi dan konteks user.
    final read = server.last(_usersRead);
    expect(read.headers['Cookie'], 'session_id=sid-1');
    final kwargs = server.params(_usersRead)['kwargs'] as Map<String, dynamic>;
    expect((kwargs['context'] as Map)['lang'], 'id_ID');

    // Disimpan di kunci yang dibaca TokenRefreshService dan modul.
    final prefs = await SharedPreferences.getInstance();
    final saved = jsonDecode(prefs.getString('app_saved_user')!) as Map<String, dynamic>;
    expect(saved['jwt'], 'sid-1');
  });

  test('wrong password, 2FA and an unknown database are refused clearly', () async {
    server.on(
      '/web/session/authenticate',
      error: _rpcError('odoo.exceptions.AccessDenied', 'Access Denied'),
    );
    var result = await auth.signInWithEmailAndPassword(email: 'budi', password: 'bad');
    expect(result.success, isFalse);
    expect(result.errorMessage, 'Login atau kata sandi salah');

    server.on('/web/session/authenticate', result: {'uid': null}, cookie: 'pending');
    result = await auth.signInWithEmailAndPassword(email: 'budi', password: 'pw');
    expect(result.success, isFalse);
    expect(result.errorMessage, contains('2FA'));
    expect(auth.currentUser, isNull);
    expect(client.isAuthenticated, isFalse);

    server.on(
      '/web/session/authenticate',
      error: _rpcError('odoo.exceptions.AccessError', 'Database not found.'),
    );
    result = await auth.signInWithEmailAndPassword(email: 'budi', password: 'pw');
    expect(result.errorMessage, 'Database not found.');
  });

  test('version "auto" follows the server and picks the matching adapter', () async {
    await start(version: 'auto');
    server.on('/web/webclient/version_info', result: {
      'server_version': '20.0',
      'server_version_info': [20, 0, 0, 'final', 0, ''],
    });
    server.on('/web/session/authenticate', result: _sessionInfo(major: 20), cookie: 'sid-20');
    server.on(_usersRead, result: []);

    final result = await auth.signInWithEmailAndPassword(email: 'budi', password: 'pw');
    expect(result.success, isTrue, reason: result.errorMessage);
    expect(client.api, isA<Odoo20Api>());
    expect(client.session!.major, 20);
    // Profil tidak terbaca: jatuh ke data sesi.
    expect(auth.currentUser!.email, 'budi');
  });

  test('an unregistered version falls back to the nearest lower adapter', () {
    expect(OdooVersions.forMajor(21), isA<Odoo20Api>());
    expect(OdooVersions.forMajor(18).major, 19);
    expect(OdooVersions.parseMajor('saas~19.1'), 19);
    expect(OdooVersions.parseMajor('auto'), isNull);
  });

  test('an empty ODOO_DB uses the only database, and asks when there are several', () async {
    await start(database: '');
    server.on('/web/database/list', result: ['only_db']);
    server.on('/web/session/authenticate', result: _sessionInfo(), cookie: 'sid-1');
    server.on(_usersRead, result: []);
    var result = await auth.signInWithEmailAndPassword(email: 'budi', password: 'pw');
    expect(result.success, isTrue, reason: result.errorMessage);
    expect(server.params('/web/session/authenticate')['db'], 'only_db');

    await auth.signOut();
    server.on('/web/database/list', result: ['a', 'b']);
    result = await auth.signInWithEmailAndPassword(email: 'budi', password: 'pw');
    expect(result.success, isFalse);
    expect(result.errorMessage, contains('ODOO_DB'));
  });

  test('a rotated session id replaces the stored one', () async {
    await signIn();
    server.on('/web/dataset/call_kw/res.partner/search_read', result: [
      {'id': 1, 'name': 'PT Maju'},
    ], cookie: 'sid-2');

    final rows = await client.searchRead('res.partner', domain: [
      ['is_company', '=', true],
    ], fields: ['name'], limit: 5);
    expect(rows.single['name'], 'PT Maju');
    await Future<void>.delayed(Duration.zero);

    expect(client.session!.token, 'sid-2');
    expect(auth.accessToken, 'sid-2');
    final kwargs = server.params('/web/dataset/call_kw/res.partner/search_read')['kwargs'] as Map;
    expect(kwargs['domain'], [
      ['is_company', '=', true],
    ]);
    expect(kwargs['limit'], 5);
    expect(kwargs.containsKey('order'), isFalse);
  });

  test('create, write and unlink use the ORM calling convention', () async {
    await signIn();
    server.on('/web/dataset/call_kw/res.partner/create', result: [42]);
    server.on('/web/dataset/call_kw/res.partner/write', result: true);
    server.on('/web/dataset/call_kw/res.partner/unlink', result: true);

    expect(await client.create('res.partner', {'name': 'Budi'}), 42);
    expect(server.params('/web/dataset/call_kw/res.partner/create')['args'], [
      [
        {'name': 'Budi'},
      ],
    ]);
    expect(await client.write('res.partner', [42], {'phone': '0812'}), isTrue);
    expect(server.params('/web/dataset/call_kw/res.partner/write')['args'], [
      [42],
      {'phone': '0812'},
    ]);
    expect(await client.unlink('res.partner', [42]), isTrue);
  });

  test('an expired session signs the user out', () async {
    await signIn();
    server.on(
      '/web/dataset/call_kw/res.partner/search_read',
      error: _rpcError('odoo.http.SessionExpiredException', 'Session expired', code: 100),
    );

    await expectLater(
      client.searchRead('res.partner'),
      throwsA(isA<OdooException>().having((e) => e.isSessionExpired, 'isSessionExpired', isTrue)),
    );
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    expect(client.isAuthenticated, isFalse);
    expect(auth.currentUser, isNull);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('app_is_logged_in'), isFalse);
    expect(prefs.getString('odoo_session'), isNull);
  });

  test('refresh validates the session through TokenRefreshService', () async {
    await signIn();
    server.on('/web/session/get_session_info', result: _sessionInfo());

    final fresh = await TokenRefreshService.instance.refreshToken(currentJwt: 'sid-1');
    expect(fresh, 'sid-1');
    expect(server.last('/web/session/get_session_info').headers['Cookie'], 'session_id=sid-1');
  });

  test('the session survives an app restart', () async {
    await signIn();
    auth.dispose();

    await start();
    expect(client.session!.token, 'sid-1');
    expect(auth.currentUser!.uid, '7');
    expect(auth.accessToken, 'sid-1');
  });

  test('sign-out destroys the session on the server and locally', () async {
    await signIn();
    server.on('/web/session/destroy', result: null, cookie: 'anon');
    await auth.signOut();

    expect(server.last('/web/session/destroy').headers['Cookie'], 'session_id=sid-1');
    expect(client.isAuthenticated, isFalse);
    expect(auth.currentUser, isNull);
  });

  test('change password and profile name go to Odoo', () async {
    await signIn();
    server.on('/web/session/change_password', result: {'new_password': '/odoo'});
    var result = await auth.changePassword(currentPassword: 'old', newPassword: 'new');
    expect(result.success, isTrue);
    final fields = server.params('/web/session/change_password')['fields'] as List;
    expect(fields.map((f) => (f as Map)['name']), ['old_pwd', 'new_password', 'confirm_pwd']);

    server.on('/web/session/change_password', result: {'error': 'Sandi lama salah'});
    result = await auth.changePassword(currentPassword: 'x', newPassword: 'new');
    expect(result.errorMessage, 'Sandi lama salah');

    server.on('/web/dataset/call_kw/res.users/write', result: true);
    result = await auth.updateProfile(displayName: ' Budi S. ');
    expect(result.success, isTrue);
    expect(auth.currentUser!.displayName, 'Budi S.');
    expect(server.params('/web/dataset/call_kw/res.users/write')['args'], [
      [7],
      {'name': 'Budi S.'},
    ]);
  });

  test('the avatar is an Odoo image downloaded with the session', () async {
    server.on('/web/session/authenticate', result: _sessionInfo(), cookie: 'sid-1');
    server.on(_usersRead, result: [
      {'id': 7, 'name': 'Budi', 'login': 'budi', 'email': false, 'write_date': '2026-12-01 08:00:00'},
    ]);
    await auth.signInWithEmailAndPassword(email: 'budi', password: 'pw');

    final photo = auth.currentUser!.photoUrl!;
    expect(photo, startsWith('$_base/web/image/res.users/7/avatar_128?unique='));
    // Email kosong (false) jatuh ke login.
    expect(auth.currentUser!.email, 'budi');

    server.on('/web/image/res.users/7/avatar_128', result: 'png', cookie: 'sid-2');
    final bytes = await client.fetchBytes(photo);
    expect(bytes, isNotEmpty);
    expect(server.last('/web/image/res.users/7/avatar_128').headers['Cookie'], 'session_id=sid-1');
    // Id sesi yang diputar saat mengunduh gambar ikut tersimpan.
    expect(client.session!.token, 'sid-2');

    await expectLater(client.fetchBytes('https://evil.example/x.png'), throwsA(isA<OdooException>()));
  });

  test('quoted-empty .env values count as empty', () {
    dotenv.testLoad(fileInput: 'ODOO_DB=""\nODOO_BASE_URL="$_base/"\nODOO_VERSION=""\n');
    expect(OdooConfig.database, '');
    expect(OdooConfig.baseUrl, _base);
    expect(OdooVersions.parseMajor(OdooConfig.version), isNull);
  });

  test('a base URL without a scheme gets https', () {
    expect(OdooConfig.originOf('erpindonesia.com'), 'https://erpindonesia.com');
    expect(OdooConfig.originOf(' erp.example.id:8069/web/login '), 'https://erp.example.id:8069');
    expect(OdooConfig.originOf('http://127.0.0.1:8069/'), 'http://127.0.0.1:8069');
    expect(OdooConfig.originOf('https://erp.example.id/odoo'), 'https://erp.example.id');
    expect(OdooConfig.originOf(''), '');
  });

  test('a non-Odoo answer points at ODOO_BASE_URL', () async {
    final result = await auth.signInWithEmailAndPassword(email: 'budi', password: 'pw');
    expect(result.success, isFalse);
    expect(result.errorMessage, contains('ODOO_BASE_URL'));
  });
}
