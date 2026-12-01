import 'package:uuid/uuid.dart';

/// Distinct types, so that a column identifier cannot be passed where a row is
/// expected. They are stable and independent of the displayed position (column
/// letter, row number, tab order).
extension type const SheetId(String value) implements Object {}

extension type const ColumnId(String value) implements Object {}

extension type const RowId(String value) implements Object {}

extension type const ViewId(String value) implements Object {}

extension type const AssistantConversationId(String value) implements Object {}

const _uuid = Uuid();

String newId() => _uuid.v4();
