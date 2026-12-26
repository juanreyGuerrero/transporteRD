import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

enum ChatNotificationType { newCase, driverReplied, newMessage }

class ChatNotificationEvent {
  const ChatNotificationEvent({
    required this.caseId,
    required this.type,
    this.preview,
  });

  final String caseId;
  final ChatNotificationType type;
  final String? preview;
}

class ChatNotificationService extends ChangeNotifier {
  ChatNotificationService(
    this._client, {
    required this.userId,
    this.companyId,
    required this.operatorMode,
    this.isGlobalAdmin = false,
  });

  final SupabaseClient _client;
  final String userId;
  final String? companyId;
  final bool operatorMode;
  final bool isGlobalAdmin;

  RealtimeChannel? _casesChannel;
  RealtimeChannel? _messagesChannel;
  int _unreadCount = 0;
  ChatNotificationEvent? _latestEvent;
  bool _disposed = false;

  int get unreadCount => _unreadCount;
  ChatNotificationEvent? get latestEvent => _latestEvent;

  void start() {
    if (_casesChannel != null) return;
    final filterValue = operatorMode ? companyId : userId;
    if (!isGlobalAdmin && (filterValue == null || filterValue.isEmpty)) return;
    final casesFilter = isGlobalAdmin
        ? null
        : PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: operatorMode ? 'company_id' : 'passenger_profile_id',
            value: filterValue!,
          );

    try {
      _casesChannel = _client
          .channel(
            'chat-notify-cases-${isGlobalAdmin ? 'global' : (operatorMode ? 'op' : userId)}',
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'support_cases',
            filter: casesFilter,
            callback: (payload) {
              if (!operatorMode) return;
              final record = payload.newRecord;
              final caseId = record['id'] as String?;
              if (caseId == null) return;
              _emit(
                ChatNotificationEvent(
                  caseId: caseId,
                  type: ChatNotificationType.newCase,
                  preview: record['subject'] as String?,
                ),
              );
            },
          )
          .subscribe();

      _messagesChannel = _client
          .channel('chat-notify-messages-${operatorMode ? 'op' : userId}')
          .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'support_messages',
            callback: (payload) {
              final record = payload.newRecord;
              final senderId = record['sender_profile_id'] as String?;
              final caseId = record['case_id'] as String?;
              if (caseId == null || senderId == null || senderId == userId) {
                return;
              }
              _emit(
                ChatNotificationEvent(
                  caseId: caseId,
                  type: operatorMode
                      ? ChatNotificationType.newMessage
                      : ChatNotificationType.driverReplied,
                  preview: record['body'] as String?,
                ),
              );
            },
          )
          .subscribe();
    } catch (_) {
      // Ignore realtime subscription errors in offline or mocked environments.
    }
  }

  void _emit(ChatNotificationEvent event) {
    if (_disposed) return;
    _unreadCount += 1;
    _latestEvent = event;
    notifyListeners();
  }

  void markAllRead() {
    if (_disposed || _unreadCount == 0) return;
    _unreadCount = 0;
    _latestEvent = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    final casesChannel = _casesChannel;
    final messagesChannel = _messagesChannel;
    _casesChannel = null;
    _messagesChannel = null;
    if (casesChannel != null) {
      unawaited(_client.removeChannel(casesChannel));
    }
    if (messagesChannel != null) {
      unawaited(_client.removeChannel(messagesChannel));
    }
    super.dispose();
  }
}
