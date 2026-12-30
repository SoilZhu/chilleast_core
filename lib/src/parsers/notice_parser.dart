import 'dart:convert';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import '../contracts/campus_exception.dart';
import '../models/notice_models.dart';

/// Pure-Dart parser for Chaoxing notice API JSON payloads.
class NoticeParser {
  NoticeParser._();

  static final RegExp _urlPattern = RegExp(
    r'https?://[^\s<>"\u3000\u3002\uff0c\uff1b\uff1a\uff09\u3011\u300b\)\]]+',
    caseSensitive: false,
  );

  static final RegExp _star4HashPattern = RegExp(
    r'/star\d+/([0-9a-fA-F]{16,})/',
  );

  /// Parses `/pc/notice/getNoticeList` JSON response into [NoticeResult].
  static NoticeResult parseNoticeListJson(Map<String, dynamic> data) {
    final notices = data['notices'];
    if (notices is! Map) {
      final errorMsg = data['errorMsg']?.toString();
      if (errorMsg != null && errorMsg.isNotEmpty) {
        throw NetworkFailureException('API 返回错误: $errorMsg');
      }
      return const NoticeResult(messages: [], hasMore: false);
    }

    final noticesMap = notices.cast<String, dynamic>();
    final list = noticesMap['list'] as List<dynamic>?;
    if (list == null || list.isEmpty) {
      return const NoticeResult(messages: [], hasMore: false);
    }

    final nextLastValue = noticesMap['lastGetId']?.toString();
    final messages = list
        .whereType<Map>()
        .map((item) =>
            MessageModel.fromChaoxingJson(item.cast<String, dynamic>()))
        .toList();

    return NoticeResult(
      messages: messages,
      nextLastValue: nextLastValue,
      hasMore: nextLastValue != null && nextLastValue.isNotEmpty,
    );
  }

  /// Parses `/pc/notice/{uuid}/getNoticeDetail` JSON response.
  static Map<String, dynamic> parseNoticeDetailJson(Map<String, dynamic> data) {
    if (data['status'] != true) {
      throw const NetworkFailureException('API 返回详情加载失败');
    }
    final msg = data['msg'];
    if (msg is! Map) {
      throw const UpstreamChangedException('详情数据为空');
    }
    return msg.cast<String, dynamic>();
  }

  /// Parses `/pc/notice/{uuid}/getNoticeDetail` JSON response into [NoticeDetail].
  static NoticeDetail parseNoticeDetail(Map<String, dynamic> data) {
    final msg = parseNoticeDetailJson(data);
    return parseNoticeDetailFromMsg(msg);
  }

  /// Parses the `msg` object of a Chaoxing notice detail payload into [NoticeDetail].
  static NoticeDetail parseNoticeDetailFromMsg(Map<String, dynamic> msg) {
    final images = _parseImages(msg['imgs']);
    final attachments = _parseAttachments(msg['attachment']);
    final rtfContent = msg['rtf_content']?.toString() ?? '';
    final content = msg['content']?.toString() ?? '';
    final isRtf = msg['isRtf'] == 1 ||
        msg['isRtf'] == '1' ||
        msg['isRtf'] == true ||
        rtfContent.trim().isNotEmpty;

    final usedImageKeys = <String>{};
    final usedAttachmentKeys = <String>{};

    final blocks = <NoticeContentBlock>[];
    if (isRtf && rtfContent.trim().isNotEmpty) {
      final fragment = html_parser.parseFragment(rtfContent);
      _collectBlocks(
        fragment.nodes,
        blocks: blocks,
        images: images,
        attachments: attachments,
        usedImageKeys: usedImageKeys,
        usedAttachmentKeys: usedAttachmentKeys,
      );
    } else if (content.trim().isNotEmpty) {
      _appendPlainTextParagraphs(content, blocks);
    }

    // Ensure no image from `msg.imgs` is dropped if absent in `rtf_content`.
    for (final img in images) {
      final key = _imageKey(img.url);
      if (!usedImageKeys.contains(key)) {
        usedImageKeys.add(key);
        blocks.add(NoticeImageBlock(image: img));
      }
    }

    // Ensure no attachment from `msg.attachment` is dropped if absent in `rtf_content`.
    for (final att in attachments) {
      final key = _attachmentKey(att);
      if (!usedAttachmentKeys.contains(key)) {
        usedAttachmentKeys.add(key);
        blocks.add(NoticeAttachmentBlock(attachment: att));
      }
    }

    final mergedImages = <NoticeImage>[...images];
    for (final block in blocks) {
      if (block is NoticeImageBlock) {
        final key = _imageKey(block.image.url);
        final exists = mergedImages.any((img) => _imageKey(img.url) == key);
        if (!exists) mergedImages.add(block.image);
      }
    }

    final mergedAttachments = <NoticeAttachment>[...attachments];
    for (final block in blocks) {
      if (block is NoticeAttachmentBlock) {
        final key = _attachmentKey(block.attachment);
        final exists =
            mergedAttachments.any((att) => _attachmentKey(att) == key);
        if (!exists) mergedAttachments.add(block.attachment);
      }
    }

    final createrPicRaw = msg['createrPic']?.toString().trim();
    final createrPuidRaw = msg['createrPuid'] ?? msg['createrId'];
    final createrPuid = createrPuidRaw is int
        ? createrPuidRaw
        : int.tryParse(createrPuidRaw?.toString() ?? '');

    return NoticeDetail(
      uuid: msg['uuid']?.toString() ?? '',
      idCode: msg['idCode']?.toString() ?? '',
      title: msg['title']?.toString() ?? '',
      content: content,
      rtfContent: rtfContent,
      isRtf: isRtf,
      createrName: msg['createrName']?.toString() ?? '',
      createrPic: (createrPicRaw != null && createrPicRaw.isNotEmpty)
          ? createrPicRaw
          : null,
      createrPuid: createrPuid,
      sendTime: msg['sendTime']?.toString() ?? '',
      ftime: msg['ftime']?.toString() ?? '',
      isRead: msg['isread'] == 1 || msg['isread'] == '1' || msg['isread'] == true,
      countAll: _parseInt(msg['count_all']),
      countRead: _parseInt(msg['count_read']),
      images: mergedImages,
      attachments: mergedAttachments,
      blocks: blocks,
      raw: Map<String, dynamic>.unmodifiable(msg),
    );
  }

  static List<NoticeImage> _parseImages(dynamic raw) {
    if (raw is! List) return const [];
    final result = <NoticeImage>[];
    for (final item in raw) {
      if (item is Map) {
        final img = NoticeImage.fromJson(item.cast<String, dynamic>());
        if (img.url.isNotEmpty) {
          result.add(img);
        }
      } else if (item is String && item.trim().isNotEmpty) {
        result.add(NoticeImage(url: item.trim()));
      }
    }
    return result;
  }

  static List<NoticeAttachment> _parseAttachments(dynamic raw) {
    if (raw == null) return const [];
    dynamic decoded = raw;
    if (raw is String) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) return const [];
      try {
        decoded = jsonDecode(trimmed);
      } catch (_) {
        return const [];
      }
    }
    if (decoded is Map) {
      decoded = [decoded];
    }
    if (decoded is! List) return const [];

    final result = <NoticeAttachment>[];
    for (final item in decoded) {
      if (item is Map) {
        final att = NoticeAttachment.fromJson(item.cast<String, dynamic>());
        if (att.name.isNotEmpty || att.downPath.isNotEmpty) {
          result.add(att);
        }
      }
    }
    return result;
  }

  static void _collectBlocks(
    List<dom.Node> nodes, {
    required List<NoticeContentBlock> blocks,
    required List<NoticeImage> images,
    required List<NoticeAttachment> attachments,
    required Set<String> usedImageKeys,
    required Set<String> usedAttachmentKeys,
  }) {
    final inlineSpans = <NoticeTextSpan>[];

    void flushInline() {
      if (inlineSpans.isEmpty) return;
      final normalized = _normalizeSpans(inlineSpans);
      inlineSpans.clear();
      if (normalized.isNotEmpty) {
        blocks.add(NoticeParagraphBlock(spans: normalized));
      }
    }

    for (final node in nodes) {
      if (node is dom.Text) {
        _appendTextWithAutoLinks(node.text, inlineSpans);
      } else if (node is dom.Element) {
        final tag = node.localName?.toLowerCase() ?? '';
        if (tag == 'img') {
          flushInline();
          final src = _extractImageSrc(node);
          if (src != null) {
            final img = _matchOrCreateImage(src, images);
            final key = _imageKey(img.url);
            if (!usedImageKeys.contains(key)) {
              usedImageKeys.add(key);
              blocks.add(NoticeImageBlock(image: img));
            }
          }
        } else if (tag == 'iframe') {
          flushInline();
          final att = _parseIframeAttachment(node, attachments);
          if (att != null) {
            final key = _attachmentKey(att);
            if (!usedAttachmentKeys.contains(key)) {
              usedAttachmentKeys.add(key);
              blocks.add(NoticeAttachmentBlock(attachment: att));
            }
          }
        } else if (tag == 'br') {
          inlineSpans.add(const NoticeTextSpan(text: '\n'));
        } else if (tag == 'a') {
          final href = _sanitizeHttpUrl(node.attributes['href']);
          final label = node.text;
          if (href != null) {
            final display = label.trim().isEmpty ? href : label;
            inlineSpans.add(NoticeTextSpan(text: display, url: href));
          } else {
            _appendTextWithAutoLinks(label, inlineSpans);
          }
        } else if (_isBlockTag(tag)) {
          flushInline();
          if (tag == 'li') {
            final innerBlocks = <NoticeContentBlock>[];
            _collectBlocks(
              node.nodes,
              blocks: innerBlocks,
              images: images,
              attachments: attachments,
              usedImageKeys: usedImageKeys,
              usedAttachmentKeys: usedAttachmentKeys,
            );
            if (innerBlocks.isNotEmpty &&
                innerBlocks.first is NoticeParagraphBlock) {
              final first = innerBlocks.first as NoticeParagraphBlock;
              blocks.add(NoticeParagraphBlock(spans: [
                const NoticeTextSpan(text: '• '),
                ...first.spans,
              ]));
              blocks.addAll(innerBlocks.skip(1));
            } else {
              blocks.addAll(innerBlocks);
            }
          } else {
            _collectBlocks(
              node.nodes,
              blocks: blocks,
              images: images,
              attachments: attachments,
              usedImageKeys: usedImageKeys,
              usedAttachmentKeys: usedAttachmentKeys,
            );
          }
        } else {
          // Inline wrapper (span, strong, em, font, etc.)
          final innerBlocks = <NoticeContentBlock>[];
          _collectBlocks(
            node.nodes,
            blocks: innerBlocks,
            images: images,
            attachments: attachments,
            usedImageKeys: usedImageKeys,
            usedAttachmentKeys: usedAttachmentKeys,
          );
          if (innerBlocks.length == 1 &&
              innerBlocks.first is NoticeParagraphBlock) {
            inlineSpans
                .addAll((innerBlocks.first as NoticeParagraphBlock).spans);
          } else if (innerBlocks.isNotEmpty) {
            flushInline();
            blocks.addAll(innerBlocks);
          }
        }
      }
    }

    flushInline();
  }

  static bool _isBlockTag(String tag) {
    return const {
      'p',
      'div',
      'section',
      'article',
      'header',
      'footer',
      'blockquote',
      'ul',
      'ol',
      'li',
      'h1',
      'h2',
      'h3',
      'h4',
      'h5',
      'h6',
      'table',
      'tr',
      'hr',
    }.contains(tag);
  }

  static void _appendPlainTextParagraphs(
    String rawText,
    List<NoticeContentBlock> blocks,
  ) {
    final normalized = rawText.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    for (final line in normalized.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      final spans = <NoticeTextSpan>[];
      _appendTextWithAutoLinks(trimmed, spans);
      final cleaned = _normalizeSpans(spans);
      if (cleaned.isNotEmpty) {
        blocks.add(NoticeParagraphBlock(spans: cleaned));
      }
    }
  }

  static void _appendTextWithAutoLinks(
    String text,
    List<NoticeTextSpan> target,
  ) {
    if (text.isEmpty) return;
    var cursor = 0;
    for (final match in _urlPattern.allMatches(text)) {
      if (match.start > cursor) {
        target.add(NoticeTextSpan(text: text.substring(cursor, match.start)));
      }
      final url = _trimTrailingPunctuation(match.group(0)!);
      final rawMatch = match.group(0)!;
      target.add(NoticeTextSpan(text: url, url: url));
      if (url.length < rawMatch.length) {
        target.add(NoticeTextSpan(text: rawMatch.substring(url.length)));
      }
      cursor = match.end;
    }
    if (cursor < text.length) {
      target.add(NoticeTextSpan(text: text.substring(cursor)));
    }
  }

  static String _trimTrailingPunctuation(String url) {
    var result = url;
    while (result.isNotEmpty &&
        RegExp(r'[.,;:!?)]').hasMatch(result[result.length - 1])) {
      result = result.substring(0, result.length - 1);
    }
    return result;
  }

  static List<NoticeTextSpan> _normalizeSpans(List<NoticeTextSpan> rawSpans) {
    if (rawSpans.isEmpty) return const [];
    final merged = <NoticeTextSpan>[];
    for (final span in rawSpans) {
      if (span.text.isEmpty) continue;
      if (merged.isNotEmpty && !span.isLink && !merged.last.isLink) {
        merged[merged.length - 1] =
            NoticeTextSpan(text: merged.last.text + span.text);
      } else {
        merged.add(span);
      }
    }
    // Trim leading/trailing whitespace-only text.
    while (merged.isNotEmpty &&
        !merged.first.isLink &&
        merged.first.text.trim().isEmpty) {
      merged.removeAt(0);
    }
    while (merged.isNotEmpty &&
        !merged.last.isLink &&
        merged.last.text.trim().isEmpty) {
      merged.removeLast();
    }
    if (merged.isEmpty) return const [];
    if (!merged.first.isLink) {
      merged[0] = NoticeTextSpan(text: merged.first.text.trimLeft());
    }
    if (!merged.last.isLink) {
      merged[merged.length - 1] =
          NoticeTextSpan(text: merged.last.text.trimRight());
    }
    return merged.where((s) => s.text.isNotEmpty).toList();
  }

  static String? _extractImageSrc(dom.Element img) {
    for (final attr in const ['src', 'data-src', 'data-original']) {
      final candidate = img.attributes[attr]?.trim();
      if (candidate != null && candidate.isNotEmpty) {
        if (candidate.startsWith('//')) return 'https:$candidate';
        return candidate;
      }
    }
    return null;
  }

  static NoticeImage _matchOrCreateImage(String src, List<NoticeImage> images) {
    final key = _imageKey(src);
    for (final img in images) {
      if (_imageKey(img.url) == key) {
        return img;
      }
    }
    return NoticeImage(url: src);
  }

  static NoticeAttachment? _parseIframeAttachment(
    dom.Element iframe,
    List<NoticeAttachment> attachments,
  ) {
    final nameAttr = iframe.attributes['name']?.trim();
    if (nameAttr == null || nameAttr.isEmpty) return null;
    try {
      final decodedStr = Uri.decodeComponent(nameAttr);
      final decodedJson = jsonDecode(decodedStr);
      if (decodedJson is! Map) return null;
      final parsed =
          NoticeAttachment.fromJson(decodedJson.cast<String, dynamic>());
      if (parsed.name.isEmpty && parsed.downPath.isEmpty) return null;
      final key = _attachmentKey(parsed);
      for (final existing in attachments) {
        if (_attachmentKey(existing) == key) {
          return existing;
        }
      }
      return parsed;
    } catch (_) {
      return null;
    }
  }

  static String _imageKey(String url) {
    final match = _star4HashPattern.firstMatch(url);
    if (match != null) return 'star:${match.group(1)!.toLowerCase()}';
    final uri = Uri.tryParse(url);
    if (uri != null && uri.host.isNotEmpty) {
      return '${uri.host.toLowerCase()}${uri.path}';
    }
    return url;
  }

  static String _attachmentKey(NoticeAttachment att) {
    if (att.fileId.isNotEmpty) return 'file:${att.fileId}';
    if (att.cid != null && att.cid!.isNotEmpty) return 'cid:${att.cid}';
    if (att.downPath.isNotEmpty) return 'url:${att.downPath}';
    return 'name:${att.name}';
  }

  static String? _sanitizeHttpUrl(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final normalized = trimmed.startsWith('//') ? 'https:$trimmed' : trimmed;
    final uri = Uri.tryParse(normalized);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return null;
    }
    return normalized;
  }

  static int _parseInt(dynamic value) {
    if (value == null) return 0;
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }
}
