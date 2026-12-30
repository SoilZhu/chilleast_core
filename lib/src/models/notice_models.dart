/// Chaoxing notice message model.
class MessageModel {
  const MessageModel({
    required this.idCode,
    required this.title,
    required this.content,
    required this.createrName,
    required this.sendTime,
    required this.isRead,
    required this.hasRedDot,
    required this.countAll,
    required this.countRead,
    this.uuid = '',
    this.createrPic,
    this.createrPuid,
  });

  final String idCode;
  final String title;
  final String content;
  final String createrName;
  final String sendTime;
  final bool isRead;
  final bool hasRedDot;
  final int countAll;
  final int countRead;
  final String uuid;

  /// Optional teacher avatar URL (`createrPic` or derived from `createrPuid`).
  final String? createrPic;

  /// Optional teacher Chaoxing puid (`createrPuid` / `createrId`).
  final int? createrPuid;

  /// Parses legacy fusion-portal JSON format.
  factory MessageModel.fromJson(Map<String, dynamic> json) {
    final createrPuid = _parseNullableInt(json['createrPuid'] ?? json['createrId']);
    return MessageModel(
      idCode: json['idCode']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      content: json['content']?.toString() ?? '',
      createrName: json['createrName']?.toString() ?? '',
      sendTime: json['sendTime']?.toString() ?? '',
      isRead: json['isRead'] == '1' || json['isRead'] == true,
      hasRedDot: json['redDot'] == '0',
      countAll: _parseInt(json['countAll']),
      countRead: _parseInt(json['countRead']),
      uuid: json['uuid']?.toString() ?? '',
      createrPic: _resolveAvatarUrl(json['createrPic'], createrPuid),
      createrPuid: createrPuid,
    );
  }

  /// Parses Chaoxing notice API JSON format.
  factory MessageModel.fromChaoxingJson(Map<String, dynamic> json) {
    final insertTime = _parseInt(json['insertTime']);
    final dateTime = insertTime > 0
        ? DateTime.fromMillisecondsSinceEpoch(insertTime)
        : DateTime.now();
    final sendTimeStr =
        '${dateTime.year}-${_twoDigits(dateTime.month)}-${_twoDigits(dateTime.day)} '
        '${_twoDigits(dateTime.hour)}:${_twoDigits(dateTime.minute)}';

    final isReadValue = _parseInt(json['isread']);
    final countAll = _parseInt(json['count_all']);
    final countRead = _parseInt(json['count_read']);
    final createrPuid =
        _parseNullableInt(json['createrPuid'] ?? json['createrId']);

    return MessageModel(
      idCode: json['idCode']?.toString() ?? '',
      title: _extractTitle(json),
      content: json['content']?.toString() ?? '',
      createrName: json['createrName']?.toString() ?? '',
      sendTime: sendTimeStr,
      isRead: isReadValue == 1,
      hasRedDot: isReadValue == 0,
      countAll: countAll,
      countRead: countRead,
      uuid: json['uuid']?.toString() ?? '',
      createrPic: _resolveAvatarUrl(json['createrPic'], createrPuid),
      createrPuid: createrPuid,
    );
  }

  static String? _resolveAvatarUrl(dynamic rawPic, int? puid) {
    final explicit = _nonEmptyString(rawPic);
    if (explicit != null) return explicit;
    if (puid != null && puid > 0) {
      return 'https://photo.chaoxing.com/p/${puid}_120?flag=1&psize=120_120c&ext=jpg';
    }
    return null;
  }

  static String _extractTitle(Map<String, dynamic> json) {
    final attachment = json['attachment']?.toString();
    if (attachment != null && attachment.isNotEmpty) {
      final titleRegex = RegExp(r'"title"\s*:\s*"([^"]+)"');
      final match = titleRegex.firstMatch(attachment);
      if (match != null && match.group(1) != null) {
        return match.group(1)!;
      }
    }

    final content = json['content']?.toString() ?? '';
    if (content.isNotEmpty) {
      final lines = content.split(RegExp(r'\r?\n'));
      if (lines.isNotEmpty && lines[0].isNotEmpty) {
        final firstLine = lines[0];
        return firstLine.length > 50
            ? '${firstLine.substring(0, 50)}...'
            : firstLine;
      }
    }

    return '无标题';
  }

  static int _parseInt(dynamic value) {
    if (value == null) return 0;
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }

  static String _twoDigits(int n) => n.toString().padLeft(2, '0');

  Map<String, dynamic> toJson() => {
        'idCode': idCode,
        'title': title,
        'content': content,
        'createrName': createrName,
        'sendTime': sendTime,
        'isRead': isRead ? '1' : '0',
        'redDot': hasRedDot ? '0' : '1',
        'countAll': countAll,
        'countRead': countRead,
        if (uuid.isNotEmpty) 'uuid': uuid,
        if (createrPic != null) 'createrPic': createrPic,
        if (createrPuid != null) 'createrPuid': createrPuid,
      };

  @override
  String toString() =>
      'MessageModel(title: $title, sender: $createrName, time: $sendTime, read: $isRead)';
}

/// Paginated notice list response.
class NoticeResult {
  const NoticeResult({
    required this.messages,
    this.nextLastValue,
    this.hasMore = true,
  });

  final List<MessageModel> messages;
  final String? nextLastValue;
  final bool hasMore;
}

/// Image metadata attached to a Chaoxing notice detail.
class NoticeImage {
  const NoticeImage({
    required this.url,
    this.thumbnailUrl,
    this.width,
    this.height,
    this.litWidth,
    this.litHeight,
  });

  /// Full-size image URL (`imgUrl` or inline `<img src>`).
  final String url;

  /// Thumbnail URL (`litimg`), when provided by upstream.
  final String? thumbnailUrl;

  final int? width;
  final int? height;
  final int? litWidth;
  final int? litHeight;

  factory NoticeImage.fromJson(Map<String, dynamic> json) {
    return NoticeImage(
      url: (json['imgUrl'] ?? json['url'] ?? '').toString(),
      thumbnailUrl: _nonEmptyString(json['litimg'] ?? json['thumbnailUrl']),
      width: _parseNullableInt(json['width']),
      height: _parseNullableInt(json['height']),
      litWidth: _parseNullableInt(json['litWidth']),
      litHeight: _parseNullableInt(json['litHeight']),
    );
  }

  Map<String, dynamic> toJson() => {
        'imgUrl': url,
        if (thumbnailUrl != null) 'litimg': thumbnailUrl,
        if (width != null) 'width': width,
        if (height != null) 'height': height,
        if (litWidth != null) 'litWidth': litWidth,
        if (litHeight != null) 'litHeight': litHeight,
      };
}

/// Cloud-disk attachment metadata from a Chaoxing notice detail.
class NoticeAttachment {
  const NoticeAttachment({
    required this.name,
    required this.downPath,
    this.cid,
    this.attachmentType,
    this.fileId = '',
    this.fileSize = '',
    this.size = 0,
    this.suffix = '',
    this.icon,
    this.previewUrl,
  });

  final String name;
  final String downPath;
  final String? cid;
  final int? attachmentType;
  final String fileId;
  final String fileSize;
  final int size;
  final String suffix;
  final String? icon;
  final String? previewUrl;

  factory NoticeAttachment.fromClouddiskJson(
    Map<String, dynamic> attClouddisk, {
    String? cid,
    int? attachmentType,
  }) {
    final name = attClouddisk['name']?.toString() ?? '';
    final suffix = (attClouddisk['suffix']?.toString() ?? '').toLowerCase();
    final downPath = attClouddisk['downPath']?.toString() ?? '';
    final fileSize = attClouddisk['fileSize']?.toString() ?? '';
    return NoticeAttachment(
      name: name,
      downPath: downPath,
      cid: _nonEmptyString(cid),
      attachmentType: attachmentType,
      fileId: attClouddisk['fileId']?.toString() ?? '',
      fileSize: fileSize,
      size: MessageModel._parseInt(attClouddisk['size']),
      suffix: suffix,
      icon: _nonEmptyString(attClouddisk['icon']),
      previewUrl: _nonEmptyString(attClouddisk['previewUrl']),
    );
  }

  factory NoticeAttachment.fromJson(Map<String, dynamic> json) {
    final nested = json['att_clouddisk'];
    if (nested is Map) {
      return NoticeAttachment.fromClouddiskJson(
        nested.cast<String, dynamic>(),
        cid: json['cid']?.toString(),
        attachmentType: _parseNullableInt(json['attachmentType']),
      );
    }
    return NoticeAttachment(
      name: json['name']?.toString() ?? '',
      downPath: json['downPath']?.toString() ?? '',
      cid: _nonEmptyString(json['cid']),
      attachmentType: _parseNullableInt(json['attachmentType']),
      fileId: json['fileId']?.toString() ?? '',
      fileSize: json['fileSize']?.toString() ?? '',
      size: MessageModel._parseInt(json['size']),
      suffix: (json['suffix']?.toString() ?? '').toLowerCase(),
      icon: _nonEmptyString(json['icon']),
      previewUrl: _nonEmptyString(json['previewUrl']),
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'downPath': downPath,
        if (cid != null) 'cid': cid,
        if (attachmentType != null) 'attachmentType': attachmentType,
        'fileId': fileId,
        'fileSize': fileSize,
        'size': size,
        'suffix': suffix,
        if (icon != null) 'icon': icon,
        if (previewUrl != null) 'previewUrl': previewUrl,
      };
}

/// Inline text span inside a [NoticeParagraphBlock].
class NoticeTextSpan {
  const NoticeTextSpan({
    required this.text,
    this.url,
  });

  final String text;

  /// Non-null when this span represents a clickable hyperlink.
  final String? url;

  bool get isLink => url != null && url!.isNotEmpty;
}

/// Ordered content block extracted from notice `rtf_content` or plain text.
sealed class NoticeContentBlock {
  const NoticeContentBlock();
}

/// Paragraph block containing text and inline links.
final class NoticeParagraphBlock extends NoticeContentBlock {
  const NoticeParagraphBlock({required this.spans});

  final List<NoticeTextSpan> spans;

  String get plainText => spans.map((s) => s.text).join();
}

/// Inline image block positioned according to `rtf_content`.
final class NoticeImageBlock extends NoticeContentBlock {
  const NoticeImageBlock({required this.image});

  final NoticeImage image;
}

/// Inline attachment card positioned according to `rtf_content`.
final class NoticeAttachmentBlock extends NoticeContentBlock {
  const NoticeAttachmentBlock({required this.attachment});

  final NoticeAttachment attachment;
}

/// Structured detail model for a Chaoxing notice.
class NoticeDetail {
  const NoticeDetail({
    required this.uuid,
    required this.idCode,
    required this.title,
    required this.content,
    required this.createrName,
    required this.sendTime,
    this.rtfContent = '',
    this.isRtf = false,
    this.createrPic,
    this.createrPuid,
    this.ftime = '',
    this.isRead = false,
    this.countAll = 0,
    this.countRead = 0,
    this.images = const [],
    this.attachments = const [],
    this.blocks = const [],
    this.raw = const {},
  });

  final String uuid;
  final String idCode;
  final String title;
  final String content;
  final String rtfContent;
  final bool isRtf;
  final String createrName;

  /// Optional teacher avatar URL (`msg.createrPic`).
  final String? createrPic;

  /// Optional teacher Chaoxing puid (`msg.createrPuid`).
  final int? createrPuid;

  final String sendTime;
  final String ftime;
  final bool isRead;
  final int countAll;
  final int countRead;
  final List<NoticeImage> images;
  final List<NoticeAttachment> attachments;
  final List<NoticeContentBlock> blocks;
  final Map<String, dynamic> raw;
}

int? _parseNullableInt(dynamic value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

String? _nonEmptyString(dynamic value) {
  final str = value?.toString().trim();
  if (str == null || str.isEmpty) return null;
  return str;
}
