/// "« A », « B » et « C »" for ['« A »', '« B »', '« C »'].
String enumerateInFrench(Iterable<Object> items) {
  final texts = [for (final item in items) '$item'];
  if (texts.length < 2) return texts.join();
  return '${texts.sublist(0, texts.length - 1).join(', ')} et ${texts.last}';
}

/// "2 à 5, 8 et 10" for [2, 3, 4, 5, 8, 10]: runs of three numbers or more
/// become ranges. [numbers] must be sorted.
String numbersInFrench(List<int> numbers) {
  final parts = <String>[];
  var runStart = 0;
  for (var index = 1; index <= numbers.length; index++) {
    final runGoesOn =
        index < numbers.length && numbers[index] == numbers[index - 1] + 1;
    if (runGoesOn) continue;
    final run = numbers.sublist(runStart, index);
    if (run.length >= 3) {
      parts.add('${run.first} à ${run.last}');
    } else {
      parts.addAll([for (final number in run) '$number']);
    }
    runStart = index;
  }
  return enumerateInFrench(parts);
}
