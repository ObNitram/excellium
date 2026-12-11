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

/// Starts with the millisecond it is made at: the storage keeps the cells
/// sorted by the identifier of their row, so the rows made one after the other
/// have their cells side by side in its file, where random identifiers would
/// scatter them.
String newId() => _uuid.v7();
