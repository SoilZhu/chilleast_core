/// Pure-Dart models for HUNAU's campus DeepSeek (Dify Web App) service.
class DeepSeekSiteInfo {
  const DeepSeekSiteInfo({
    required this.title,
    required this.openingStatement,
    this.retrieverResourceEnabled = false,
  });

  final String title;
  final String openingStatement;
  final bool retrieverResourceEnabled;
}

class DeepSeekConversation {
  const DeepSeekConversation({
    required this.id,
    required this.name,
    this.introduction = '',
    this.createdAt = 0,
    this.updatedAt = 0,
    this.pinned = false,
  });

  final String id;
  final String name;
  final String introduction;
  final int createdAt;
  final int updatedAt;
  final bool pinned;

  DateTime? get updatedDateTime => updatedAt > 0
      ? DateTime.fromMillisecondsSinceEpoch(updatedAt * 1000)
      : (createdAt > 0
          ? DateTime.fromMillisecondsSinceEpoch(createdAt * 1000)
          : null);

  DeepSeekConversation copyWith({
    String? name,
    bool? pinned,
    int? updatedAt,
  }) {
    return DeepSeekConversation(
      id: id,
      name: name ?? this.name,
      introduction: introduction,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      pinned: pinned ?? this.pinned,
    );
  }

  factory DeepSeekConversation.fromJson(
    Map<String, dynamic> json, {
    bool pinned = false,
  }) {
    return DeepSeekConversation(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '新对话').toString(),
      introduction: (json['introduction'] ?? '').toString(),
      createdAt: _asInt(json['created_at']),
      updatedAt: _asInt(json['updated_at']),
      pinned: pinned,
    );
  }
}

class DeepSeekMessage {
  const DeepSeekMessage({
    required this.id,
    required this.conversationId,
    this.parentMessageId,
    required this.query,
    required this.answer,
    this.createdAt = 0,
    this.status = 'normal',
    this.error,
  });

  final String id;
  final String conversationId;
  final String? parentMessageId;
  final String query;
  final String answer;
  final int createdAt;
  final String status;
  final String? error;

  factory DeepSeekMessage.fromJson(Map<String, dynamic> json) {
    final parent = json['parent_message_id'];
    return DeepSeekMessage(
      id: (json['id'] ?? '').toString(),
      conversationId: (json['conversation_id'] ?? '').toString(),
      parentMessageId:
          parent is String && parent.isNotEmpty ? parent : null,
      query: (json['query'] ?? '').toString(),
      answer: (json['answer'] ?? '').toString(),
      createdAt: _asInt(json['created_at']),
      status: (json['status'] ?? 'normal').toString(),
      error: json['error']?.toString(),
    );
  }
}

enum DeepSeekStreamEventType {
  workflowStarted,
  nodeStarted,
  nodeFinished,
  messageDelta,
  workflowFinished,
  messageEnd,
  error,
  other,
}

class DeepSeekStreamEvent {
  const DeepSeekStreamEvent({
    required this.type,
    this.conversationId = '',
    this.messageId = '',
    this.taskId = '',
    this.answerDelta = '',
    this.errorMessage,
    this.rawEvent = '',
  });

  final DeepSeekStreamEventType type;
  final String conversationId;
  final String messageId;
  final String taskId;
  final String answerDelta;
  final String? errorMessage;
  final String rawEvent;
}

int _asInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? 0;
  return 0;
}
