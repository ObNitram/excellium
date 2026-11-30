import 'package:meta/meta.dart';

/// Something the model can do on the workbook.
///
/// To add one, write an [AssistantTool] and list it in `workbookTools`: nothing
/// else knows the tools by name.
@immutable
final class AssistantTool {
  const AssistantTool({
    required this.name,
    required this.description,
    required this.inputSchema,
    required this.activityLabel,
    required this.run,
    this.confirmation,
  });

  /// The model calls the tool by this name: lowercase words joined by
  /// underscores.
  final String name;

  /// Read by the model to decide when and how to call the tool.
  final String description;

  /// JSON Schema of the input object (see [ToolSchema]). The model may still
  /// send something else: [run] reads its input through [ToolInput], which
  /// checks it.
  final Map<String, Object?> inputSchema;

  /// Shown to the user while the tool runs, in French: "Lecture du classeur".
  final String activityLabel;

  /// The result goes back to the model as JSON. Throwing a [ToolRejection]
  /// tells the model why the call could not be carried out, so that it can
  /// correct it.
  final Future<Map<String, Object?>> Function(ToolInput input) run;

  /// When set, the tool only runs once the user has agreed to what it returns:
  /// meant for what makes content disappear. Returns `null` when this call
  /// loses nothing and needs no agreement. Like [run], it throws a
  /// [ToolRejection] when the call cannot be carried out; the user is then not
  /// asked anything.
  final Future<ToolConfirmation?> Function(ToolInput input)? confirmation;
}

/// What the user is asked before a tool runs. Written for the user, in French.
@immutable
final class ToolConfirmation {
  const ToolConfirmation({
    required this.question,
    required this.confirmLabel,
    this.detail = '',
  });

  /// "Supprimer la colonne « Budget » ?"
  final String question;

  /// What agreeing leads to, when the question does not say it all.
  final String detail;

  /// Label of the button that agrees: "Supprimer".
  final String confirmLabel;
}

/// Its [message] is written for the model, in English.
final class ToolRejection implements Exception {
  const ToolRejection(this.message);

  final String message;

  @override
  String toString() => 'ToolRejection($message)';
}

/// What the model sent to a tool. Every reader throws a [ToolRejection] that
/// names the faulty property.
final class ToolInput {
  ToolInput(Map<String, Object?> properties)
    : _properties = Map.unmodifiable(properties);

  final Map<String, Object?> _properties;

  /// `null` when the property is absent.
  Object? operator [](String property) => _properties[property];

  String string(String property) {
    final value = optionalString(property);
    if (value == null) throw ToolRejection('"$property" is required.');
    return value;
  }

  String? optionalString(String property) => switch (_properties[property]) {
    null => null,
    final String value => value,
    _ => throw ToolRejection('"$property" must be a string.'),
  };

  int integer(String property) {
    final value = optionalInteger(property);
    if (value == null) throw ToolRejection('"$property" is required.');
    return value;
  }

  /// A model may write a whole number as `3.0`.
  int? optionalInteger(String property) => switch (_properties[property]) {
    null => null,
    final int value => value,
    final double value when value == value.roundToDouble() => value.toInt(),
    _ => throw ToolRejection('"$property" must be a whole number.'),
  };

  bool? optionalBoolean(String property) => switch (_properties[property]) {
    null => null,
    final bool value => value,
    _ => throw ToolRejection('"$property" must be true or false.'),
  };

  List<Object?> list(String property) {
    final value = optionalList(property);
    if (value == null) throw ToolRejection('"$property" is required.');
    return value;
  }

  List<Object?>? optionalList(String property) =>
      switch (_properties[property]) {
        null => null,
        final List<Object?> value => value,
        _ => throw ToolRejection('"$property" must be a list.'),
      };

  List<String> strings(String property) => [
    for (final item in list(property))
      if (item is String)
        item
      else
        throw ToolRejection('"$property" must be a list of strings.'),
  ];

  List<int> integers(String property) => [
    for (final item in list(property))
      if (item is int)
        item
      else if (item is double && item == item.roundToDouble())
        item.toInt()
      else
        throw ToolRejection('"$property" must be a list of whole numbers.'),
  ];

  List<ToolInput> objects(String property) => [
    for (final item in optionalList(property) ?? const <Object?>[])
      if (item is Map)
        ToolInput(item.cast<String, Object?>())
      else
        throw ToolRejection('"$property" must be a list of objects.'),
  ];
}

/// Builders for [AssistantTool.inputSchema].
abstract final class ToolSchema {
  static Map<String, Object?> object({
    Map<String, Map<String, Object?>> properties = const {},
    List<String> required = const [],
    String? description,
  }) => {
    'type': 'object',
    'description': ?description,
    'properties': properties,
    'required': required,
    'additionalProperties': false,
  };

  static Map<String, Object?> string(
    String description, {
    List<String>? oneOf,
  }) => {'type': 'string', 'description': description, 'enum': ?oneOf};

  static Map<String, Object?> integer(String description, {int? minimum}) => {
    'type': 'integer',
    'description': description,
    'minimum': ?minimum,
  };

  static Map<String, Object?> boolean(String description) => {
    'type': 'boolean',
    'description': description,
  };

  static Map<String, Object?> array(
    String description, {
    required Map<String, Object?> items,
  }) => {'type': 'array', 'description': description, 'items': items};
}
