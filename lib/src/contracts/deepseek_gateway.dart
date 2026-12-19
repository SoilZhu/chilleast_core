import '../models/deepseek_models.dart';

/// Pure-Dart gateway contract for HUNAU's campus DeepSeek (Dify Web App).
abstract interface class DeepSeekGateway {
  /// Obtains (or returns a cached) Dify WebApp Bearer token via `/api/passport`.
  Future<String> ensureToken({bool forceRefresh = false});

  /// Fetches site metadata and opening statement from `/api/site` + `/api/parameters`.
  Future<DeepSeekSiteInfo> fetchSiteInfo();

  /// Lists pinned and normal conversations from `/api/conversations`.
  Future<List<DeepSeekConversation>> listConversations({int limit = 100});

  /// Lists messages for [conversationId] from `/api/messages`.
  Future<List<DeepSeekMessage>> listMessages({
    required String conversationId,
    int limit = 20,
    String lastId = '',
  });

  /// Renames a conversation via `POST /api/conversations/{id}/name`.
  Future<DeepSeekConversation> renameConversation({
    required String conversationId,
    required String name,
  });

  /// Streams a chat reply from `POST /api/chat-messages` (`response_mode: streaming`).
  Stream<DeepSeekStreamEvent> sendMessageStream({
    required String query,
    String conversationId = '',
    String? parentMessageId,
  });

  /// Requests the server to stop an in-flight streaming response.
  Future<void> stopMessage({required String taskId});
}
