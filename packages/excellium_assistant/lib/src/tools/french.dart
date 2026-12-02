/// "2, 5 et 7".
String enumerateInFrench(Iterable<Object> items) {
  final texts = [for (final item in items) '$item'];
  if (texts.length < 2) return texts.join();
  return '${texts.sublist(0, texts.length - 1).join(', ')} et ${texts.last}';
}

/// What a deletion loses, and how to get it back: the end of every
/// confirmation of a deletion.
String lostValuesInFrench(int valueCount) => switch (valueCount) {
  0 => 'Aucune valeur ne sera perdue. Ctrl+Z annule la suppression.',
  1 => 'Une valeur sera supprimée. Ctrl+Z annule la suppression.',
  _ => '$valueCount valeurs seront supprimées. Ctrl+Z annule la suppression.',
};

/// What becomes of the rows that hold a category about to be deleted, as the
/// grid announces it.
String categoryHoldersInFrench(
  int holderCount, {
  required bool severalPerCell,
}) => switch (holderCount) {
  0 => 'Aucune ligne ne la porte.',
  1 =>
    severalPerCell
        ? 'Elle sera retirée de la ligne qui la porte.'
        : 'La ligne qui la porte n\'aura plus de catégorie.',
  _ =>
    severalPerCell
        ? 'Elle sera retirée des $holderCount lignes qui la portent.'
        : 'Les $holderCount lignes qui la portent n\'auront plus de '
              'catégorie.',
};
