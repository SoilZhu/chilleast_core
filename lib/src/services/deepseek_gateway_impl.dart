import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import '../auth/campus_endpoints.dart';
import '../contracts/campus_exception.dart';
import '../contracts/deepseek_gateway.dart';
import '../contracts/host_ports.dart';
import '../models/deepseek_models.dart';

/// Pure-Dart implementation of [DeepSeekGateway] talking to HUNAU's Dify-backed
/// DeepSeek service at `https://deepseek.hunau.edu.cn`.
///
/// Uses the direct campus URL so `WebVpnProxyController` (`auto` mode) routes
/// directly when reachable and automatically falls back to WebVPN otherwise.
class DeepSeekGatewayImpl implements DeepSeekGateway {
  DeepSeekGatewayImpl({
    required Dio dio,
    KeyValueStore? keyValueStore,
    CampusLogger? logger,
    this.baseUrl = CampusEndpoints.deepseekBaseUrl,
    this.appCode = CampusEndpoints.deepseekAppCode,
    this.tokenStorageKey = defaultTokenStorageKey,
  })  : _dio = dio,
        _keyValueStore = keyValueStore,
        _logger = logger;

  static const String defaultTokenStorageKey =
      'chilleast_core.deepseek_webapp_token';

  final Dio _dio;
  final KeyValueStore? _keyValueStore;
  final CampusLogger? _logger;
  final String baseUrl;
  final String appCode;
  final String tokenStorageKey;

  String? _token;
  Future<String>? _inFlightToken;

  @override
  Future<String> ensureToken({bool forceRefresh = false}) async {
    if (!forceRefresh && _token != null && _token!.isNotEmpty) {
      return _token!;
    }
    if (!forceRefresh && _keyValueStore != null) {
      final stored = await _keyValueStore.getString(tokenStorageKey);
      if (stored != null && stored.isNotEmpty) {
        _token = stored;
        return stored;
      }
    }
    if (_inFlightToken != null) {
      return _inFlightToken!;
    }

    final future = _fetchPassportToken();
    _inFlightToken = future;
    try {
      final tok = await future;
      _token = tok;
      if (_keyValueStore != null) {
        await _keyValueStore.setString(tokenStorageKey, tok);
      }
      return tok;
    } finally {
      if (identical(_inFlightToken, future)) {
        _inFlightToken = null;
      }
    }
  }

  Future<String> _fetchPassportToken() async {
    _logger?.call(CampusLogLevel.info, 'Fetching DeepSeek Dify passport token');
    final response = await _dio.get<dynamic>(
      '$baseUrl/api/passport',
      options: Options(
        validateStatus: (status) => status != null && status < 500,
        headers: {
          'Accept': 'application/json',
          'X-App-Code': appCode,
          'Origin': baseUrl,
          'Referer': '$baseUrl/chat/$appCode',
        },
      ),
    );
    final raw = response.data;
    Map<String, dynamic>? data;
    try {
      final decoded = raw is String ? jsonDecode(raw) : raw;
      if (decoded is Map<String, dynamic>) {
        data = decoded;
      } else if (decoded is Map) {
        data = Map<String, dynamic>.from(decoded);
      }
    } catch (_) {
      data = null;
    }

    final accessToken = (data?['access_token'] ?? data?['token'] ?? '')
        .toString()
        .trim();
    if (accessToken.isEmpty) {
      final contentType = response.headers.value('content-type') ?? 'unknown';
      final keys = data?.keys.toList(growable: false) ?? const <String>[];
      final errCode = data?['code'] ?? data?['message'] ?? '';
      _logger?.call(
        CampusLogLevel.warning,
        'DeepSeek /api/passport returned no token (status=${response.statusCode}, contentType=$contentType, keys=$keys, code=$errCode)',
      );
      throw AuthorizationException(
        '获取 DeepSeek 访问令牌失败（HTTP ${response.statusCode}，$contentType${errCode.toString().isNotEmpty ? '，$errCode' : ''}）',
      );
    }
    return accessToken;
  }

  Future<Map<String, String>> _authHeaders({bool forceRefresh = false}) async {
    final token = await ensureToken(forceRefresh: forceRefresh);
    return {
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/json',
      'Origin': baseUrl,
      'Referer': '$baseUrl/chat/$appCode',
    };
  }

  /// Requests a fresh token if [statusCode] indicates an expired/invalid
  /// Dify WebApp token (`401` or unauthorized error body), and retries once.
  bool _isTokenExpiredResponse(Response<dynamic> response) {
    final status = response.statusCode ?? 0;
    if (status == 401) return true;
    final raw = response.data;
    if (raw == null || raw is ResponseBody) return false;
    try {
      final decoded = raw is String ? jsonDecode(raw) : raw;
      if (decoded is Map) {
        final code = (decoded['code'] ?? '').toString().toLowerCase();
        final message = (decoded['message'] ?? '').toString().toLowerCase();
        if (code == 'unauthorized' ||
            code == 'invalid_token' ||
            message.contains('invalid token') ||
            message.contains('token expired') ||
            message.contains('authorization header')) {
          return true;
        }
      }
    } catch (_) {
      // Non-JSON error body; rely on HTTP status only.
    }
    return false;
  }

  Future<Response<dynamic>> _getWithTokenRetry(
    String url, {
    Map<String, dynamic>? queryParameters,
  }) async {
    var headers = await _authHeaders();
    var response = await _dio.get<dynamic>(
      url,
      queryParameters: queryParameters,
      options: Options(headers: headers),
    );
    if (_isTokenExpiredResponse(response)) {
      _logger?.call(
        CampusLogLevel.info,
        'DeepSeek token rejected (HTTP ${response.statusCode}), refreshing',
      );
      headers = await _authHeaders(forceRefresh: true);
      response = await _dio.get<dynamic>(
        url,
        queryParameters: queryParameters,
        options: Options(headers: headers),
      );
    }
    return response;
  }

  Future<Response<dynamic>> _postWithTokenRetry(
    String url, {
    Object? data,
  }) async {
    var headers = await _authHeaders();
    var response = await _dio.post<dynamic>(
      url,
      data: data,
      options: Options(headers: headers),
    );
    if (_isTokenExpiredResponse(response)) {
      _logger?.call(
        CampusLogLevel.info,
        'DeepSeek token rejected (HTTP ${response.statusCode}), refreshing',
      );
      headers = await _authHeaders(forceRefresh: true);
      response = await _dio.post<dynamic>(
        url,
        data: data,
        options: Options(headers: headers),
      );
    }
    return response;
  }

  @override
  Future<DeepSeekSiteInfo> fetchSiteInfo() async {
    String title = '湖南农业大学 DeepSeek';
    String opening = '我是湖南农业大学DeepSeek机器人，请问有什么可以帮您的吗？';
    bool retriever = false;

    try {
      final siteResp = await _getWithTokenRetry('$baseUrl/api/site');
      final siteMap = _asMap(siteResp.data);
      final site = siteMap['site'];
      if (site is Map && site['title'] is String) {
        title = site['title'] as String;
      }
    } catch (e) {
      _logger?.call(CampusLogLevel.warning, 'DeepSeek /api/site failed: $e');
    }

    try {
      final paramResp = await _getWithTokenRetry('$baseUrl/api/parameters');
      final paramMap = _asMap(paramResp.data);
      final os = paramMap['opening_statement'];
      if (os is String && os.isNotEmpty) {
        opening = os;
      }
      final rr = paramMap['retriever_resource'];
      if (rr is Map && rr['enabled'] == true) {
        retriever = true;
      }
    } catch (e) {
      _logger?.call(
        CampusLogLevel.warning,
        'DeepSeek /api/parameters failed: $e',
      );
    }

    return DeepSeekSiteInfo(
      title: title,
      openingStatement: opening,
      retrieverResourceEnabled: retriever,
    );
  }

  @override
  Future<List<DeepSeekConversation>> listConversations({
    int limit = 100,
  }) async {
    final pinned = await _fetchConversationPage(
      limit: limit,
      pinned: true,
    );
    final normal = await _fetchConversationPage(
      limit: limit,
      pinned: false,
    );
    return [...pinned, ...normal];
  }

  Future<List<DeepSeekConversation>> _fetchConversationPage({
    required int limit,
    required bool pinned,
  }) async {
    final response = await _getWithTokenRetry(
      '$baseUrl/api/conversations',
      queryParameters: {
        'limit': limit,
        'pinned': pinned.toString(),
      },
    );
    final map = _asMap(response.data);
    final data = map['data'];
    if (data is! List) return const [];
    return data
        .whereType<Map>()
        .map(
          (e) => DeepSeekConversation.fromJson(
            Map<String, dynamic>.from(e),
            pinned: pinned,
          ),
        )
        .toList(growable: false);
  }

  @override
  Future<List<DeepSeekMessage>> listMessages({
    required String conversationId,
    int limit = 20,
    String lastId = '',
  }) async {
    final response = await _getWithTokenRetry(
      '$baseUrl/api/messages',
      queryParameters: {
        'conversation_id': conversationId,
        'limit': limit,
        'last_id': lastId,
      },
    );
    final map = _asMap(response.data);
    final data = map['data'];
    if (data is! List) return const [];
    return data
        .whereType<Map>()
        .map((e) => DeepSeekMessage.fromJson(Map<String, dynamic>.from(e)))
        .toList(growable: false);
  }

  @override
  Future<DeepSeekConversation> renameConversation({
    required String conversationId,
    required String name,
  }) async {
    final response = await _postWithTokenRetry(
      '$baseUrl/api/conversations/$conversationId/name',
      data: jsonEncode({
        'auto_generate': false,
        'name': name.trim(),
      }),
    );
    return DeepSeekConversation.fromJson(_asMap(response.data));
  }

  @override
  Stream<DeepSeekStreamEvent> sendMessageStream({
    required String query,
    String conversationId = '',
    String? parentMessageId,
  }) async* {
    final body = jsonEncode({
      'response_mode': 'streaming',
      'conversation_id': conversationId,
      'files': const <dynamic>[],
      'query': query,
      'inputs': const <String, dynamic>{},
      'parent_message_id': parentMessageId,
    });

    Future<Response<ResponseBody>> doPost({bool forceRefresh = false}) async {
      final headers = await _authHeaders(forceRefresh: forceRefresh);
      return _dio.post<ResponseBody>(
        '$baseUrl/api/chat-messages',
        data: body,
        options: Options(
          responseType: ResponseType.stream,
          headers: {
            ...headers,
            'Accept': 'text/event-stream',
          },
          receiveTimeout: const Duration(minutes: 2),
        ),
      );
    }

    var response = await doPost();
    if (response.statusCode == 401) {
      _logger?.call(
        CampusLogLevel.info,
        'DeepSeek stream rejected (HTTP 401), refreshing token and retrying',
      );
      await response.data?.stream.drain<void>().catchError((_) {});
      response = await doPost(forceRefresh: true);
    }

    final streamBody = response.data;
    if (streamBody == null) {
      yield const DeepSeekStreamEvent(
        type: DeepSeekStreamEventType.error,
        errorMessage: '未收到流式响应',
      );
      return;
    }

    final status = response.statusCode ?? 200;
    if (status >= 400) {
      final rawText = await streamBody.stream
          .cast<List<int>>()
          .transform(const Utf8Decoder(allowMalformed: true))
          .join();
      String message = '对话请求失败（HTTP $status）';
      try {
        final decoded = jsonDecode(rawText);
        if (decoded is Map && decoded['message'] is String) {
          final m = (decoded['message'] as String).trim();
          if (m.isNotEmpty) message = m;
        }
      } catch (_) {
        // Keep default status-based message.
      }
      yield DeepSeekStreamEvent(
        type: DeepSeekStreamEventType.error,
        errorMessage: message,
      );
      return;
    }

    final lineStream = streamBody.stream
        .cast<List<int>>()
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter());

    await for (final line in lineStream) {
      final event = parseSseLine(line);
      if (event != null) {
        yield event;
      }
    }
  }

  @override
  Future<void> stopMessage({required String taskId}) async {
    final trimmed = taskId.trim();
    if (trimmed.isEmpty) return;
    await _postWithTokenRetry('$baseUrl/api/chat-messages/$trimmed/stop');
  }

  /// Parses a single SSE line from Dify `/api/chat-messages`.
  ///
  /// Returns `null` for blank lines, comments, or non-data lines.
  static DeepSeekStreamEvent? parseSseLine(String rawLine) {
    final line = rawLine.trim();
    if (line.isEmpty || !line.startsWith('data:')) {
      return null;
    }
    final payload = line.substring(5).trim();
    if (payload.isEmpty || payload == '[DONE]') {
      return null;
    }

    dynamic decoded;
    try {
      decoded = jsonDecode(payload);
    } catch (_) {
      return null;
    }
    if (decoded is! Map) return null;
    final map = Map<String, dynamic>.from(decoded);
    final rawEvent = (map['event'] ?? '').toString();
    final convId = (map['conversation_id'] ?? '').toString();
    final msgId = (map['message_id'] ?? map['id'] ?? '').toString();
    final taskId = (map['task_id'] ?? '').toString();

    final type = switch (rawEvent) {
      'workflow_started' => DeepSeekStreamEventType.workflowStarted,
      'node_started' => DeepSeekStreamEventType.nodeStarted,
      'node_finished' => DeepSeekStreamEventType.nodeFinished,
      'message' || 'agent_message' => DeepSeekStreamEventType.messageDelta,
      'workflow_finished' => DeepSeekStreamEventType.workflowFinished,
      'message_end' => DeepSeekStreamEventType.messageEnd,
      'error' => DeepSeekStreamEventType.error,
      _ => DeepSeekStreamEventType.other,
    };

    return DeepSeekStreamEvent(
      type: type,
      conversationId: convId,
      messageId: msgId,
      taskId: taskId,
      answerDelta:
          type == DeepSeekStreamEventType.messageDelta ? (map['answer'] ?? '').toString() : '',
      errorMessage:
          type == DeepSeekStreamEventType.error ? (map['message'] ?? '对话请求失败').toString() : null,
      rawEvent: rawEvent,
    );
  }

  Map<String, dynamic> _asMap(dynamic raw) {
    final decoded = raw is String ? jsonDecode(raw) : raw;
    if (decoded is Map<String, dynamic>) return decoded;
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    throw const CampusException('DeepSeek 接口返回格式异常');
  }
}
