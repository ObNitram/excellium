import 'dart:async';

import 'package:excellium_collaboration/excellium_collaboration.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/providers.dart';
import '../grid/grid_providers.dart';
import '../workbook/workbook_providers.dart';
import '../workbooks/current_workbook.dart';
import '../workbooks/workbook_windows.dart';

/// How to reach a relay that connects the people editing a workbook together,
/// the one offered until someone types another, and the address that invites
/// someone in a browser (`null` on a computer, where the others type the code
/// and the address of the relay).
typedef RelayAccess = ({
  Uri defaultAddress,
  RelaySocketOpener openSocket,
  Uri? Function(String room, Uri relay) invitationAddress,
});

/// Provided at startup (`bootstrap/relay.dart`). `null` in tests: sharing is
/// then not offered.
final relayAccessProvider = Provider<RelayAccess?>((ref) => null);

/// The shared workbook this tab or window joins as soon as it opens, named in
/// its address or on its command line. Provided at startup.
final invitationAtStartupProvider = Provider<SharedWorkbookInvitation?>(
  (ref) => null,
);

/// The store of the workbook, when it can be shared: `main.dart` wraps the
/// store of this device in a [SharedStore].
final sharedStoreProvider = Provider<SharedStore?>(
  (ref) => switch (ref.watch(storeProvider)) {
    final SharedStore store => store,
    _ => null,
  },
);

/// The name a guest goes by when the invitation does not give one.
const defaultGuestName = 'Invité';

/// The name of the copy of a shared workbook, until the host gives its own.
const sharedWorkbookCopyName = 'Classeur partagé';

/// The name this device last went by in a shared workbook, kept for the
/// session; empty before.
final participantNameProvider = NotifierProvider<ParticipantName, String>(
  ParticipantName.new,
);

class ParticipantName extends Notifier<String> {
  @override
  String build() =>
      ref.read(invitationAtStartupProvider)?.participantName ?? '';

  void remember(String name) => state = name;
}

/// The relay this window offers to share or join through: the last one used
/// or typed, at first the one of the invitation it opened with, or else the
/// one chosen at build time. `null` where sharing is not offered.
final relayAddressProvider = NotifierProvider<RelayAddress, Uri?>(
  RelayAddress.new,
);

class RelayAddress extends Notifier<Uri?> {
  @override
  Uri? build() =>
      ref.read(invitationAtStartupProvider)?.relay ??
      ref.read(relayAccessProvider)?.defaultAddress;

  void remember(Uri address) => state = address;
}

/// The colors of the others, in the order of their arrival in the room. None
/// is the blue of one's own selection.
const participantColors = [
  Color(0xFFD9480F),
  Color(0xFF2B8A3E),
  Color(0xFFC2255C),
  Color(0xFF7048E8),
  Color(0xFF0C8599),
  Color(0xFFE67700),
  Color(0xFF862E9C),
  Color(0xFF5C940D),
];

Color colorOf(Participant participant) =>
    participantColors[(participant.arrivalNumber - 1) %
        participantColors.length];

/// What the others see of this device: the sheet it shows and its selection.
typedef OwnPosition = ({SheetId? sheetId, SharedSelection? selection});

final ownPositionProvider = Provider<OwnPosition>(
  (ref) => (
    sheetId: ref.watch(activeSheetProvider.select((sheet) => sheet?.id)),
    selection: switch (ref.watch(selectionProvider)) {
      CellSelected(:final rowId, :final columnId) => SharedCell(
        rowId,
        columnId,
      ),
      CellRangeSelected(:final anchor, :final extent) => SharedCellRange(
        anchor,
        extent,
      ),
      RowSelected(:final rowId) => SharedRows({rowId}),
      RowsSelected(:final rowIds) => SharedRows(rowIds),
      ColumnSelected(:final columnId) => SharedColumns({columnId}),
      ColumnsSelected(:final columnIds) => SharedColumns(columnIds),
      // A calc cell is not drawn on the grid of the others.
      CalcCellSelected() || GroupCalcSelected() || null => null,
    },
  ),
);

/// The shared workbook of this window: `null` while it is not shared. Once
/// the session ended for another reason than leaving it, the state says why
/// until [Collaboration.dismissEnd].
final collaborationProvider =
    NotifierProvider<Collaboration, CollaborationState?>(Collaboration.new);

/// How many edits of this window were not written because of the others: the
/// workbook screen says so at each new one.
final refusedSharedEditCountProvider =
    NotifierProvider<RefusedSharedEditCount, int>(RefusedSharedEditCount.new);

class RefusedSharedEditCount extends Notifier<int> {
  @override
  int build() {
    final subscription = ref
        .watch(sharedStoreProvider)
        ?.refusedEdits
        .listen((_) => state++);
    ref.onDispose(() => subscription?.cancel());
    return 0;
  }
}

const refusedSharedEditText =
    'Votre modification n\'a pas été enregistrée : un autre participant '
    'venait de modifier ou de supprimer ce qu\'elle concernait.';

class Collaboration extends Notifier<CollaborationState?> {
  CollaborationSession? _session;
  StreamSubscription<CollaborationState>? _sessionChanges;

  @override
  CollaborationState? build() {
    ref.onDispose(() {
      unawaited(_sessionChanges?.cancel());
      unawaited(_session?.leave());
    });
    ref.listen(
      ownPositionProvider,
      (_, position) =>
          _session?.showPosition(position.sheetId, position.selection),
    );
    if ((ref.read(invitationAtStartupProvider), ref.read(relayAddressProvider))
        case (final invitation?, final relay?)) {
      Future.microtask(
        () => join(
          invitation.room,
          relay: relay,
          name: invitation.participantName ?? defaultGuestName,
        ),
      );
    }
    return null;
  }

  bool get isOffered =>
      ref.read(sharedStoreProvider) != null &&
      ref.read(relayAccessProvider) != null;

  /// The address of the relay the current session goes through.
  Uri? get relayInUse => _session?.relay;

  /// Opens a room for this workbook, on the relay at [relay], whose copy here
  /// is the reference.
  void share({required String name, required Uri relay}) {
    final (store, relayAccess) = _requirements();
    _start(
      name,
      CollaborationSession.host(
        store: store,
        relay: relay,
        openSocket: relayAccess.openSocket,
        name: name,
        workbookName: () => ref.read(workbookNameProvider),
      ),
    );
  }

  /// The workbook of this window becomes a copy of the one shared in [room]
  /// on the relay at [relay]: what it held is replaced.
  void join(String room, {required Uri relay, required String name}) {
    final (store, relayAccess) = _requirements();
    _start(
      name,
      CollaborationSession.join(
        room: room,
        store: store,
        relay: relay,
        openSocket: relayAccess.openSocket,
        name: name,
        workbookName: () => ref.read(workbookNameProvider),
        onWorkbookNameOfHost: (name) => unawaited(
          ref
              .read(workbookNameProvider.notifier)
              .rename(name)
              .catchError((Object _) {}),
        ),
      ),
    );
  }

  /// The host closes the room for everyone; a guest leaves alone. The copy of
  /// the workbook stays in this window.
  Future<void> leave() async {
    await _session?.leave();
  }

  void rename(String name) {
    ref.read(participantNameProvider.notifier).remember(name);
    _session?.rename(name);
  }

  void dismissEnd() {
    if (state?.status == CollaborationStatus.ended) state = null;
  }

  (SharedStore, RelayAccess) _requirements() =>
      switch ((ref.read(sharedStoreProvider), ref.read(relayAccessProvider))) {
        (final store?, final relay?) => (store, relay),
        _ => throw StateError('le partage n\'est pas disponible ici'),
      };

  void _start(String name, CollaborationSession session) {
    unawaited(_sessionChanges?.cancel());
    unawaited(_session?.leave());
    ref.read(participantNameProvider.notifier).remember(name);
    ref.read(relayAddressProvider.notifier).remember(session.relay);
    _session = session;
    state = session.state;
    _sessionChanges = session.changes.listen((changed) {
      if (!identical(_session, session)) return;
      final leftOnPurpose =
          changed.status == CollaborationStatus.ended &&
          changed.end == CollaborationEnd.left;
      state = leftOnPurpose ? null : changed;
    });
    final position = ref.read(ownPositionProvider);
    session.showPosition(position.sheetId, position.selection);
  }
}

/// The others whose selection lies in the sheet [sheetId], to draw on its
/// grid.
final othersInSheetProvider = Provider.family<List<Participant>, SheetId>((
  ref,
  sheetId,
) {
  final state = ref.watch(collaborationProvider);
  if (state == null || state.status == CollaborationStatus.ended) {
    return const [];
  }
  return [
    for (final participant in state.others)
      if (participant.sheetId == sheetId && participant.selection != null)
        participant,
  ];
});

/// What the people in the room are called on screen: an empty name is that of
/// a participant whose first message has not come yet.
String displayedNameOf(Participant participant) =>
    participant.name.trim().isEmpty ? 'Participant' : participant.name.trim();

/// Shows the sheet and the cell of [participant].
void goTo(WidgetRef ref, Participant participant) {
  final sheetId = participant.sheetId;
  if (sheetId == null) return;
  ref.read(chosenSheetIdProvider.notifier).choose(sheetId);
  final cell = switch (participant.selection) {
    SharedCell(:final rowId, :final columnId) => (rowId, columnId),
    SharedCellRange(:final anchor) => (anchor.rowId, anchor.columnId),
    SharedRows(:final rowIds) when rowIds.isNotEmpty => (rowIds.first, null),
    _ => null,
  };
  if (cell case (final rowId, final columnId)) {
    ref.read(rowToRevealProvider.notifier).reveal(rowId, columnId: columnId);
  }
}
