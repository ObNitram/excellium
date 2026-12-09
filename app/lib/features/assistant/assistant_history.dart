import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/providers.dart';

/// The past conversations, the most recently used first. They are kept beside
/// the workbook, and enter the history when a reply ends.
final assistantHistoryProvider =
    StreamProvider<List<AssistantConversationSummary>>(
      (ref) =>
          ref.watch(storeProvider).assistantConversations.watchConversations(),
    );
