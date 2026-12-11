import 'package:excellium_app/features/grid/grid_providers.dart';
import 'package:excellium_app/shared/providers.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:excellium_formula/excellium_formula.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

/// "Maquette", the first row, is in progress.
void main() {
  late Workbook book;
  late ProviderContainer container;
  late ProviderSubscription<AsyncValue<List<SheetRow>>> rows;
  late ColumnDef status;

  setUp(() async {
    book = await Workbook.create();
    container = ProviderContainer(
      overrides: [
        storeProvider.overrideWithValue(book.store),
        formulaEngineProvider.overrideWithValue(ExcelliumFormulaEngine()),
        rowsReadAgainLater(book.store),
        fixedClock,
      ],
    );
    rows = container.listen(rowsProvider(book.tasks.id), (_, _) {});
    await container.read(storedRowsProvider(book.tasks.id).future);
    status = await book.column('Statut');
  });
  tearDown(() async {
    container.dispose();
    await book.store.close();
  });

  CellValue? shownStatus() => rows.read().value!.first[status.id];
  CellValue? storedStatus() =>
      container.read(storedRowsProvider(book.tasks.id)).value!.first[status.id];
  PendingSaves pendingSaves() => container.read(pendingSavesProvider.notifier);

  test('les valeurs enregistrées sont dans les lignes tout de suite, '
      'jusqu\'à ce que la base les montre', () async {
    final row = rows.read().value!.first;

    final saving = pendingSaves().save(row, {
      status: CategoryValue.single('Terminé'),
    });
    expect(shownStatus(), CategoryValue.single('Terminé'));
    expect(storedStatus(), CategoryValue.single('En cours'));

    await saving;
    // The base sends the rows read again a little later.
    await Future<void>.delayed(const Duration(milliseconds: 250));
    expect(container.read(pendingSavesProvider), isEmpty);
    expect(storedStatus(), CategoryValue.single('Terminé'));
    expect(shownStatus(), CategoryValue.single('Terminé'));
  });

  group('les lignes montrées ne sont notifiées que si elles changent', () {
    late List<List<SheetRow>> notified;

    setUp(() {
      notified = [];
      container.listen(
        rowsProvider(book.tasks.id),
        (_, next) => notified.add(next.value!),
      );
    });

    test('la base qui montre enfin une valeur enregistrée ne les notifie pas '
        'une seconde fois', () async {
      final row = rows.read().value!.first;

      await pendingSaves().save(row, {status: CategoryValue.single('Terminé')});
      await Future<void>.delayed(const Duration(milliseconds: 250));

      expect(storedStatus(), CategoryValue.single('Terminé'));
      expect(notified, hasLength(1));
      expect(notified.single.first[status.id], CategoryValue.single('Terminé'));
    });

    test('la base qui les donne à nouveau, les mêmes, ne les notifie '
        'pas', () async {
      await book.store.sheets.createSheet(name: 'Autre');
      await Future<void>.delayed(const Duration(milliseconds: 250));

      expect(notified, isEmpty);
    });
  });

  test(
    'enregistrées sans rien changer, elles ne restent pas en attente',
    () async {
      final row = rows.read().value!.first;

      await pendingSaves().save(row, {
        status: CategoryValue.single('En cours'),
      });

      expect(container.read(pendingSavesProvider), isEmpty);
    },
  );

  test('un enregistrement refusé ne laisse rien en attente', () async {
    final row = rows.read().value!.first;
    final due = await book.column('Échéance');

    await expectLater(
      pendingSaves().save(row, {due: const TextValue('demain')}),
      throwsArgumentError,
    );

    expect(container.read(pendingSavesProvider), isEmpty);
    expect(rows.read().value!.first[due.id], DateValue(2026, 12, 4));
  });
}
