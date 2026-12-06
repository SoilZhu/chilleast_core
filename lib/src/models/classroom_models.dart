/// Empty classroom query result item from YDJWXT.
class ClassroomModel {
  const ClassroomModel({
    required this.jsmc,
    required this.zws,
    this.classroomId = '',
    this.classroomNumber = '',
    this.campusName = '',
    this.buildingName = '',
    this.idleTime = '',
    this.date = '',
    this.sfzy = '',
  });

  /// Classroom display name (`classroomname` or legacy `JSMC`).
  final String jsmc;

  /// Seat count (`seatnumber` or legacy `ZWS`).
  final String zws;

  final String classroomId;
  final String classroomNumber;
  final String campusName;
  final String buildingName;
  final String idleTime;
  final String date;
  final String sfzy;

  factory ClassroomModel.fromJson(
    Map<String, dynamic> json, {
    String buildingName = '',
  }) {
    return ClassroomModel(
      jsmc: json['classroomname']?.toString() ??
          json['JSMC']?.toString() ??
          '',
      zws: json['seatnumber']?.toString() ??
          json['ZWS']?.toString() ??
          '0',
      classroomId: json['classroomId']?.toString() ?? '',
      classroomNumber: json['classroomnumber']?.toString() ?? '',
      campusName: json['xqmc']?.toString() ?? '',
      buildingName: buildingName,
      idleTime: json['idletime']?.toString() ?? '',
      date: json['time']?.toString() ?? '',
      sfzy: json['sfzy']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'classroomId': classroomId,
        'classroomnumber': classroomNumber,
        'classroomname': jsmc,
        'seatnumber': zws,
        'xqmc': campusName,
        'teachingBuildingName': buildingName,
        'idletime': idleTime,
        'time': date,
        'sfzy': sfzy,
        'JSMC': jsmc,
        'ZWS': zws,
      };
}

/// Campus option returned by `/njwhd/campusList`.
class ClassroomCampus {
  const ClassroomCampus({
    required this.campusId,
    required this.campusName,
  });

  final String campusId;
  final String campusName;

  factory ClassroomCampus.fromJson(Map<String, dynamic> json) {
    return ClassroomCampus(
      campusId: json['campusId']?.toString() ?? '',
      campusName: json['campusName']?.toString() ?? '',
    );
  }
}

/// Teaching building option returned by `/njwhd/tchBuildingList`.
class ClassroomBuilding {
  const ClassroomBuilding({
    required this.buildingId,
    required this.buildingName,
  });

  final String buildingId;
  final String buildingName;

  factory ClassroomBuilding.fromJson(Map<String, dynamic> json) {
    return ClassroomBuilding(
      buildingId: json['buildingId']?.toString() ?? '',
      buildingName: json['buildingName']?.toString() ?? '',
    );
  }
}

/// Class period node returned by `/njwhd/nodeLIst`.
class ClassroomNode {
  const ClassroomNode({
    required this.nodeId,
    required this.nodeName,
  });

  final String nodeId;
  final String nodeName;

  factory ClassroomNode.fromJson(Map<String, dynamic> json) {
    return ClassroomNode(
      nodeId: json['nodeId']?.toString() ?? '',
      nodeName: json['nodeName']?.toString() ?? '',
    );
  }
}

/// Classroom type dictionary item returned by `/njwhd/getzzdzdb?table=zzdjslx`.
class ClassroomTypeOption {
  const ClassroomTypeOption({
    required this.code,
    required this.name,
  });

  final String code;
  final String name;

  factory ClassroomTypeOption.fromJson(Map<String, dynamic> json) {
    return ClassroomTypeOption(
      code: json['dm']?.toString() ?? '',
      name: json['dmmc']?.toString() ?? '',
    );
  }
}

/// Teaching calendar date range returned by `/njwhd/getGgjxzlDate`.
class ClassroomDateRange {
  const ClassroomDateRange({
    required this.startDate,
    required this.endDate,
  });

  final DateTime startDate;
  final DateTime endDate;

  static DateTime? tryParseDate(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final parts = trimmed.split(RegExp(r'[-,/]'));
    if (parts.length != 3) return null;
    final year = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    final day = int.tryParse(parts[2]);
    if (year == null || month == null || day == null) return null;
    return DateTime(year, month, day);
  }

  factory ClassroomDateRange.fromJson(Map<String, dynamic> json) {
    final start = tryParseDate(json['startDate']?.toString());
    final end = tryParseDate(json['endDate']?.toString());
    if (start == null || end == null) {
      throw const FormatException('Invalid teaching calendar date range');
    }
    return ClassroomDateRange(startDate: start, endDate: end);
  }
}

/// Available filter options fetched from YDJWXT empty-classroom endpoints.
class ClassroomInquiryOptions {
  const ClassroomInquiryOptions({
    required this.campuses,
    required this.buildings,
    required this.nodes,
    required this.roomTypes,
    this.dateRange,
  });

  final List<ClassroomCampus> campuses;
  final List<ClassroomBuilding> buildings;
  final List<ClassroomNode> nodes;
  final List<ClassroomTypeOption> roomTypes;
  final ClassroomDateRange? dateRange;
}
