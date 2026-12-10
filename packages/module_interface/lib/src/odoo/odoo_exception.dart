/// Kesalahan dari server Odoo (envelope JSON-RPC `error`) atau dari klien Odoo sendiri.
class OdooException implements Exception {
  OdooException(this.message, {this.code, this.name, this.debug});

  /// Pesan yang layak ditampilkan ke user.
  final String message;

  /// Kode JSON-RPC (`100` = sesi berakhir, `200` = error server), atau kode klien
  /// seperti [mfaRequired] dan [notConfigured].
  final Object? code;

  /// Nama exception di server, mis. `odoo.exceptions.AccessDenied`.
  final String? name;

  /// Traceback server (hanya untuk log).
  final String? debug;

  static const String mfaRequired = 'mfa_required';
  static const String notConfigured = 'not_configured';
  static const String notAuthenticated = 'not_authenticated';
  static const String badResponse = 'bad_response';

  /// Sesi tidak berlaku lagi; user harus login ulang.
  bool get isSessionExpired =>
      code == 100 || code == notAuthenticated || (name?.endsWith('SessionExpiredException') ?? false);

  /// Login atau sandi salah.
  bool get isAccessDenied => name == 'odoo.exceptions.AccessDenied';

  /// User tidak berhak atas record/model yang diminta.
  bool get isAccessError => name == 'odoo.exceptions.AccessError';

  /// Data ditolak aturan bisnis (`UserError`, `ValidationError`).
  bool get isValidation =>
      name == 'odoo.exceptions.UserError' || name == 'odoo.exceptions.ValidationError';

  /// Bentuk dari bagian `error` respons JSON-RPC Odoo.
  factory OdooException.fromRpcError(Map<String, dynamic> error) {
    final data = error['data'];
    String? name;
    String? message;
    String? debug;
    if (data is Map) {
      name = data['name']?.toString();
      debug = data['debug']?.toString();
      final text = data['message']?.toString();
      if (text != null && text.trim().isNotEmpty) message = text.trim();
    }
    message ??= error['message']?.toString() ?? 'Permintaan ke Odoo gagal';
    return OdooException(message, code: error['code'], name: name, debug: debug);
  }

  @override
  String toString() => 'OdooException(${name ?? code ?? '-'}): $message';
}
