/// Evaluates the Python expressions of Odoo view modifiers
/// (`invisible="status_id != 'cfo_approved' or not ceo_can_approve"`)
/// the way the Odoo web client does, against the values of a record.
///
/// It supports what view modifiers use: literals, field names, `uid`,
/// `not` / `and` / `or`, comparisons, `in` / `not in`, `is` / `is not`,
/// lists, tuples and `x if c else y`. Anything else raises
/// [PyExprException], so callers can treat the button as hidden.
library;

class PyExprException implements Exception {
  PyExprException(this.message);

  final String message;

  @override
  String toString() => 'PyExprException: $message';
}

/// Evaluates [expression] with [names] (field values as the web client sees
/// them: many2one as id or false, x2many as a list of ids).
Object? evalPy(String expression, Map<String, Object?> names) {
  final parser = _Parser(_tokenize(expression), names);
  final value = parser.parseExpression();
  parser.expectEnd();
  return value;
}

/// Python truthiness.
bool pyTruthy(Object? value) {
  if (value == null || value == false) return false;
  if (value == true) return true;
  if (value is num) return value != 0;
  if (value is String) return value.isNotEmpty;
  if (value is List) return value.isNotEmpty;
  if (value is Map) return value.isNotEmpty;
  return true;
}

/// Whether a modifier (`invisible`, `readonly`) holds; empty means false.
bool evalModifier(String? expression, Map<String, Object?> names) {
  final text = expression?.trim() ?? '';
  if (text.isEmpty) return false;
  return pyTruthy(evalPy(text, names));
}

/// Field names an expression reads (to know what to read from Odoo).
Set<String> pyNames(String expression) {
  final names = <String>{};
  final tokens = _tokenize(expression);
  for (var i = 0; i < tokens.length; i++) {
    final token = tokens[i];
    if (token.kind != _Kind.name || _keywords.contains(token.text)) continue;
    // attribute access (a.b): only the first name is a field
    if (i > 0 && tokens[i - 1].text == '.') continue;
    names.add(token.text);
  }
  return names;
}

const _keywords = {
  'and',
  'or',
  'not',
  'in',
  'is',
  'if',
  'else',
  'True',
  'False',
  'None',
};

enum _Kind { name, number, string, op, end }

class _Token {
  const _Token(this.kind, this.text, [this.value]);

  final _Kind kind;
  final String text;
  final Object? value;

  @override
  String toString() => text;
}

List<_Token> _tokenize(String source) {
  final tokens = <_Token>[];
  var i = 0;
  bool isNameStart(int c) =>
      (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95;
  bool isDigit(int c) => c >= 48 && c <= 57;
  while (i < source.length) {
    final c = source.codeUnitAt(i);
    final ch = source[i];
    if (ch.trim().isEmpty) {
      i++;
    } else if (isNameStart(c)) {
      final start = i;
      while (i < source.length &&
          (isNameStart(source.codeUnitAt(i)) ||
              isDigit(source.codeUnitAt(i)))) {
        i++;
      }
      tokens.add(_Token(_Kind.name, source.substring(start, i)));
    } else if (isDigit(c) ||
        (ch == '.' &&
            i + 1 < source.length &&
            isDigit(source.codeUnitAt(i + 1)))) {
      final start = i;
      while (i < source.length &&
          (isDigit(source.codeUnitAt(i)) || source[i] == '.')) {
        i++;
      }
      final text = source.substring(start, i);
      tokens.add(_Token(_Kind.number, text, num.parse(text)));
    } else if (ch == "'" || ch == '"') {
      final quote = ch;
      final buffer = StringBuffer();
      i++;
      while (i < source.length && source[i] != quote) {
        if (source[i] == r'\' && i + 1 < source.length) {
          i++;
          buffer.write(switch (source[i]) {
            'n' => '\n',
            't' => '\t',
            _ => source[i],
          });
        } else {
          buffer.write(source[i]);
        }
        i++;
      }
      if (i >= source.length) throw PyExprException('unterminated string');
      i++;
      tokens.add(_Token(_Kind.string, buffer.toString(), buffer.toString()));
    } else {
      final two = i + 1 < source.length ? source.substring(i, i + 2) : '';
      if (const ['==', '!=', '<=', '>=', '<>'].contains(two)) {
        tokens.add(_Token(_Kind.op, two == '<>' ? '!=' : two));
        i += 2;
      } else if ('()[],<>.:{}'.contains(ch)) {
        tokens.add(_Token(_Kind.op, ch));
        i++;
      } else {
        throw PyExprException('unexpected "$ch"');
      }
    }
  }
  tokens.add(const _Token(_Kind.end, '<end>'));
  return tokens;
}

class _Parser {
  _Parser(this.tokens, this.names);

  final List<_Token> tokens;
  final Map<String, Object?> names;
  var _pos = 0;

  _Token get _peek => tokens[_pos];
  _Token _next() => tokens[_pos++];

  bool _isWord(String word, [int offset = 0]) {
    final token = tokens[_pos + offset];
    return token.kind == _Kind.name && token.text == word;
  }

  bool _isOp(String op) => _peek.kind == _Kind.op && _peek.text == op;

  void _expectOp(String op) {
    if (!_isOp(op)) throw PyExprException('expected "$op", got "$_peek"');
    _pos++;
  }

  void expectEnd() {
    if (_peek.kind != _Kind.end) {
      throw PyExprException('unexpected "$_peek"');
    }
  }

  // test: or_test ['if' or_test 'else' test]
  Object? parseExpression() {
    final value = _orTest();
    if (_isWord('if')) {
      _pos++;
      final condition = _orTest();
      if (!_isWord('else')) throw PyExprException('expected else');
      _pos++;
      final otherwise = parseExpression();
      return pyTruthy(condition) ? value : otherwise;
    }
    return value;
  }

  Object? _orTest() {
    var value = _andTest();
    while (_isWord('or')) {
      _pos++;
      final right = _andTest();
      value = pyTruthy(value) ? value : right;
    }
    return value;
  }

  Object? _andTest() {
    var value = _notTest();
    while (_isWord('and')) {
      _pos++;
      final right = _notTest();
      value = pyTruthy(value) ? right : value;
    }
    return value;
  }

  Object? _notTest() {
    if (_isWord('not')) {
      _pos++;
      return !pyTruthy(_notTest());
    }
    return _comparison();
  }

  Object? _comparison() {
    var left = _primary();
    var result = true;
    var compared = false;
    while (true) {
      String? op;
      if (_peek.kind == _Kind.op &&
          const ['==', '!=', '<', '>', '<=', '>='].contains(_peek.text)) {
        op = _next().text;
      } else if (_isWord('in')) {
        _pos++;
        op = 'in';
      } else if (_isWord('not') && _isWord('in', 1)) {
        _pos += 2;
        op = 'not in';
      } else if (_isWord('is')) {
        _pos++;
        if (_isWord('not')) {
          _pos++;
          op = 'is not';
        } else {
          op = 'is';
        }
      }
      if (op == null) break;
      final right = _primary();
      compared = true;
      result = result && _compare(op, left, right);
      left = right;
    }
    return compared ? result : left;
  }

  Object? _primary() {
    var value = _atom();
    // dict.get(key[, default]): context.get('x'), record dicts
    while (value is Map && _isOp('.') && _isWord('get', 1)) {
      _pos += 2;
      _expectOp('(');
      final key = parseExpression();
      Object? fallback;
      if (_isOp(',')) {
        _pos++;
        fallback = parseExpression();
      }
      _expectOp(')');
      value = value.containsKey(key) ? value[key] : fallback;
    }
    // other attribute access and calls are not supported
    if (_isOp('.') || _isOp('(')) {
      throw PyExprException('unsupported "$_peek"');
    }
    if (_isOp('[')) {
      _pos++;
      final index = parseExpression();
      _expectOp(']');
      if (value is List && index is int) {
        value = index < 0 ? value[value.length + index] : value[index];
      } else {
        throw PyExprException('bad index');
      }
    }
    return value;
  }

  Object? _atom() {
    final token = _next();
    switch (token.kind) {
      case _Kind.number:
      case _Kind.string:
        return token.value;
      case _Kind.name:
        switch (token.text) {
          case 'True':
            return true;
          case 'False':
            return false;
          case 'None':
            return null;
        }
        if (_keywords.contains(token.text)) {
          throw PyExprException('unexpected "${token.text}"');
        }
        if (!names.containsKey(token.text)) {
          throw PyExprException('unknown name "${token.text}"');
        }
        return names[token.text];
      case _Kind.op:
        if (token.text == '{') {
          // a dict: contexts of buttons and actions
          final map = <Object?, Object?>{};
          while (!_isOp('}')) {
            final key = parseExpression();
            _expectOp(':');
            map[key] = parseExpression();
            if (_isOp(',')) {
              _pos++;
            } else {
              break;
            }
          }
          _expectOp('}');
          return map;
        }
        if (token.text == '(' || token.text == '[') {
          final close = token.text == '(' ? ')' : ']';
          final items = <Object?>[];
          var tuple = token.text == '[';
          while (!_isOp(close)) {
            items.add(parseExpression());
            if (_isOp(',')) {
              _pos++;
              tuple = true;
            } else {
              break;
            }
          }
          _expectOp(close);
          if (token.text == '(' && !tuple) {
            if (items.length != 1) throw PyExprException('empty ()');
            return items.single;
          }
          return items;
        }
        throw PyExprException('unexpected "${token.text}"');
      case _Kind.end:
        throw PyExprException('unexpected end');
    }
  }

  static Object? _norm(Object? value) =>
      value is bool ? (value ? 1 : 0) : value;

  static bool _eq(Object? a, Object? b) {
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (!_eq(a[i], b[i])) return false;
      }
      return true;
    }
    final x = _norm(a);
    final y = _norm(b);
    if (x is num && y is num) return x == y;
    return x == y;
  }

  static bool _compare(String op, Object? a, Object? b) {
    switch (op) {
      case '==':
        return _eq(a, b);
      case '!=':
        return !_eq(a, b);
      case 'is':
        return identical(a, b) || (a == null && b == null) || a == b;
      case 'is not':
        return !(identical(a, b) || (a == null && b == null) || a == b);
      case 'in':
      case 'not in':
        final bool found;
        if (b is List) {
          found = b.any((item) => _eq(item, a));
        } else if (b is String && a is String) {
          found = b.contains(a);
        } else {
          throw PyExprException('bad "in" operand');
        }
        return op == 'in' ? found : !found;
    }
    final x = _norm(a);
    final y = _norm(b);
    final int order;
    if (x is num && y is num) {
      order = x.compareTo(y);
    } else if (x is String && y is String) {
      order = x.compareTo(y);
    } else {
      // Odoo compares false with numbers/dates: treat as unknown
      throw PyExprException('cannot compare $a and $b');
    }
    return switch (op) {
      '<' => order < 0,
      '>' => order > 0,
      '<=' => order <= 0,
      _ => order >= 0,
    };
  }
}
