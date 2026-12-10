import 'package:flutter/foundation.dart';

/// Pembungkus perbedaan antar versi Odoo: path endpoint dan bentuk payload.
///
/// [OdooClient] tidak pernah menulis path atau payload sendiri; semuanya lewat kelas ini.
/// Versi baru cukup meng-extend versi terdekat dan menimpa yang berubah, lalu didaftarkan
/// lewat [OdooVersions.register].
abstract class OdooApi {
  const OdooApi();

  /// Versi mayor Odoo, mis. 19.
  int get major;

  /// Nama cookie sesi.
  String get sessionCookieName => 'session_id';

  String get authenticatePath => '/web/session/authenticate';
  String get sessionInfoPath => '/web/session/get_session_info';
  String get logoutPath => '/web/session/destroy';
  String get changePasswordPath => '/web/session/change_password';
  String get databaseListPath => '/web/database/list';

  /// Endpoint pemanggilan method model (ORM).
  String callKwPath(String model, String method) => '/web/dataset/call_kw/$model/$method';

  Map<String, dynamic> authenticateParams({
    required String db,
    required String login,
    required String password,
  }) => {'db': db, 'login': login, 'password': password};

  Map<String, dynamic> callKwParams({
    required String model,
    required String method,
    required List<dynamic> args,
    required Map<String, dynamic> kwargs,
  }) => {'model': model, 'method': method, 'args': args, 'kwargs': kwargs};

  Map<String, dynamic> changePasswordParams({
    required String currentPassword,
    required String newPassword,
  }) => {
    'fields': [
      {'name': 'old_pwd', 'value': currentPassword},
      {'name': 'new_password', 'value': newPassword},
      {'name': 'confirm_pwd', 'value': newPassword},
    ],
  };

  /// Daftar nama modul yang terpasang di server (boleh dibaca user biasa).
  String get installedModulesPath => '/web/session/modules';

  /// Pemanggilan untuk menanyakan hak [operation] (`read`, `create`, `write`, `unlink`) pada
  /// [model]; [ids] kosong berarti hak di tingkat model, berisi berarti record itu juga dihitung.
  ({String method, List<dynamic> args}) accessCheck(List<int> ids, String operation) =>
      (method: 'has_access', args: [ids, operation]);

  /// Pemanggilan pada `res.users` untuk menanyakan keanggotaan grup [groupXmlId] milik [uid].
  ({String method, List<dynamic> args}) groupCheck(int uid, String groupXmlId) => (
    method: 'has_group',
    args: [
      [uid],
      groupXmlId,
    ],
  );

  /// Pemanggilan pada `ir.ui.menu` untuk memuat menu yang tampil bagi user.
  ({String method, List<dynamic> args}) get menuLoad => (method: 'load_menus', args: [false]);

  /// Memuat definisi sebuah action dari id-nya.
  String get actionLoadPath => '/web/action/load';

  /// Method model untuk mengambil definisi tampilan (XML + metadata kolom).
  String get viewsMethod => 'get_views';

  /// Method model untuk membaca record menurut "specification" (kolom dan sub-kolom relasi).
  String get specSearchReadMethod => 'web_search_read';
  String get specReadMethod => 'web_read';

  /// Path gambar sebuah record, mis. foto user. Butuh kredensial sesi saat diunduh.
  String imagePath(String model, int id, String field) => '/web/image/$model/$id/$field';
}

/// Odoo 19.
class Odoo19Api extends OdooApi {
  const Odoo19Api();

  @override
  int get major => 19;
}

/// Odoo 20. Endpoint sesi web dan `call_kw` sama dengan 19; perbedaan yang ditemukan kelak
/// ditimpa di sini.
class Odoo20Api extends Odoo19Api {
  const Odoo20Api();

  @override
  int get major => 20;
}

/// Registry versi Odoo yang didukung. Versi dipilih lewat `ODOO_VERSION` di `.env`
/// (`19`, `20`, atau `auto` untuk mengikuti versi server).
class OdooVersions {
  OdooVersions._();

  static final Map<int, OdooApi> _apis = {19: const Odoo19Api(), 20: const Odoo20Api()};

  /// Versi mayor yang tersedia, urut naik.
  static List<int> get supported => _apis.keys.toList()..sort();

  /// Daftarkan (atau timpa) adapter sebuah versi.
  static void register(OdooApi api) {
    _apis[api.major] = api;
  }

  /// Adapter untuk [major]. Versi yang belum terdaftar memakai versi terdaftar terdekat di
  /// bawahnya (atau yang terendah bila server lebih tua), dengan peringatan di log.
  static OdooApi forMajor(int major) {
    final exact = _apis[major];
    if (exact != null) return exact;
    final versions = supported;
    final lower = versions.where((v) => v < major);
    final chosen = lower.isNotEmpty ? lower.last : versions.first;
    debugPrint('[ODOO] Odoo $major belum punya adapter, memakai adapter Odoo $chosen');
    return _apis[chosen]!;
  }

  /// Baca nilai `ODOO_VERSION`: "19", "20.0", "saas~19.1" → mayor; kosong/"auto" → null.
  static int? parseMajor(String? value) {
    if (value == null) return null;
    final match = RegExp(r'(\d+)').firstMatch(value);
    return match == null ? null : int.tryParse(match.group(1)!);
  }
}
