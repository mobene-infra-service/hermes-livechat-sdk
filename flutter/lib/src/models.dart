/// DTOs returned by `internal/livechat/http.go`.
///
/// Field names match the backend JSON exactly. Unknown fields are ignored.
class Conversation {
  const Conversation({
    required this.uuid,
    required this.status,
    required this.channelType,
    required this.channelId,
    this.assigneeType,
    this.assigneeCode,
    this.lastMessageAt,
    this.lastMessagePreview,
    this.unreadCountVisitor = 0,
    this.createdAt,
    this.closedBy,
    this.satisfaction,
  });

  final String uuid;
  final String status;
  final String? assigneeType;
  final String? assigneeCode;
  final String channelType;
  final String channelId;
  final int? lastMessageAt;
  final String? lastMessagePreview;
  final int unreadCountVisitor;
  final int? createdAt;
  final String? closedBy;
  final ConversationSatisfaction? satisfaction;

  factory Conversation.fromJson(Map<String, Object?> json) {
    final raw = json['satisfaction'];
    return Conversation(
      uuid: json['uuid'] as String,
      status: json['status'] as String,
      assigneeType: json['assignee_type'] as String?,
      assigneeCode: json['assignee_code'] as String?,
      channelType: json['channel_type'] as String,
      channelId: json['channel_id'] as String,
      lastMessageAt: _asInt(json['last_message_at']),
      lastMessagePreview: json['last_message_preview'] as String?,
      unreadCountVisitor: _asInt(json['unread_count_visitor']) ?? 0,
      createdAt: _asInt(json['created_at']),
      closedBy: json['closed_by'] as String?,
      satisfaction: raw is Map ? ConversationSatisfaction.fromJson(Map<String,Object?>.from(raw)) : null,
    );
  }
}

class SatisfactionFormConfig {
  const SatisfactionFormConfig({this.modalTitle, this.solvedItem, this.ratingItem, this.remarkItem, this.submitButtonText, this.thankYouText});
  final String? modalTitle;
  final Map<String, Object?>? solvedItem;
  final Map<String, Object?>? ratingItem;
  final Map<String, Object?>? remarkItem;
  final String? submitButtonText;
  final String? thankYouText;
  factory SatisfactionFormConfig.fromJson(Map<String,Object?> json) => SatisfactionFormConfig(
    modalTitle: json['modal_title'] as String?,
    solvedItem: _asMap(json['solved_item']), ratingItem: _asMap(json['rating_item']), remarkItem: _asMap(json['remark_item']),
    submitButtonText: json['submit_button_text'] as String?, thankYouText: json['thank_you_text'] as String?,
  );
}

class ConversationSatisfaction {
  const ConversationSatisfaction({required this.status, this.invitedAt, this.expiresAt, this.evaluatedAt, this.solved, this.rating, this.ratingLabel, this.remark, this.formConfig});
  final String status;
  final int? invitedAt;
  final int? expiresAt;
  final int? evaluatedAt;
  final bool? solved;
  final int? rating;
  final String? ratingLabel;
  final String? remark;
  final SatisfactionFormConfig? formConfig;
  factory ConversationSatisfaction.fromJson(Map<String,Object?> json) {
    final form = json['form_config'];
    final status = json['status'];
    final solved = json['solved'];
    final label = json['rating_label'];
    final remark = json['remark'];
    return ConversationSatisfaction(status: status is String ? status : 'not_invited', invitedAt: _asInt(json['invited_at']), expiresAt: _asInt(json['expires_at']), evaluatedAt: _asInt(json['evaluated_at']), solved: solved is bool ? solved : null, rating: _asInt(json['rating']), ratingLabel: label is String ? label : null, remark: remark is String ? remark : null, formConfig: form is Map ? SatisfactionFormConfig.fromJson(Map<String,Object?>.from(form)) : null);
  }
}

Map<String,Object?>? _asMap(Object? value) => value is Map ? Map<String,Object?>.from(value) : null;

class Message {
  const Message({
    required this.uuid,
    required this.conversationId,
    required this.clientMsgId,
    required this.senderType,
    required this.senderId,
    required this.contentType,
    required this.content,
    required this.createdAt,
    this.status,
    this.readAt,
  });

  final String uuid;
  final String conversationId;
  final String clientMsgId;

  /// `visitor` / `bot` / `system` / (P1) `agent`
  final String senderType;
  final String senderId;

  /// `text` / `image` / `file` / `welcome` / `close`
  final String contentType;
  final Map<String, Object?> content;
  final String? status;
  final int? readAt;
  final int createdAt;

  factory Message.fromJson(Map<String, Object?> json) {
    return Message(
      uuid: json['uuid'] as String,
      conversationId: (json['conversation_id'] ?? '').toString(),
      clientMsgId: (json['client_msg_id'] ?? '') as String,
      senderType: json['sender_type'] as String,
      senderId: json['sender_id'] as String,
      contentType: json['content_type'] as String,
      content: Map<String, Object?>.from(json['content'] as Map),
      status: json['status'] as String?,
      readAt: _asInt(json['read_at']),
      createdAt: _asInt(json['created_at']) ?? 0,
    );
  }
}

class SendMessageResult {
  const SendMessageResult({
    required this.message,
    required this.messages,
    this.conversation,
  });

  final Conversation? conversation;
  final Message message;
  final List<Message> messages;

  factory SendMessageResult.fromJson(Map<String, Object?> json) {
    final conversationJson = json['conversation'];
    final message = Message.fromJson(_messageEnvelope(json));
    final items = json['messages'] is List
        ? (json['messages'] as List)
            .whereType<Map>()
            .map((item) => Message.fromJson(Map<String, Object?>.from(item)))
            .toList()
        : <Message>[];
    return SendMessageResult(
      conversation: conversationJson is Map
          ? Conversation.fromJson(Map<String, Object?>.from(conversationJson))
          : null,
      message: message,
      messages: items.isEmpty ? [message] : items,
    );
  }
}

class ConversationEvent {
  const ConversationEvent({
    required this.eventType,
    required this.createdAt,
    this.fromStatus,
    this.toStatus,
    this.actorType,
    this.actorId,
    this.payload,
  });

  final String eventType;
  final int createdAt;
  final String? fromStatus;
  final String? toStatus;
  final String? actorType;
  final String? actorId;
  final Map<String, Object?>? payload;

  factory ConversationEvent.fromJson(Map<String, Object?> json) {
    return ConversationEvent(
      eventType: json['event_type'] as String,
      fromStatus: json['from_status'] as String?,
      toStatus: json['to_status'] as String?,
      actorType: json['actor_type'] as String?,
      actorId: json['actor_id'] as String?,
      payload: json['payload'] is Map
          ? Map<String, Object?>.from(json['payload'] as Map)
          : null,
      createdAt: _asInt(json['created_at']) ?? 0,
    );
  }
}

/// Centrifugo publication envelope as defined in design §5.3.
class Publication {
  const Publication({
    required this.type,
    this.version = 1,
    this.eventId,
    this.orgCode,
    this.conversation,
    this.message,
    this.event,
    this.readMessageId,
    this.readAt,
    this.readerType,
    this.readerId,
  });

  final int version;
  final String type;
  final String? eventId;
  final String? orgCode;
  final Conversation? conversation;
  final Message? message;
  final ConversationEvent? event;

  // Used only when type == 'livechat.message.read'.
  final String? readMessageId;
  final int? readAt;
  final String? readerType;
  final String? readerId;

  factory Publication.fromJson(Map<String, Object?> json) {
    final messageJson = json['message'];
    final conversationJson = json['conversation'];
    final eventJson = json['event'];
    Message? msg;
    String? readMsgId;
    int? readAt;
    String? readerType;
    String? readerId;
    if (messageJson is Map) {
      final m = Map<String, Object?>.from(messageJson);
      readMsgId = m['uuid'] as String?;
      readAt = _asInt(m['read_at']);
      readerType = m['reader_type'] as String?;
      readerId = m['reader_id'] as String?;
      if (m['client_msg_id'] != null || m['content_type'] != null) {
        // It's a real message envelope, not the bare read receipt shape.
        msg = Message.fromJson(m);
      }
    }
    return Publication(
      version: _asInt(json['v']) ?? 1,
      type: json['type'] as String,
      eventId: json['event_id'] as String?,
      orgCode: json['org_code'] as String?,
      conversation: conversationJson is Map
          ? Conversation.fromJson(Map<String, Object?>.from(conversationJson))
          : null,
      message: msg,
      event: eventJson is Map
          ? ConversationEvent.fromJson(Map<String, Object?>.from(eventJson))
          : null,
      readMessageId: readMsgId,
      readAt: readAt,
      readerType: readerType,
      readerId: readerId,
    );
  }
}

int? _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

Map<String, Object?> _messageEnvelope(Map<String, Object?> json) {
  final inner = json['message'];
  if (inner is Map) return Map<String, Object?>.from(inner);
  return json;
}
