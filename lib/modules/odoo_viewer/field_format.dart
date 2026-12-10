/// Mengubah nilai kolom Odoo menjadi teks yang layak dibaca, menurut tipe kolomnya.
library;

import 'package:intl/intl.dart';

/// Kosong menurut Odoo: `false`/null, teks kosong, atau relasi tanpa isi. Angka 0 dan boolean
/// tidak dianggap kosong.
bool isEmptyValue(Object? value, String? type) {
  if (type == 'boolean') return value == null;
  if (value == null || value == false) return true;
  if (value is String) return value.trim().isEmpty;
  if (value is List) return value.isEmpty;
  return false;
}

String _stripHtml(String html) => html
    .replaceAll(RegExp(r'<(br|/p|/div|/li)\s*/?>', caseSensitive: false), '\n')
    .replaceAll(RegExp(r'<[^>]+>'), '')
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&amp;', '&')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll(RegExp(r'\n{3,}'), '\n\n')
    .trim();

/// Nama tampilan sebuah relasi: `{id, display_name}` (web_read) atau `[id, nama]` (read).
String relationName(Object? value) {
  if (value is Map) return (value['display_name'] ?? value['name'] ?? '#${value['id']}').toString();
  if (value is List && value.length == 2) return value.last.toString();
  return value?.toString() ?? '';
}

/// Teks untuk [value] dari kolom ber-metadata [meta] (`type`, `selection`, ...).
/// Nilai kosong menghasilkan string kosong.
String formatValue(Object? value, Map<String, dynamic>? meta, {String? locale}) {
  final type = meta?['type']?.toString();
  if (isEmptyValue(value, type)) return '';
  switch (type) {
    case 'boolean':
      return value == true ? 'Yes' : 'No';
    case 'integer':
      return value is num ? NumberFormat.decimalPattern(locale).format(value) : value.toString();
    case 'float':
    case 'monetary':
      return value is num
          ? NumberFormat.decimalPatternDigits(locale: locale, decimalDigits: 2).format(value)
          : value.toString();
    case 'date':
      final date = DateTime.tryParse(value.toString());
      return date == null ? value.toString() : DateFormat.yMMMd(locale).format(date);
    case 'datetime':
      // Odoo mengirim waktu dalam UTC tanpa penanda zona.
      final text = value.toString().replaceFirst(' ', 'T');
      final utc = DateTime.tryParse('${text}Z');
      return utc == null
          ? value.toString()
          : DateFormat.yMMMd(locale).add_Hm().format(utc.toLocal());
    case 'selection':
      final options = meta?['selection'];
      if (options is List) {
        for (final option in options) {
          if (option is List && option.length == 2 && option.first == value) {
            return option.last.toString();
          }
        }
      }
      return value.toString();
    case 'many2one':
    case 'reference':
    case 'many2one_reference':
      return relationName(value);
    case 'one2many':
    case 'many2many':
      if (value is! List) return value.toString();
      // Baris yang sudah membawa nama ditampilkan; daftar id saja cukup dihitung.
      final names = [
        for (final item in value)
          if (item is Map) relationName(item),
      ];
      return names.isEmpty ? '${value.length} record(s)' : names.join(', ');
    case 'html':
      return _stripHtml(value.toString());
    case 'binary':
      return '[file]';
    default:
      return value is String ? value : value.toString();
  }
}

/// Bentuk "specification" untuk membaca [fieldNames] lewat web_read/web_search_read.
/// Relasi diminta beserta nama tampilannya; kolom yang tidak dikenal model dilewati.
Map<String, dynamic> buildSpecification(
  Iterable<String> fieldNames,
  Map<String, Map<String, dynamic>> fields, {
  int relationLimit = 40,
}) {
  final spec = <String, dynamic>{};
  for (final name in fieldNames) {
    final meta = fields[name];
    if (meta == null) continue;
    switch (meta['type']) {
      case 'many2one':
        spec[name] = {
          'fields': {'display_name': <String, dynamic>{}},
        };
      case 'one2many':
      case 'many2many':
        spec[name] = {
          'fields': {'display_name': <String, dynamic>{}},
          'limit': relationLimit,
        };
      case 'binary':
        // Isi berkas tidak diunduh; gambar diambil lewat /web/image.
        break;
      default:
        spec[name] = <String, dynamic>{};
    }
  }
  return spec;
}
