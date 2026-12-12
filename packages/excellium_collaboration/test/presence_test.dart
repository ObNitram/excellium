import 'dart:convert';

import 'package:excellium_collaboration/excellium_collaboration.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:test/test.dart';

void main() {
  const row = RowId('ligne');
  const otherRow = RowId('autre-ligne');
  const column = ColumnId('colonne');

  SharedSelection? travelled(SharedSelection selection) =>
      SharedSelection.fromJson(jsonDecode(jsonEncode(selection.toJson())));

  test('chaque sorte de sélection arrive telle qu\'elle est partie', () {
    for (final selection in [
      const SharedCell(row, column),
      const SharedCellRange(
        (rowId: row, columnId: column),
        (rowId: otherRow, columnId: ColumnId('autre-colonne')),
      ),
      SharedRows([row, otherRow]),
      SharedColumns([column]),
    ]) {
      expect(travelled(selection), selection, reason: '$selection');
    }
  });

  test('des lignes sélectionnées sont les mêmes dans n\'importe quel '
      'ordre', () {
    expect(SharedRows([row, otherRow]), SharedRows([otherRow, row]));
  });

  test('une sélection qu\'une autre version envoie, ou mal formée, ne se '
      'dessine pas', () {
    for (final json in <Object?>[
      null,
      'cellule',
      {'zone': <String, Object?>{}},
      {
        'cell': {'row': 'ligne'},
      },
      {
        'range': {
          'anchor': {'row': 'ligne', 'column': 'colonne'},
        },
      },
    ]) {
      expect(SharedSelection.fromJson(json), isNull, reason: '$json');
    }
  });

  test('le rang d\'arrivée d\'un participant vient de son identifiant', () {
    const participant = Participant(peerId: 'p12', name: 'Bob', isHost: false);
    expect(participant.arrivalNumber, 12);
  });
}
