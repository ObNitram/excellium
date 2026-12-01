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

/// "Aujourd'hui, 14:05", "Hier, 9:30", "28 nov.", "3 déc. 2025".
String conversationDateLabel(DateTime at, {required DateTime now}) {
  final day = DateTime(at.year, at.month, at.day);
  final today = DateTime(now.year, now.month, now.day);
  final time = '${at.hour}:${at.minute.toString().padLeft(2, '0')}';
  if (day == today) return 'Aujourd\'hui, $time';
  if (day == DateTime(now.year, now.month, now.day - 1)) return 'Hier, $time';
  const months = [
    'janv.',
    'févr.',
    'mars',
    'avr.',
    'mai',
    'juin',
    'juil.',
    'août',
    'sept.',
    'oct.',
    'nov.',
    'déc.',
  ];
  final dayAndMonth = '${at.day} ${months[at.month - 1]}';
  return at.year == now.year ? dayAndMonth : '$dayAndMonth ${at.year}';
}
