import 'package:excellium_app/shared/french_lists.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('une énumération se termine par « et »', () {
    expect(enumerateInFrench([]), '');
    expect(enumerateInFrench(['« A »']), '« A »');
    expect(enumerateInFrench(['« A »', '« B »']), '« A » et « B »');
    expect(enumerateInFrench([2, 5, 7]), '2, 5 et 7');
  });

  test('trois numéros qui se suivent ou plus forment un intervalle', () {
    expect(numbersInFrench([4]), '4');
    expect(numbersInFrench([1, 2]), '1 et 2');
    expect(numbersInFrench([1, 2, 3]), '1 à 3');
    expect(numbersInFrench([2, 3, 4, 5, 8, 10]), '2 à 5, 8 et 10');
    expect(numbersInFrench([1, 3, 4, 5, 6, 9, 10]), '1, 3 à 6, 9 et 10');
  });
}
