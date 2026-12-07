import 'package:excellium_core/excellium_core.dart';

/// Converted to a `FormulaFailure` by the engine.
final class FormulaException implements Exception {
  const FormulaException(this.error);

  final FormulaError error;
}

Never fail(FormulaErrorCode code, [String detail = '']) =>
    throw FormulaException(FormulaError(code, detail));

enum TokenKind {
  number,

  /// [Token.number] is a number of hours.
  duration,

  /// [Token.text] is the text, without its quotes.
  text,
  name,
  plus,
  minus,
  times,
  divide,
  power,

  /// After a number written in the formula: `20 %`.
  percent,

  /// Puts two texts together: `Prénom & " " & Nom`.
  ampersand,

  /// Between the names of a path: `Responsable.Salaire`.
  dot,
  open,
  close,
  separator,
  equal,
  notEqual,
  less,
  lessOrEqual,
  greater,
  greaterOrEqual,
}

const Set<TokenKind> comparisonOperators = {
  TokenKind.equal,
  TokenKind.notEqual,
  TokenKind.less,
  TokenKind.lessOrEqual,
  TokenKind.greater,
  TokenKind.greaterOrEqual,
};

final class Token {
  const Token(
    this.kind,
    this.start,
    this.end, {
    this.number = 0,
    this.text = '',
  });

  final TokenKind kind;

  /// Offset in the formula text.
  final int start;
  final int end;
  final double number;

  /// Column or function name, without its brackets; or a text, without its
  /// quotes.
  final String text;
}

sealed class Node {
  const Node(this.start, this.end);

  /// Portion of the text the node comes from, used to label a result.
  final int start;
  final int end;
}

final class NumberNode extends Node {
  const NumberNode(
    this.value,
    super.start,
    super.end, {
    this.unit = FormulaUnit.number,
  });

  /// A number of hours when [unit] is [FormulaUnit.duration], of points when
  /// it is [FormulaUnit.percent] (20 for `20 %`).
  final double value;
  final FormulaUnit unit;
}

/// `"Fait"`.
final class TextNode extends Node {
  const TextNode(this.text, super.start, super.end);

  final String text;
}

final class NameNode extends Node {
  const NameNode(this.name, super.start, super.end);

  final String name;
}

/// Names written with dots between them, which follow Reference columns:
/// `Responsable.Salaire`, `Tâches.Budget`.
final class PathNode extends Node {
  const PathNode(this.names, super.start, super.end);

  final List<String> names;
}

final class NegateNode extends Node {
  const NegateNode(this.operand, super.start, super.end);

  final Node operand;
}

/// An arithmetic operation, a comparison (see [comparisonOperators]), or two
/// texts put together ([TokenKind.ampersand]).
final class BinaryNode extends Node {
  const BinaryNode(
    this.operator,
    this.left,
    this.right,
    super.start,
    super.end,
  );

  final TokenKind operator;
  final Node left;
  final Node right;
}

final class CallNode extends Node {
  const CallNode(this.function, this.arguments, super.start, super.end);

  final String function;
  final List<Node> arguments;
}

final _number = RegExp(r'\d+(?:[.,]\d+)?');

final _name = RegExp(r'[\p{L}_][\p{L}\p{N}_]*', unicode: true);

/// Only a function name, followed by its parenthesis, contains dots, as in
/// Excel (`Arrondi.Sup(`). A column name with a dot is written in brackets,
/// like any other punctuation.
final _dottedFunctionName = RegExp(
  r'[\p{L}_][\p{L}\p{N}_]*(?:\.[\p{L}_][\p{L}\p{N}_]*)+(?=\s*\()',
  unicode: true,
);

/// [name] as a formula cites it: bare when it reads as a single name,
/// otherwise between brackets.
String writtenName(String name) =>
    _name.matchAsPrefix(name)?.end == name.length ? name : '[$name]';
final _space = RegExp(r'\s');

/// The two-character ones first: `<=` is not `<` followed by `=`.
const _comparisonSymbols = {
  '<=': TokenKind.lessOrEqual,
  '>=': TokenKind.greaterOrEqual,
  '<>': TokenKind.notEqual,
  '!=': TokenKind.notEqual,
  '=': TokenKind.equal,
  '<': TokenKind.less,
  '>': TokenKind.greater,
  '≠': TokenKind.notEqual,
  '≤': TokenKind.lessOrEqual,
  '≥': TokenKind.greaterOrEqual,
};

/// The closing quote of each opening one.
const _closingQuotes = {'"': '"', '“': '”', '«': '»'};

const _symbols = {
  '+': TokenKind.plus,
  '-': TokenKind.minus,
  '−': TokenKind.minus,
  '*': TokenKind.times,
  '×': TokenKind.times,
  '/': TokenKind.divide,
  '÷': TokenKind.divide,
  '^': TokenKind.power,
  '%': TokenKind.percent,
  '&': TokenKind.ampersand,
  '.': TokenKind.dot,
  '(': TokenKind.open,
  ')': TokenKind.close,
  ';': TokenKind.separator,
};

/// The comma is the decimal separator; a column name with spaces is written in
/// brackets.
List<Token> tokenize(String source) {
  final tokens = <Token>[];
  var index = 0;
  while (index < source.length) {
    final char = source[index];
    if (_space.hasMatch(char)) {
      index++;
      continue;
    }
    // Written as in a Duration cell: `1 j 2 h 30 min`, `1j2h120m`, `1:30`.
    if (readDurationAt(source, index) case (:final duration, :final end)) {
      tokens.add(
        Token(
          TokenKind.duration,
          index,
          end,
          number: duration.inMicroseconds / Duration.microsecondsPerHour,
        ),
      );
      index = end;
      continue;
    }
    final number = _number.matchAsPrefix(source, index);
    if (number != null) {
      tokens.add(
        Token(
          TokenKind.number,
          index,
          number.end,
          number: double.parse(number[0]!.replaceAll(',', '.')),
        ),
      );
      index = number.end;
      continue;
    }
    if (char == '[') {
      final close = source.indexOf(']', index);
      if (close < 0) fail(FormulaErrorCode.missingBracket);
      tokens.add(
        Token(
          TokenKind.name,
          index,
          close + 1,
          text: source.substring(index + 1, close).trim(),
        ),
      );
      index = close + 1;
      continue;
    }
    if (_closingQuotes[char] case final closingQuote?) {
      final (:text, :end) = _textAt(source, index, closingQuote);
      tokens.add(Token(TokenKind.text, index, end, text: text));
      index = end;
      continue;
    }
    final comparison = _comparisonSymbols.entries
        .where((entry) => source.startsWith(entry.key, index))
        .firstOrNull;
    if (comparison != null) {
      final end = index + comparison.key.length;
      tokens.add(Token(comparison.value, index, end));
      index = end;
      continue;
    }
    final symbol = _symbols[char];
    if (symbol != null) {
      tokens.add(Token(symbol, index, index + 1));
      index++;
      continue;
    }
    final name =
        _dottedFunctionName.matchAsPrefix(source, index) ??
        _name.matchAsPrefix(source, index);
    if (name != null) {
      tokens.add(Token(TokenKind.name, index, name.end, text: name[0]!));
      index = name.end;
      continue;
    }
    fail(FormulaErrorCode.unexpectedCharacter, char);
  }
  return tokens;
}

/// The text opened by the quote at [start], and the index after its closing
/// quote. Between straight quotes, a doubled quote stands for one, as in
/// Excel: `"Dit ""oui"""`. Between French quotes, the spaces inside do not
/// count: `« Fait »` is `Fait`.
({String text, int end}) _textAt(
  String source,
  int start,
  String closingQuote,
) {
  final text = StringBuffer();
  var index = start + 1;
  while (true) {
    if (index >= source.length) fail(FormulaErrorCode.missingQuote);
    final char = source[index];
    if (char == closingQuote) {
      final doubled =
          closingQuote == '"' &&
          index + 1 < source.length &&
          source[index + 1] == '"';
      if (!doubled) break;
      index++;
    }
    text.write(char);
    index++;
  }
  return (
    text: closingQuote == '»' ? text.toString().trim() : text.toString(),
    end: index + 1,
  );
}

/// A comparison is not chained: `A < B < C` is refused, `(A < B) = Vrai()` is
/// not. The power reads as in mathematics, not as in Excel: `-2^2` is -4, and
/// `2^3^2` is 2^9. As in Excel, `&` comes after the arithmetic and before the
/// comparisons: `"Total : " & Prix × 2`, `Prénom & Nom = "AnneMartin"`.
///
/// ```
/// formula       := comparison
/// comparison    := concatenation
///                  (('=' | '<>' | '<' | '<=' | '>' | '>=') concatenation)?
/// concatenation := expression ('&' expression)*
/// expression    := term (('+' | '-') term)*
/// term       := signed (('×' | '/') signed)*
/// signed     := '-' signed | power
/// power      := factor ('^' signed)?
/// factor     := number '%'? | duration | text | name ('.' name)*
///             | name '(' arguments? ')' | '(' comparison ')'
/// arguments  := comparison (';' comparison)*
/// ```
final class Parser {
  Parser(this._source, this._tokens);

  final String _source;
  final List<Token> _tokens;
  int _position = 0;

  Token? get _current => _position < _tokens.length ? _tokens[_position] : null;

  bool _at(TokenKind kind) => _current?.kind == kind;

  Node parse() {
    final node = _comparison();
    final rest = _current;
    if (rest != null) {
      if (rest.kind == TokenKind.separator) {
        fail(FormulaErrorCode.strayArgumentSeparator);
      }
      fail(
        FormulaErrorCode.unexpectedToken,
        _source.substring(rest.start, rest.end),
      );
    }
    return node;
  }

  Node _comparison() {
    final left = _concatenation();
    final operator = _current?.kind;
    if (!comparisonOperators.contains(operator)) return left;
    _position++;
    final right = _concatenation();
    return BinaryNode(operator!, left, right, left.start, right.end);
  }

  Node _concatenation() {
    var left = _expression();
    while (_at(TokenKind.ampersand)) {
      _position++;
      final right = _expression();
      left = BinaryNode(
        TokenKind.ampersand,
        left,
        right,
        left.start,
        right.end,
      );
    }
    return left;
  }

  Node _expression() {
    var left = _term();
    while (_at(TokenKind.plus) || _at(TokenKind.minus)) {
      final operator = _tokens[_position++].kind;
      final right = _term();
      left = BinaryNode(operator, left, right, left.start, right.end);
    }
    return left;
  }

  Node _term() {
    var left = _signed();
    while (_at(TokenKind.times) || _at(TokenKind.divide)) {
      final operator = _tokens[_position++].kind;
      final right = _signed();
      left = BinaryNode(operator, left, right, left.start, right.end);
    }
    return left;
  }

  Node _signed() {
    final token = _current;
    if (token?.kind != TokenKind.minus) return _power();
    _position++;
    final operand = _signed();
    return NegateNode(operand, token!.start, operand.end);
  }

  /// The exponent may be signed and raised in turn: `2^-1`, `2^3^2`.
  Node _power() {
    final base = _factor();
    if (!_at(TokenKind.power)) return base;
    _position++;
    final exponent = _signed();
    return BinaryNode(
      TokenKind.power,
      base,
      exponent,
      base.start,
      exponent.end,
    );
  }

  Node _factor() {
    final token = _current;
    if (token == null) fail(FormulaErrorCode.incomplete);
    switch (token.kind) {
      case TokenKind.number:
        _position++;
        if (!_at(TokenKind.percent)) {
          return NumberNode(token.number, token.start, token.end);
        }
        final percentSign = _tokens[_position++];
        return NumberNode(
          token.number,
          token.start,
          percentSign.end,
          unit: FormulaUnit.percent,
        );

      case TokenKind.duration:
        _position++;
        return NumberNode(
          token.number,
          token.start,
          token.end,
          unit: FormulaUnit.duration,
        );

      case TokenKind.text:
        _position++;
        return TextNode(token.text, token.start, token.end);

      case TokenKind.open:
        _position++;
        final inner = _comparison();
        _closing();
        return inner;

      case TokenKind.name:
        _position++;
        if (_at(TokenKind.dot)) return _path(token);
        if (!_at(TokenKind.open)) {
          return NameNode(token.text, token.start, token.end);
        }
        _position++;
        final arguments = <Node>[];
        if (!_at(TokenKind.close)) {
          arguments.add(_comparison());
          while (_at(TokenKind.separator)) {
            _position++;
            arguments.add(_comparison());
          }
        }
        final end = _closing();
        return CallNode(token.text, arguments, token.start, end);

      case TokenKind.plus:
      case TokenKind.minus:
      case TokenKind.times:
      case TokenKind.divide:
      case TokenKind.power:
      case TokenKind.percent:
      case TokenKind.ampersand:
      case TokenKind.dot:
      case TokenKind.close:
      case TokenKind.separator:
      case TokenKind.equal:
      case TokenKind.notEqual:
      case TokenKind.less:
      case TokenKind.lessOrEqual:
      case TokenKind.greater:
      case TokenKind.greaterOrEqual:
        fail(
          FormulaErrorCode.unexpectedToken,
          _source.substring(token.start, token.end),
        );
    }
  }

  /// The names after [first], each preceded by a dot.
  PathNode _path(Token first) {
    final names = [first.text];
    var end = first.end;
    while (_at(TokenKind.dot)) {
      _position++;
      final name = _current;
      if (name == null) fail(FormulaErrorCode.incomplete);
      if (name.kind != TokenKind.name) {
        fail(
          FormulaErrorCode.unexpectedToken,
          _source.substring(name.start, name.end),
        );
      }
      _position++;
      names.add(name.text);
      end = name.end;
    }
    return PathNode(names, first.start, end);
  }

  /// Returns the end offset of the closing parenthesis.
  int _closing() {
    final token = _current;
    if (token == null || token.kind != TokenKind.close) {
      fail(FormulaErrorCode.missingParenthesis);
    }
    _position++;
    return token.end;
  }
}
