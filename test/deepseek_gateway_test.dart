import 'dart:convert';

import 'package:chilleast_core/chilleast_core.dart';
import 'package:test/test.dart';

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
}
