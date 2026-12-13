/// Homework completion status.
enum HomeworkStatus {
  pending,
  completed,
  archived,
}

/// Chaoxing homework item model.
class HomeworkModel {
  const HomeworkModel({
    required this.id,
    required this.courseName,
    required this.title,
    this.endTime,
    required this.status,
    required this.studentId,
    this.rawTimeStr = '',
    this.dataUrl = '',
    this.isManual = false,
    this.createdAt,
    this.remarks = '',
  });

  final String id;
  final String courseName;
  final String title;
  final DateTime? endTime;
  final HomeworkStatus status;
  final String studentId;
  final String rawTimeStr;
  final String dataUrl;
  final bool isManual;
  final DateTime? createdAt;
  final String remarks;

  Map<String, dynamic> toJson() => {
        'id': id,
        'courseName': courseName,
        'title': title,
        'endTime': endTime?.toIso8601String(),
        'status': status.index,
        'studentId': studentId,
        'rawTimeStr': rawTimeStr,
        'dataUrl': dataUrl,
        'isManual': isManual,
        'createdAt': createdAt?.toIso8601String(),
        'remarks': remarks,
      };

  factory HomeworkModel.fromJson(Map<String, dynamic> json) {
    final rawStatus = json['status'];
    final HomeworkStatus status;
    if (rawStatus is String) {
      status = switch (rawStatus.trim().toLowerCase()) {
        'completed' => HomeworkStatus.completed,
        'archived' => HomeworkStatus.archived,
        'pending' => HomeworkStatus.pending,
        _ => HomeworkStatus.values[
            (int.tryParse(rawStatus) ?? 0).clamp(0, HomeworkStatus.values.length - 1)
          ],
      };
    } else {
      final statusIdx = rawStatus is int ? rawStatus : 0;
      final safeIdx =
          statusIdx >= 0 && statusIdx < HomeworkStatus.values.length ? statusIdx : 0;
      status = HomeworkStatus.values[safeIdx];
    }

    return HomeworkModel(
      id: json['id']?.toString() ?? '',
      courseName: json['courseName']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      endTime: json['endTime'] != null
          ? DateTime.tryParse(json['endTime'].toString())
          : null,
      status: status,
      studentId: json['studentId']?.toString() ?? '',
      rawTimeStr: json['rawTimeStr']?.toString() ?? '',
      dataUrl: json['dataUrl']?.toString() ?? '',
      isManual: json['isManual'] == true,
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'].toString())
          : null,
      remarks: json['remarks']?.toString() ?? '',
    );
  }

  HomeworkModel copyWith({
    String? id,
    String? courseName,
    String? title,
    DateTime? endTime,
    HomeworkStatus? status,
    String? studentId,
    String? rawTimeStr,
    String? dataUrl,
    bool? isManual,
    DateTime? createdAt,
    String? remarks,
  }) {
    return HomeworkModel(
      id: id ?? this.id,
      courseName: courseName ?? this.courseName,
      title: title ?? this.title,
      endTime: endTime ?? this.endTime,
      status: status ?? this.status,
      studentId: studentId ?? this.studentId,
      rawTimeStr: rawTimeStr ?? this.rawTimeStr,
      dataUrl: dataUrl ?? this.dataUrl,
      isManual: isManual ?? this.isManual,
      createdAt: createdAt ?? this.createdAt,
      remarks: remarks ?? this.remarks,
    );
  }
}
