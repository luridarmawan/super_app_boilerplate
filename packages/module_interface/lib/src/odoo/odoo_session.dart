/// Cara kredensial dikirim ke Odoo.
enum OdooAuthScheme {
  /// Cookie sesi web (`session_id`), hasil `/web/session/authenticate`. Baku.
  cookie,

  /// `Authorization: Bearer <token>`: API key Odoo, atau JWT bila server memasang modul yang
  /// menerimanya di rute yang dipakai.
  bearer,
}

/// Sesi Odoo yang sedang aktif.
class OdooSession {
  const OdooSession({
    required this.token,
    required this.baseUrl,
    required this.db,
    required this.uid,
    required this.major,
    this.scheme = OdooAuthScheme.cookie,
    this.login,
    this.name,
    this.partnerId,
    this.companyId,
    this.context = const {},
    this.isAdmin = false,
    this.isSystem = false,
    this.isInternalUser = true,
  });

  /// Nilai kredensial: isi cookie sesi, atau token Bearer.
  final String token;
  final OdooAuthScheme scheme;

  /// Origin server, tanpa garis miring di akhir.
  final String baseUrl;
  final String db;

  /// Id `res.users`.
  final int uid;

  /// Versi mayor Odoo server.
  final int major;
  final String? login;
  final String? name;
  final int? partnerId;
  final int? companyId;

  /// `user_context` (bahasa, zona waktu, ...) yang ikut dikirim di setiap pemanggilan model.
  final Map<String, dynamic> context;

  /// Punya hak administrasi (grup Access Rights).
  final bool isAdmin;

  /// Punya hak pengaturan sistem (grup Settings).
  final bool isSystem;

  /// User internal (karyawan); false untuk user portal.
  final bool isInternalUser;

  OdooSession copyWith({String? token, String? name, Map<String, dynamic>? context}) {
    return OdooSession(
      token: token ?? this.token,
      scheme: scheme,
      baseUrl: baseUrl,
      db: db,
      uid: uid,
      major: major,
      login: login,
      name: name ?? this.name,
      partnerId: partnerId,
      companyId: companyId,
      context: context ?? this.context,
      isAdmin: isAdmin,
      isSystem: isSystem,
      isInternalUser: isInternalUser,
    );
  }

  Map<String, dynamic> toJson() => {
    'token': token,
    'scheme': scheme.name,
    'baseUrl': baseUrl,
    'db': db,
    'uid': uid,
    'major': major,
    'login': login,
    'name': name,
    'partnerId': partnerId,
    'companyId': companyId,
    'context': context,
    'isAdmin': isAdmin,
    'isSystem': isSystem,
    'isInternalUser': isInternalUser,
  };

  static OdooSession? fromJson(Map<String, dynamic> json) {
    final token = json['token']?.toString() ?? '';
    final uid = json['uid'];
    final major = json['major'];
    if (token.isEmpty || uid is! int || major is! int) return null;
    final context = json['context'];
    return OdooSession(
      token: token,
      scheme: OdooAuthScheme.values.firstWhere(
        (s) => s.name == json['scheme'],
        orElse: () => OdooAuthScheme.cookie,
      ),
      baseUrl: json['baseUrl']?.toString() ?? '',
      db: json['db']?.toString() ?? '',
      uid: uid,
      major: major,
      login: json['login']?.toString(),
      name: json['name']?.toString(),
      partnerId: json['partnerId'] is int ? json['partnerId'] as int : null,
      companyId: json['companyId'] is int ? json['companyId'] as int : null,
      context: context is Map ? Map<String, dynamic>.from(context) : const {},
      isAdmin: json['isAdmin'] == true,
      isSystem: json['isSystem'] == true,
      isInternalUser: json['isInternalUser'] != false,
    );
  }
}
