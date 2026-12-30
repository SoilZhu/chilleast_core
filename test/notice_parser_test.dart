import 'dart:convert';

import 'package:chilleast_core/chilleast_core.dart';
import 'package:test/test.dart';

void main() {
  group('NoticeParser.parseNoticeDetail', () {
    test('parses interleaved text, links, images, and teacher avatar fields',
        () {
      final payload = {
        'status': true,
        'msg': {
          'uuid': r'$CACG$00000000-0000-0000-0000-000000000001',
          'idCode': 'FAKEIDCODE0001',
          'title': '课程考试安排',
          'content': '请查阅以下安排\n直播地址：https://zhibo.example.com/123',
          'createrName': '张老师',
          'createrPic':
              'https://photo.chaoxing.com/p/10000001_120?flag=1&psize=120_120c&ext=jpg',
          'createrPuid': 10000001,
          'sendTime': '2026-12-23 16:39:41',
          'ftime': '2026-12-23 16:39',
          'isread': 1,
          'isRtf': 1,
          'count_all': 100,
          'count_read': 80,
          'imgs': [
            {
              'imgUrl':
                  'https://p.cldisk.com/star4/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa/origin.jpg?rw=653&rh=111',
              'litimg':
                  'https://p.cldisk.com/star4/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa/653_111f.png?rw=653&rh=111',
              'width': 653,
              'height': 111,
              'litWidth': 653,
              'litHeight': 111,
            },
          ],
          'rtf_content':
              '<p>请同学们查阅安排：</p>'
              '<div class="editor-image">'
              '<img src="https://p.cldisk.com/star4/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa/origin.png?rw=653&rh=111">'
              '</div>'
              '<p>直播地址：<a href="https://zhibo.example.com/123">点击进入</a>，备用：https://backup.example.com/a。</p>',
        },
      };

      final detail = NoticeParser.parseNoticeDetail(payload);

      expect(detail.title, '课程考试安排');
      expect(detail.createrPic,
          'https://photo.chaoxing.com/p/10000001_120?flag=1&psize=120_120c&ext=jpg');
      expect(detail.createrPuid, 10000001);
      expect(detail.isRtf, isTrue);
      expect(detail.isRead, isTrue);
      expect(detail.images, hasLength(1));
      expect(detail.images.first.width, 653);
      expect(detail.images.first.height, 111);

      expect(detail.blocks, hasLength(3));
      expect(detail.blocks[0], isA<NoticeParagraphBlock>());
      expect((detail.blocks[0] as NoticeParagraphBlock).plainText, '请同学们查阅安排：');

      expect(detail.blocks[1], isA<NoticeImageBlock>());
      final imgBlock = detail.blocks[1] as NoticeImageBlock;
      expect(imgBlock.image.width, 653);
      expect(imgBlock.image.thumbnailUrl, isNotNull);

      expect(detail.blocks[2], isA<NoticeParagraphBlock>());
      final p2 = detail.blocks[2] as NoticeParagraphBlock;
      final links = p2.spans.where((s) => s.isLink).toList();
      expect(links, hasLength(2));
      expect(links[0].url, 'https://zhibo.example.com/123');
      expect(links[0].text, '点击进入');
      expect(links[1].url, 'https://backup.example.com/a');
    });

    test('parses attachment JSON string and deduplicates iframe placeholder',
        () {
      final attachmentItem = {
        'attachmentType': 18,
        'cid': 'cid-001',
        'att_clouddisk': {
          'name': '课程资料.pptx',
          'downPath':
              'https://d0.cldisk.com/download/bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
          'fileId': 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
          'fileSize': '44KB',
          'size': 45154,
          'suffix': 'pptx',
          'icon': 'https://noteyd.chaoxing.com/res/pc/images/richtext/ppt.png',
          'previewUrl': '',
        },
      };
      final encodedIframeName =
          Uri.encodeComponent(jsonEncode(attachmentItem));

      final payload = {
        'status': true,
        'msg': {
          'uuid': r'$CACF$00000000-0000-0000-0000-000000000002',
          'idCode': 'FAKEIDCODE0002',
          'title': '资料下载',
          'content': '请下载文档',
          'createrName': '李老师',
          'sendTime': '2025-12-25 20:30:23',
          'isRtf': 1,
          'attachment': jsonEncode([attachmentItem]),
          'rtf_content':
              '<p>请查看下方附件：</p>'
              '<div class="editor-iframe">'
              '<iframe src="insertCloud.html" name="$encodedIframeName"></iframe>'
              '</div>'
              '<p>完成后请确认。</p>',
        },
      };

      final detail = NoticeParser.parseNoticeDetail(payload);

      expect(detail.attachments, hasLength(1));
      expect(detail.attachments.first.name, '课程资料.pptx');
      expect(detail.attachments.first.suffix, 'pptx');
      expect(detail.attachments.first.fileSize, '44KB');
      expect(detail.attachments.first.size, 45154);

      expect(detail.blocks, hasLength(3));
      expect(detail.blocks[0], isA<NoticeParagraphBlock>());
      expect(detail.blocks[1], isA<NoticeAttachmentBlock>());
      expect(
        (detail.blocks[1] as NoticeAttachmentBlock).attachment.name,
        '课程资料.pptx',
      );
      expect(detail.blocks[2], isA<NoticeParagraphBlock>());
    });

    test('falls back to plain text paragraphs with auto-links when not RTF',
        () {
      final detail = NoticeParser.parseNoticeDetailFromMsg({
        'uuid': 'u-plain',
        'idCode': 'id-plain',
        'title': '纯文本通知',
        'content': '第一行\r第二行 https://example.com/info',
        'createrName': '教务处',
        'sendTime': '2026-12-01 09:00',
        'isRtf': 0,
      });

      expect(detail.isRtf, isFalse);
      expect(detail.blocks, hasLength(2));
      final p2 = detail.blocks[1] as NoticeParagraphBlock;
      expect(p2.spans.where((s) => s.isLink).single.url,
          'https://example.com/info');
    });

    test('appends imgs/attachments absent from rtf_content', () {
      final detail = NoticeParser.parseNoticeDetailFromMsg({
        'uuid': 'u-extra',
        'idCode': 'id-extra',
        'title': '附加资源',
        'content': '正文',
        'rtf_content': '<p>正文</p>',
        'isRtf': 1,
        'imgs': [
          {'imgUrl': 'https://p.cldisk.com/star4/cccccccccccccccccccccccccccccccc/origin.png'},
        ],
        'attachment': jsonEncode([
          {
            'attachmentType': 18,
            'cid': 'cid-extra',
            'att_clouddisk': {
              'name': '说明.pdf',
              'downPath': 'https://d0.cldisk.com/download/dddddddddddddddddddddddddddddddd',
              'fileId': 'dddddddddddddddddddddddddddddddd',
              'fileSize': '12KB',
              'size': 12288,
              'suffix': 'pdf',
            },
          },
        ]),
      });

      expect(detail.blocks, hasLength(3));
      expect(detail.blocks[0], isA<NoticeParagraphBlock>());
      expect(detail.blocks[1], isA<NoticeImageBlock>());
      expect(detail.blocks[2], isA<NoticeAttachmentBlock>());
    });

    test('MessageModel resolves createrPic directly or from createrPuid', () {
      final fromExplicit = MessageModel.fromChaoxingJson({
        'idCode': 'm1',
        'content': 'hello',
        'createrName': '王老师',
        'createrPic': 'https://photo.chaoxing.com/p/10000002_120?flag=1',
        'createrPuid': 10000002,
        'insertTime': 1766665823000,
      });
      expect(fromExplicit.createrPic,
          'https://photo.chaoxing.com/p/10000002_120?flag=1');
      expect(fromExplicit.createrPuid, 10000002);

      final fromPuid = MessageModel.fromChaoxingJson({
        'idCode': 'm2',
        'content': 'hello',
        'createrName': '赵老师',
        'createrId': 10000003,
        'insertTime': 1766665823000,
      });
      expect(fromPuid.createrPic,
          'https://photo.chaoxing.com/p/10000003_120?flag=1&psize=120_120c&ext=jpg');
      expect(fromPuid.createrPuid, 10000003);

      final roundTrip = MessageModel.fromJson(fromPuid.toJson());
      expect(roundTrip.createrPic, fromPuid.createrPic);
      expect(roundTrip.createrPuid, 10000003);
    });
  });
}
