import 'dart:convert';
import 'dart:typed_data';

/// Satu entri menu Odoo (aplikasi, submenu, atau menu yang membuka layar).
class OdooMenu {
  const OdooMenu({
    required this.id,
    required this.name,
    this.xmlId = '',
    this.actionId,
    this.actionModel,
    this.childIds = const [],
    this.webIcon,
    this.iconBytes,
  });

  final int id;
  final String name;

  /// Id eksternal, mis. `sale.sale_menu_root`. Bisa kosong.
  final String xmlId;

  /// Action yang dibuka menu ini; null untuk menu yang hanya berisi submenu.
  final int? actionId;

  /// Jenis action, mis. `ir.actions.act_window` (daftar/form sebuah model).
  final String? actionModel;
  final List<int> childIds;

  /// Lokasi ikon aplikasi: "modul,path/ke/icon.png". Hanya ada di menu utama.
  final String? webIcon;

  /// Isi ikon aplikasi dari server, bila berupa gambar raster.
  final Uint8List? iconBytes;

  /// True bila menu membuka daftar/form sebuah model.
  bool get opensWindow => actionId != null && actionModel == 'ir.actions.act_window';

  /// Baca satu entri `load_menus`. Odoo 19 memakai kunci snake_case (`action_id`); kunci
  /// camelCase versi lama tetap dikenali.
  factory OdooMenu.fromJson(Map<dynamic, dynamic> json) {
    T? pick<T>(String snake, String camel) {
      final value = json[snake] ?? json[camel];
      return value is T ? value : null;
    }

    Uint8List? icon;
    final data = pick<String>('web_icon_data', 'webIconData');
    final mime = pick<String>('web_icon_data_mimetype', 'webIconDataMimetype') ?? '';
    if (data != null && data.isNotEmpty && !mime.contains('svg')) {
      try {
        icon = base64Decode(data);
      } catch (_) {
        icon = null;
      }
    }
    final children = json['children'];
    return OdooMenu(
      id: json['id'] is int ? json['id'] as int : 0,
      name: json['name']?.toString() ?? '',
      xmlId: json['xmlid'] is String ? json['xmlid'] as String : '',
      actionId: pick<int>('action_id', 'actionID'),
      actionModel: pick<String>('action_model', 'actionModel'),
      childIds: [
        if (children is List)
          for (final child in children)
            if (child is int) child,
      ],
      webIcon: pick<String>('web_icon', 'webIcon'),
      iconBytes: icon,
    );
  }
}

/// Seluruh menu yang tampil bagi user, dari `OdooClient.loadMenus`.
class OdooMenuTree {
  const OdooMenuTree({required this.rootIds, required this.byId});

  /// Id menu utama (aplikasi), berurutan seperti di Odoo.
  final List<int> rootIds;
  final Map<int, OdooMenu> byId;

  OdooMenu? operator [](int id) => byId[id];

  /// Menu utama (aplikasi).
  List<OdooMenu> get apps => [
    for (final id in rootIds)
      if (byId[id] != null) byId[id]!,
  ];

  List<OdooMenu> childrenOf(int id) => [
    for (final child in byId[id]?.childIds ?? const <int>[])
      if (byId[child] != null) byId[child]!,
  ];

  factory OdooMenuTree.fromJson(Map<dynamic, dynamic> json) {
    final byId = <int, OdooMenu>{};
    json.forEach((key, value) {
      if (key == 'root' || value is! Map) return;
      final menu = OdooMenu.fromJson(value);
      if (menu.id != 0) byId[menu.id] = menu;
    });
    final root = json['root'];
    final children = root is Map ? root['children'] : null;
    return OdooMenuTree(
      rootIds: [
        if (children is List)
          for (final id in children)
            if (id is int) id,
      ],
      byId: byId,
    );
  }
}

/// Action jendela (`ir.actions.act_window`): model yang dibuka dan tampilan yang dipakai.
class OdooAction {
  const OdooAction({
    required this.id,
    required this.name,
    required this.type,
    this.resModel = '',
    this.views = const [],
    this.domain,
    this.context = '',
    this.limit = 80,
    this.searchViewId,
  });

  final int id;
  final String name;

  /// Jenis action, mis. `ir.actions.act_window`.
  final String type;
  final String resModel;

  /// Pasangan (id tampilan atau null, jenis): `(124, 'list')`, `(null, 'form')`.
  final List<({int? id, String type})> views;

  /// Filter bawaan: ekspresi Python (String), daftar, atau null.
  final Object? domain;

  /// Konteks sebagai ekspresi Python, mis. `{'search_default_sales': 1}`.
  final String context;
  final int limit;
  final int? searchViewId;

  bool get isWindow => type == 'ir.actions.act_window';

  /// Id tampilan untuk [type]; null bila action tidak menyebutnya.
  int? viewId(String type) {
    for (final view in views) {
      if (view.type == type) return view.id;
    }
    return null;
  }

  bool hasView(String type) => views.any((view) => view.type == type);

  factory OdooAction.fromJson(Map<dynamic, dynamic> json) {
    final views = json['views'];
    final search = json['search_view_id'];
    final domain = json['domain'];
    final context = json['context'];
    return OdooAction(
      id: json['id'] is int ? json['id'] as int : 0,
      name: (json['display_name'] ?? json['name'] ?? '').toString(),
      type: json['type']?.toString() ?? '',
      resModel: json['res_model'] is String ? json['res_model'] as String : '',
      views: [
        if (views is List)
          for (final view in views)
            if (view is List && view.length >= 2)
              (id: view[0] is int ? view[0] as int : null, type: view[1].toString()),
      ],
      domain: domain is String || domain is List ? domain : null,
      context: context is String ? context : (context is Map ? jsonEncode(context) : ''),
      limit: json['limit'] is int ? json['limit'] as int : 80,
      searchViewId: search is List && search.isNotEmpty && search.first is int
          ? search.first as int
          : null,
    );
  }
}

/// Definisi tampilan sebuah model, dari `OdooClient.getViews`.
class OdooViews {
  const OdooViews({required this.model, required this.archs, required this.fields});

  final String model;

  /// XML tampilan per jenis: `list`, `form`, `search`, ...
  final Map<String, String> archs;

  /// Metadata kolom model: `type`, `string`, `selection`, `relation`, ...
  final Map<String, Map<String, dynamic>> fields;

  factory OdooViews.fromJson(String model, Map<dynamic, dynamic> json) {
    final views = json['views'];
    final models = json['models'];
    final entry = models is Map ? models[model] : null;
    // Odoo 17+: models[model].fields; versi lama: models[model] langsung berisi kolom.
    final rawFields = entry is Map ? (entry['fields'] is Map ? entry['fields'] : entry) : null;
    return OdooViews(
      model: model,
      archs: {
        if (views is Map)
          for (final type in views.keys)
            if (views[type] is Map && views[type]['arch'] != null)
              type.toString(): views[type]['arch'].toString(),
      },
      fields: {
        if (rawFields is Map)
          for (final name in rawFields.keys)
            if (rawFields[name] is Map)
              name.toString(): Map<String, dynamic>.from(rawFields[name] as Map),
      },
    );
  }
}

/// Satu halaman record dari `OdooClient.webSearchRead`.
class OdooPage {
  const OdooPage({required this.records, required this.length});

  final List<Map<String, dynamic>> records;

  /// Jumlah seluruh record yang cocok di server.
  final int length;
}
