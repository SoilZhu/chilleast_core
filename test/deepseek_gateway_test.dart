import 'dart:convert';
import 'dart:typed_data';

import 'package:chilleast_core/chilleast_core.dart';
import 'package:dio/dio.dart';
import 'package:test/test.dart';

class _FakeHttpClientAdapter implements HttpClientAdapter {
  _FakeHttpClientAdapter(this._handler);

  final Future<ResponseBody> Function(RequestOptions options) _handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      _handler(options);

  @override
  void close({bool force = false}) {}
}

void main() {
  group('DeepSeekGatewayImpl.parseSseLine', () {
    test('ignores blank lines and non-data lines', () {
      expect(DeepSeekGatewayImpl.parseSseLine(''), isNull);
      expect(DeepSeekGatewayImpl.parseSseLine('event: ping'), isNull);
      expect(DeepSeekGatewayImpl.parseSseLine('data: [DONE]'), isNull);
    });

    test('parses workflow_started event', () {
      final line = 'data: ${jsonEncode({
            'event': 'workflow_started',
            'conversation_id': 'conv-1',
            'message_id': 'msg-1',
            'task_id': 'task-1',
          })}';
      final ev = DeepSeekGatewayImpl.parseSseLine(line);
      expect(ev, isNotNull);
      expect(ev!.type, DeepSeekStreamEventType.workflowStarted);
      expect(ev.conversationId, 'conv-1');
      expect(ev.messageId, 'msg-1');
      expect(ev.taskId, 'task-1');
    });

    test('parses message delta event', () {
      final line = 'data: ${jsonEncode({
            'event': 'message',
            'conversation_id': 'conv-1',
            'message_id': 'msg-1',
            'answer': '你好！',
          })}';
      final ev = DeepSeekGatewayImpl.parseSseLine(line);
      expect(ev, isNotNull);
      expect(ev!.type, DeepSeekStreamEventType.messageDelta);
      expect(ev.answerDelta, '你好！');
    });

    test('parses error event', () {
      final line = 'data: ${jsonEncode({
            'event': 'error',
            'message': 'rate limited',
          })}';
      final ev = DeepSeekGatewayImpl.parseSseLine(line);
      expect(ev, isNotNull);
      expect(ev!.type, DeepSeekStreamEventType.error);
      expect(ev.errorMessage, 'rate limited');
    });

    test('parses message_end event', () {
      final line = 'data: ${jsonEncode({
            'event': 'message_end',
            'conversation_id': 'conv-1',
            'id': 'msg-1',
          })}';
      final ev = DeepSeekGatewayImpl.parseSseLine(line);
      expect(ev, isNotNull);
      expect(ev!.type, DeepSeekStreamEventType.messageEnd);
      expect(ev.messageId, 'msg-1');
    });
  });

  group('DeepSeek models', () {
    test('parses conversation and message json', () {
      final conv = DeepSeekConversation.fromJson({
        'id': 'c-1',
        'name': '你好',
        'created_at': 1700000000,
        'updated_at': 1700000100,
      });
      expect(conv.id, 'c-1');
      expect(conv.name, '你好');
      expect(conv.updatedDateTime, isNotNull);

      final msg = DeepSeekMessage.fromJson({
        'id': 'm-1',
        'conversation_id': 'c-1',
        'parent_message_id': '',
        'query': '你是谁',
        'answer': '我是校园助手',
        'created_at': 1700000050,
      });
      expect(msg.id, 'm-1');
      expect(msg.parentMessageId, isNull);
      expect(msg.query, '你是谁');
      expect(msg.answer, '我是校园助手');
    });
  });

  group('DeepSeekGatewayImpl token refresh retry', () {
    test('refreshes token once and retries listConversations on 401', () async {
      var passportCalls = 0;
      var listCalls = 0;
      final seenAuthHeaders = <String?>[];

      final dio = Dio(BaseOptions(validateStatus: (_) => true));
      dio.httpClientAdapter = _FakeHttpClientAdapter((options) async {
        if (options.path.endsWith('/api/passport')) {
          passportCalls++;
          final token = passportCalls == 1 ? 'tok-old' : 'tok-new';
          return ResponseBody.fromString(
            jsonEncode({'access_token': token}),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        }
        if (options.path.endsWith('/api/conversations')) {
          listCalls++;
          seenAuthHeaders.add(options.headers['Authorization'] as String?);
          if (listCalls == 1) {
            return ResponseBody.fromString(
              jsonEncode({'code': 'unauthorized', 'message': 'Invalid token'}),
              401,
              headers: {
                Headers.contentTypeHeader: ['application/json'],
              },
            );
          }
          return ResponseBody.fromString(
            jsonEncode({'data': []}),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        }
        return ResponseBody.fromString('{}', 404);
      });

      final gateway = DeepSeekGatewayImpl(dio: dio);
      final convs = await gateway.listConversations();

      expect(convs, isEmpty);
      expect(passportCalls, 2);
      expect(seenAuthHeaders[0], 'Bearer tok-old');
      expect(seenAuthHeaders[1], 'Bearer tok-new');
    });

    test('refreshes token once and retries sendMessageStream on 401', () async {
      var passportCalls = 0;
      var chatCalls = 0;
      final seenAuthHeaders = <String?>[];

      final dio = Dio(BaseOptions(validateStatus: (_) => true));
      dio.httpClientAdapter = _FakeHttpClientAdapter((options) async {
        if (options.path.endsWith('/api/passport')) {
          passportCalls++;
          final token = passportCalls == 1 ? 'tok-old' : 'tok-new';
          return ResponseBody.fromString(
            jsonEncode({'access_token': token}),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        }
        if (options.path.endsWith('/api/chat-messages')) {
          chatCalls++;
          seenAuthHeaders.add(options.headers['Authorization'] as String?);
          if (chatCalls == 1) {
            return ResponseBody.fromString(
              jsonEncode({'message': 'Invalid token'}),
              401,
              headers: {
                Headers.contentTypeHeader: ['application/json'],
              },
            );
          }
          final sse = 'data: ${jsonEncode({
                'event': 'message',
                'conversation_id': 'c1',
                'message_id': 'm1',
                'answer': 'hello',
              })}\n\n'
              'data: ${jsonEncode({
                'event': 'message_end',
                'conversation_id': 'c1',
                'id': 'm1',
              })}\n\n';
          return ResponseBody.fromString(
            sse,
            200,
            headers: {
              Headers.contentTypeHeader: ['text/event-stream'],
            },
          );
        }
        return ResponseBody.fromString('{}', 404);
      });

      final gateway = DeepSeekGatewayImpl(dio: dio);
      final events = await gateway.sendMessageStream(query: 'hi').toList();

      expect(passportCalls, 2);
      expect(chatCalls, 2);
      expect(seenAuthHeaders, ['Bearer tok-old', 'Bearer tok-new']);
      expect(events.first.type, DeepSeekStreamEventType.messageDelta);
      expect(events.first.answerDelta, 'hello');
      expect(events.last.type, DeepSeekStreamEventType.messageEnd);
    });

    test('yields error event on non-401 HTTP failure in sendMessageStream', () async {
      final dio = Dio(BaseOptions(validateStatus: (_) => true));
      dio.httpClientAdapter = _FakeHttpClientAdapter((options) async {
        if (options.path.endsWith('/api/passport')) {
          return ResponseBody.fromString(
            jsonEncode({'access_token': 'tok-1'}),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        }
        return ResponseBody.fromString(
          jsonEncode({'message': 'upstream busy'}),
          503,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      });

      final gateway = DeepSeekGatewayImpl(dio: dio);
      final events = await gateway.sendMessageStream(query: 'hi').toList();

      expect(events, hasLength(1));
      expect(events.first.type, DeepSeekStreamEventType.error);
      expect(events.first.errorMessage, 'upstream busy');
    });
  });
}
