/// Evaluator untuk potongan ekspresi Python yang dipakai Odoo di definisi tampilan:
/// `invisible="not is_company and type == 'contact'"`, `domain="[('state', '=', 'sale')]"`,
/// `context="{'search_default_sales': 1}"`.
///
/// Yang didukung: `and`/`or`/`not`, perbandingan (`==`, `!=`, `<`, `<=`, `>`, `>=`, `in`,
/// `not in`), minus unary, literal (angka, string, `True`/`False`/`None`), list, tuple, dict,
/// nama variabel, akses atribut (`parent.state`), dan indeks (`ids[0]`). Pemanggilan fungsi (`context_today()`,
/// `datetime...`) tidak didukung dan melempar [PyExprError]; pemanggil memutuskan apa yang
/// dilakukan bila sebuah ekspresi tidak bisa dihitung.
library;

class PyExprError implements Exception {
  PyExprError(this.message);
  final String message;
  @override
  String toString() => 'PyExprError: $message';
}

/// Hitung [source] dengan variabel dari [env]. Nama yang tidak ada di [env] bernilai `false`,
/// seperti kolom Odoo yang kosong.
Object? pyEval(String source, [Map<String, dynamic> env = const {}]) {
  final parser = _Parser(_tokenize(source), env);
  final value = parser.parseExpression();
  if (!parser.atEnd) throw PyExprError('Sisa ekspresi tidak dikenali: ${parser.peek.text}');
  return value;
}

/// Kebenaran ala Python, dengan nilai kosong Odoo (`false`) ikut dianggap salah.
bool pyTruthy(Object? value) {
  if (value == null || value == false) return false;
  if (value is num) return value != 0;
  if (value is String) return value.isNotEmpty;
  if (value is List) return value.isNotEmpty;
  if (value is Map) return value.isNotEmpty;
  return true;
}

/// Hitung [source] sebagai kondisi. [onError] dipakai bila ekspresinya tidak didukung.
bool pyCondition(String source, Map<String, dynamic> env, {required bool onError}) {
  try {
    return pyTruthy(pyEval(source, env));
  } on PyExprError {
    return onError;
  }
}

enum _Kind { number, string, name, op, end }

class _Token {
  const _Token(this.kind, this.text, [this.value]);
  final _Kind kind;
  final String text;
  final Object? value;
}

const _keywords = {'and', 'or', 'not', 'in', 'is'};

List<_Token> _tokenize(String source) {
  final tokens = <_Token>[];
  var i = 0;
  bool isDigit(String c) => c.compareTo('0') >= 0 && c.compareTo('9') <= 0;
  bool isNameStart(String c) => RegExp(r'[A-Za-z_]').hasMatch(c);
  bool isNamePart(String c) => RegExp(r'[A-Za-z0-9_]').hasMatch(c);

  while (i < source.length) {
    final c = source[i];
    if (c.trim().isEmpty) {
      i++;
    } else if (isDigit(c) || (c == '.' && i + 1 < source.length && isDigit(source[i + 1]))) {
      final start = i;
      while (i < source.length && (isDigit(source[i]) || source[i] == '.')) {
        i++;
      }
      final text = source.substring(start, i);
      tokens.add(_Token(_Kind.number, text, num.parse(text)));
    } else if (c == '"' || c == "'") {
      final buffer = StringBuffer();
      i++;
      var closed = false;
      while (i < source.length) {
        final ch = source[i];
        if (ch == r'\' && i + 1 < source.length) {
          final next = source[i + 1];
          buffer.write(switch (next) {
            'n' => '\n',
            't' => '\t',
            _ => next,
          });
          i += 2;
        } else if (ch == c) {
          closed = true;
          i++;
          break;
        } else {
          buffer.write(ch);
          i++;
        }
      }
      if (!closed) throw PyExprError('String tidak ditutup');
      tokens.add(_Token(_Kind.string, buffer.toString(), buffer.toString()));
    } else if (isNameStart(c)) {
      final start = i;
      while (i < source.length && isNamePart(source[i])) {
        i++;
      }
      final text = source.substring(start, i);
      tokens.add(_Token(_keywords.contains(text) ? _Kind.op : _Kind.name, text));
    } else {
      final two = i + 1 < source.length ? source.substring(i, i + 2) : '';
      if (const ['==', '!=', '<=', '>='].contains(two)) {
        tokens.add(_Token(_Kind.op, two));
        i += 2;
      } else if ('<>()[]{},:.-+'.contains(c)) {
        tokens.add(_Token(_Kind.op, c));
        i++;
      } else {
        throw PyExprError('Karakter tidak dikenali: $c');
      }
    }
  }
  tokens.add(const _Token(_Kind.end, ''));
  return tokens;
}

class _Parser {
  _Parser(this.tokens, this.env);

  final List<_Token> tokens;
  final Map<String, dynamic> env;
  int pos = 0;

  _Token get peek => tokens[pos];
  bool get atEnd => peek.kind == _Kind.end;
  bool isOp(String text) => peek.kind == _Kind.op && peek.text == text;

  bool accept(String text) {
    if (!isOp(text)) return false;
    pos++;
    return true;
  }

  void expect(String text) {
    if (!accept(text)) throw PyExprError('Diharapkan "$text", ada "${peek.text}"');
  }

  // Seperti Python, `a or b` dan `a and b` mengembalikan operannya, bukan bool.
  Object? parseExpression() {
    var left = parseAnd();
    while (accept('or')) {
      final right = parseAnd();
      left = pyTruthy(left) ? left : right;
    }
    return left;
  }

  Object? parseAnd() {
    var left = parseNot();
    while (accept('and')) {
      final right = parseNot();
      left = pyTruthy(left) ? right : left;
    }
    return left;
  }

  Object? parseNot() {
    if (accept('not')) return !pyTruthy(parseNot());
    return parseComparison();
  }

  Object? parseComparison() {
    var left = parseUnary();
    var result = true;
    var chained = false;
    while (true) {
      String? op;
      if (peek.kind == _Kind.op && const ['==', '!=', '<', '<=', '>', '>=', 'in'].contains(peek.text)) {
        op = peek.text;
        pos++;
      } else if (isOp('not') && tokens[pos + 1].kind == _Kind.op && tokens[pos + 1].text == 'in') {
        op = 'not in';
        pos += 2;
      } else if (isOp('is')) {
        pos++;
        op = accept('not') ? '!=' : '==';
      }
      if (op == null) break;
      final right = parseUnary();
      result = result && _compare(op, left, right);
      left = right;
      chained = true;
    }
    return chained ? result : left;
  }

  Object? parseUnary() {
    if (accept('-')) {
      final value = parseUnary();
      if (value is num) return -value;
      throw PyExprError('Minus pada nilai bukan angka');
    }
    if (accept('+')) return parseUnary();
    return parsePostfix();
  }

  Object? parsePostfix() {
    var value = parseAtom();
    while (true) {
      if (accept('.')) {
        if (peek.kind != _Kind.name) throw PyExprError('Nama atribut diharapkan');
        final name = peek.text;
        pos++;
        if (isOp('(')) throw PyExprError('Pemanggilan method tidak didukung: .$name()');
        if (value is Map) {
          value = value.containsKey(name) ? value[name] : false;
        } else if (value == null || value == false) {
          value = false;
        } else {
          throw PyExprError('Atribut .$name tidak didukung');
        }
      } else if (isOp('(')) {
        throw PyExprError('Pemanggilan fungsi tidak didukung');
      } else if (accept('[')) {
        final index = parseExpression();
        expect(']');
        if (value is List && index is int) {
          final at = index < 0 ? value.length + index : index;
          if (at < 0 || at >= value.length) throw PyExprError('Indeks di luar jangkauan');
          value = value[at];
        } else if (value is Map) {
          value = value.containsKey(index.toString()) ? value[index.toString()] : false;
        } else {
          throw PyExprError('Indeks pada nilai yang bukan daftar');
        }
      } else {
        return value;
      }
    }
  }

  Object? parseAtom() {
    final token = peek;
    switch (token.kind) {
      case _Kind.number:
      case _Kind.string:
        pos++;
        return token.value;
      case _Kind.name:
        pos++;
        switch (token.text) {
          case 'True':
          case 'true':
            return true;
          case 'False':
          case 'false':
            return false;
          case 'None':
            return null;
        }
        if (isOp('(')) throw PyExprError('Pemanggilan fungsi tidak didukung: ${token.text}()');
        return env.containsKey(token.text) ? env[token.text] : false;
      case _Kind.op:
        if (accept('(')) return _sequence(')', tupleSyntax: true);
        if (accept('[')) return _sequence(']');
        if (accept('{')) return _dict();
        throw PyExprError('Tidak dikenali: ${token.text}');
      case _Kind.end:
        throw PyExprError('Ekspresi terpotong');
    }
  }

  /// List `[a, b]` atau tuple `(a, b)`; `(a)` tanpa koma adalah pengelompokan biasa.
  Object? _sequence(String close, {bool tupleSyntax = false}) {
    final items = <Object?>[];
    var sawComma = false;
    while (!isOp(close)) {
      items.add(parseExpression());
      if (accept(',')) {
        sawComma = true;
      } else {
        break;
      }
    }
    expect(close);
    if (tupleSyntax && !sawComma && items.length == 1) return items.first;
    return items;
  }

  Map<String, dynamic> _dict() {
    final map = <String, dynamic>{};
    while (!isOp('}')) {
      final key = parseExpression();
      expect(':');
      map[key.toString()] = parseExpression();
      if (!accept(',')) break;
    }
    expect('}');
    return map;
  }
}

/// Relasi many2one dibaca sebagai `{id, display_name}` atau `[id, nama]`; dalam ekspresi Odoo
/// nilainya adalah id-nya.
Object? _scalar(Object? value) {
  if (value is Map && value.containsKey('id')) return value['id'];
  if (value is List && value.length == 2 && value.first is int && value.last is String) {
    return value.first;
  }
  return value;
}

bool _compare(String op, Object? left, Object? right) {
  switch (op) {
    case 'in':
    case 'not in':
      final needle = _scalar(left);
      bool found;
      if (right is List) {
        found = right.any((item) => _equals(_scalar(item), needle));
      } else if (right is String && needle is String) {
        found = right.contains(needle);
      } else if (right == null || right == false) {
        found = false;
      } else {
        throw PyExprError('"in" pada nilai yang bukan daftar');
      }
      return op == 'in' ? found : !found;
    case '==':
      return _equals(_scalar(left), _scalar(right));
    case '!=':
      return !_equals(_scalar(left), _scalar(right));
  }
  final a = _scalar(left);
  final b = _scalar(right);
  int order;
  if (a is num && b is num) {
    order = a.compareTo(b);
  } else if (a is String && b is String) {
    order = a.compareTo(b);
  } else if ((a == false || a == null) || (b == false || b == null)) {
    // Kolom kosong dibandingkan dengan angka/teks: perlakukan sebagai 0 / "".
    final na = a is num ? a : (a is String ? null : 0);
    final nb = b is num ? b : (b is String ? null : 0);
    if (na != null && nb != null) {
      order = na.compareTo(nb);
    } else {
      order = (a is String ? a : '').compareTo(b is String ? b : '');
    }
  } else {
    throw PyExprError('Perbandingan antar tipe yang berbeda');
  }
  return switch (op) {
    '<' => order < 0,
    '<=' => order <= 0,
    '>' => order > 0,
    '>=' => order >= 0,
    _ => throw PyExprError('Operator tidak dikenali: $op'),
  };
}

bool _equals(Object? a, Object? b) {
  // Di Odoo kolom kosong bernilai False; `x == False` dan `x == None` sama-sama "kosong".
  final emptyA = a == null || a == false;
  final emptyB = b == null || b == false;
  if (emptyA || emptyB) return emptyA && emptyB;
  if (a is num && b is num) return a == b;
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_equals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}
