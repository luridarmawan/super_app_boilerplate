/// Membaca XML definisi tampilan Odoo (`arch`) menjadi struktur sederhana yang bisa digambar:
/// kolom daftar, bagian-bagian form, dan filter pencarian.
library;

import 'package:xml/xml.dart';

import 'py_expr.dart';

/// Satu `<field>` di tampilan.
class ViewField {
  const ViewField({
    required this.name,
    this.label,
    this.widget,
    this.invisible = const [],
  });

  final String name;

  /// Label dari atribut `string`; null berarti pakai label kolom model.
  final String? label;

  /// Atribut `widget`, mis. `image`, `monetary`, `badge`.
  final String? widget;

  /// Kondisi `invisible` milik field ini dan semua pembungkusnya; field tampil hanya bila
  /// semuanya salah.
  final List<String> invisible;

  /// Tampil untuk [record]? Kondisi yang tidak bisa dihitung dianggap "tampil".
  bool isVisible(Map<String, dynamic> record) =>
      !invisible.any((condition) => pyCondition(condition, record, onError: false));
}

/// Nilai atribut yang berarti "selalu": `1`, `True`, `true`.
bool _always(String? value) => const {'1', 'True', 'true'}.contains(value?.trim());

XmlElement? _root(String arch) {
  try {
    return XmlDocument.parse(arch).rootElement;
  } on XmlException {
    return null;
  }
}

/// Kolom tampilan daftar (`<list>`; `<tree>` di versi lama), tanpa yang disembunyikan.
List<ViewField> parseListColumns(String arch) {
  final root = _root(arch);
  if (root == null) return const [];
  final columns = <ViewField>[];
  final seen = <String>{};
  for (final node in root.childElements) {
    if (node.name.local != 'field') continue;
    final name = node.getAttribute('name');
    if (name == null || !seen.add(name)) continue;
    if (_always(node.getAttribute('column_invisible')) || _always(node.getAttribute('invisible'))) {
      continue;
    }
    // Kolom opsional yang bawaannya tersembunyi tidak ditampilkan.
    if (node.getAttribute('optional') == 'hide') continue;
    columns.add(
      ViewField(
        name: name,
        label: node.getAttribute('string'),
        widget: node.getAttribute('widget'),
      ),
    );
  }
  return columns;
}

/// Satu `<filter>` bernama di tampilan pencarian.
class SearchFilter {
  const SearchFilter({required this.domain, required this.group});

  /// Domain sebagai ekspresi Python.
  final String domain;

  /// Nomor kelompok: filter bersebelahan (tanpa `<separator/>` di antaranya) satu kelompok.
  /// Filter aktif dalam satu kelompok digabung dengan ATAU; antar kelompok dengan DAN.
  final int group;
}

/// Filter bernama di tampilan pencarian, dipakai untuk `search_default_<nama>` di konteks
/// action.
Map<String, SearchFilter> parseSearchFilters(String arch) {
  final root = _root(arch);
  if (root == null) return const {};
  final filters = <String, SearchFilter>{};
  var group = 0;
  void walk(XmlElement parent) {
    for (final node in parent.childElements) {
      if (node.name.local == 'filter') {
        final name = node.getAttribute('name');
        final domain = node.getAttribute('domain');
        if (name != null && domain != null && domain.trim().isNotEmpty) {
          filters[name] = SearchFilter(domain: domain, group: group);
        }
      } else {
        // Pemisah, field, atau grup memutus kelompok filter.
        group++;
        walk(node);
        group++;
      }
    }
  }

  walk(root);
  return filters;
}

/// Satu bagian form: grup atau tab, dengan field di dalamnya.
class FormSection {
  FormSection(this.title);

  /// Judul grup/tab; null untuk bagian tanpa judul.
  final String? title;
  final List<ViewField> fields = [];
}

/// Hasil membaca tampilan form.
class FormLayout {
  const FormLayout({required this.sections, required this.fieldNames, this.imageField});

  final List<FormSection> sections;

  /// Semua field yang disebut form, termasuk yang tersembunyi: nilainya dibutuhkan untuk
  /// menghitung kondisi `invisible`.
  final Set<String> fieldNames;

  /// Field gambar utama (foto kontak, gambar produk), bila ada.
  final String? imageField;
}

/// Baca tampilan form menjadi bagian-bagian berurutan. Tata letak Odoo (kolom, tab) diratakan:
/// tiap `<group string>` dan tiap `<page>` menjadi satu bagian.
FormLayout parseFormLayout(String arch) {
  final root = _root(arch);
  if (root == null) return const FormLayout(sections: [], fieldNames: {});
  final sections = <FormSection>[FormSection(null)];
  final names = <String>{};
  String? imageField;

  void walk(XmlElement node, List<String> hidden, bool inButton) {
    final tag = node.name.local;
    // Bagian yang bukan isi record: obrolan, tombol aksi di kepala form, templat.
    if (tag == 'chatter' || tag == 'header' || tag == 'templates' || tag == 'footer') return;
    final cls = node.getAttribute('class') ?? '';
    if (cls.contains('oe_chatter')) return;

    final own = node.getAttribute('invisible');
    if (_always(own)) {
      // Selalu tersembunyi: field di dalamnya tetap dicatat karena bisa dipakai kondisi lain.
      for (final field in [if (tag == 'field') node, ...node.findAllElements('field')]) {
        final name = field.getAttribute('name');
        if (name != null) names.add(name);
      }
      return;
    }
    final conditions = own == null || own.trim().isEmpty ? hidden : [...hidden, own];

    if (tag == 'field') {
      final name = node.getAttribute('name');
      if (name == null) return;
      names.add(name);
      final widget = node.getAttribute('widget');
      if (imageField == null && widget != null && widget.contains('image')) {
        imageField = name;
        return;
      }
      // Angka ringkasan di tombol statistik bukan isi form.
      if (inButton) return;
      sections.last.fields.add(
        ViewField(
          name: name,
          label: node.getAttribute('string'),
          widget: widget,
          invisible: conditions,
        ),
      );
      // Isi <field> adalah sub-tampilan relasi (baris detail); tidak diturunkan.
      return;
    }

    final title = node.getAttribute('string');
    if ((tag == 'group' || tag == 'page') && title != null && title.trim().isNotEmpty) {
      sections.add(FormSection(title.trim()));
    } else if (tag == 'page' || tag == 'notebook') {
      sections.add(FormSection(null));
    }
    for (final child in node.childElements) {
      walk(child, conditions, inButton || tag == 'button');
    }
    // Field setelah grup/tab berjudul tidak ikut ke bagian itu.
    if ((tag == 'group' && title != null && title.trim().isNotEmpty) || tag == 'notebook') {
      sections.add(FormSection(null));
    }
  }

  walk(root, const [], false);
  return FormLayout(
    sections: [
      for (final section in sections)
        if (section.fields.isNotEmpty) section,
    ],
    fieldNames: names,
    imageField: imageField,
  );
}

/// Ubah domain ber-DAN implisit (`[a, b]`) menjadi satu ekspresi berawalan (`['&', a, b]`),
/// supaya bisa digabung dengan ATAU.
List<dynamic> _explicit(List<dynamic> domain) {
  var pending = 0; // operand yang masih ditunggu operator sebelumnya
  var expressions = 0;
  for (final term in domain) {
    if (pending == 0) {
      expressions++;
      pending = 1;
    }
    if (term == '|' || term == '&') {
      pending += 1;
    } else if (term != '!') {
      pending -= 1;
    }
  }
  return [for (var i = 1; i < expressions; i++) '&', ...domain];
}

/// Domain bawaan sebuah action: domain action itu sendiri ditambah filter `search_default_*`
/// dari konteksnya. [skipped] diisi keterangan bagian yang tidak bisa dihitung (dan karena itu
/// tidak diterapkan).
List<dynamic> actionDomain({
  required Object? domain,
  required String context,
  required Map<String, SearchFilter> searchFilters,
  required Map<String, dynamic> env,
  List<String>? skipped,
}) {
  final result = <dynamic>[];

  if (domain is List) {
    result.addAll(domain);
  } else if (domain is String && domain.trim().isNotEmpty) {
    try {
      final value = pyEval(domain, env);
      if (value is List) {
        result.addAll(value);
      } else if (pyTruthy(value)) {
        skipped?.add('action domain');
      }
    } on PyExprError {
      skipped?.add('action domain');
    }
  }

  Object? parsedContext;
  if (context.trim().isNotEmpty) {
    try {
      parsedContext = pyEval(context, env);
    } on PyExprError {
      parsedContext = null;
      // Konteks tidak terbaca: filter bawaan tidak diketahui.
      if (context.contains('search_default_')) skipped?.add('default filters');
    }
  }
  if (parsedContext is Map) {
    // Filter aktif per kelompok, berurutan seperti di tampilan pencarian.
    final byGroup = <int, List<List<dynamic>>>{};
    for (final entry in parsedContext.entries) {
      final key = entry.key.toString();
      if (!key.startsWith('search_default_') || !pyTruthy(entry.value)) continue;
      final name = key.substring('search_default_'.length);
      final filter = searchFilters[name];
      // Bukan filter bernama (mis. search_default_partner_id): dilewati.
      if (filter == null) continue;
      try {
        final value = pyEval(filter.domain, env);
        if (value is List) {
          if (value.isNotEmpty) byGroup.putIfAbsent(filter.group, () => []).add(value);
        } else {
          skipped?.add('filter "$name"');
        }
      } on PyExprError {
        skipped?.add('filter "$name"');
      }
    }
    for (final group in byGroup.keys.toList()..sort()) {
      final domains = byGroup[group]!;
      if (domains.length == 1) {
        result.addAll(domains.single);
      } else {
        result.addAll([
          for (var i = 1; i < domains.length; i++) '|',
          for (final item in domains) ..._explicit(item),
        ]);
      }
    }
  }
  return result;
}
