import 'package:material_ui/material_ui.dart';

/// Input fields that write to the workbook: the edit bar, the formula and calc
/// cell editors.
///
/// When one of them has the focus and no input is in progress in it, Ctrl+Z
/// undoes the last change of the workbook, as in a spreadsheet. In the other
/// fields (search, filter, renaming), or during input, Ctrl+Z undoes the
/// typing.
abstract final class WorkbookFields {
  static final Map<FocusNode, bool Function()> _fields = {};

  /// [pending] tells whether input is in progress (text typed but not confirmed
  /// yet).
  static void register(FocusNode node, {bool Function()? pending}) =>
      _fields[node] = pending ?? () => false;

  static void unregister(FocusNode node) => _fields.remove(node);

  /// Whether Ctrl+Z and Ctrl+Y must act on the workbook rather than on the
  /// focused field.
  static bool undoesWorkbook(FocusNode? focus) {
    if (focus == null || !_inField(focus)) return true;
    final pending = _fields[focus];
    return pending != null && !pending();
  }

  /// Takes the focus away from a field that does not write to the workbook (a
  /// renaming in progress, for example, which then gets saved). To be called
  /// when a toolbar that leaves the input to the workbook fields is clicked.
  static void releaseOthers() {
    final focus = FocusManager.instance.primaryFocus;
    if (focus == null || !_inField(focus) || _fields.containsKey(focus)) return;
    focus.unfocus(disposition: UnfocusDisposition.previouslyFocusedChild);
  }

  /// Whether [focus] is in a text field, of the workbook or not.
  static bool isInTextField(FocusNode? focus) =>
      focus != null && _inField(focus);

  static bool _inField(FocusNode focus) {
    final context = focus.context;
    return context != null &&
        (context.widget is EditableText ||
            context.findAncestorStateOfType<EditableTextState>() != null);
  }
}
