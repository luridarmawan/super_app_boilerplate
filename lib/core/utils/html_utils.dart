/// Utilities for decoding HTML character entities in text returned by CMS/WordPress APIs.
library;

final RegExp _htmlEntityPattern = RegExp(
  r'&(?:#(\d+)|#[xX]([0-9a-fA-F]+)|([a-zA-Z]+));',
);

const Map<String, String> _namedHtmlEntities = {
  'amp': '&',
  'lt': '<',
  'gt': '>',
  'quot': '"',
  'apos': "'",
  'nbsp': ' ',
  'ndash': '\u2013',
  'mdash': '\u2014',
  'hellip': '\u2026',
  'lsquo': '\u2018',
  'rsquo': '\u2019',
  'sbquo': '\u201A',
  'ldquo': '\u201C',
  'rdquo': '\u201D',
  'bdquo': '\u201E',
  'laquo': '\u00AB',
  'raquo': '\u00BB',
  'bull': '\u2022',
  'middot': '\u00B7',
  'copy': '\u00A9',
  'reg': '\u00AE',
  'trade': '\u2122',
  'times': '\u00D7',
  'divide': '\u00F7',
  'plusmn': '\u00B1',
  'deg': '\u00B0',
  'euro': '\u20AC',
  'pound': '\u00A3',
  'yen': '\u00A5',
  'cent': '\u00A2',
};

/// Decodes common named HTML entities and numeric decimal/hex character
/// references (e.g. `&#8211;`, `&#x2013;`, `&amp;`, `&rsquo;`) in a single pass.
String unescapeHtml(String text) {
  if (!text.contains('&')) return text;

  return text.replaceAllMapped(_htmlEntityPattern, (match) {
    final decimal = match.group(1);
    if (decimal != null) {
      return _fromCodePoint(int.tryParse(decimal)) ?? match.group(0)!;
    }

    final hex = match.group(2);
    if (hex != null) {
      return _fromCodePoint(int.tryParse(hex, radix: 16)) ?? match.group(0)!;
    }

    final name = match.group(3);
    if (name != null) {
      return _namedHtmlEntities[name] ??
          _namedHtmlEntities[name.toLowerCase()] ??
          match.group(0)!;
    }

    return match.group(0)!;
  });
}

String? _fromCodePoint(int? codePoint) {
  if (codePoint == null || codePoint <= 0 || codePoint > 0x10FFFF) {
    return null;
  }
  // Reject UTF-16 surrogate code points.
  if (codePoint >= 0xD800 && codePoint <= 0xDFFF) {
    return null;
  }
  return String.fromCharCode(codePoint);
}
