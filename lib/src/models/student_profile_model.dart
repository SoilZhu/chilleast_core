import 'package:meta/meta.dart';

/// Basic student profile fetched from YDJWXT (`/njwhd/student/my`).
///
/// Only non-sensitive academic/identity fields are exposed. Sensitive upstream
/// fields (such as ID card number, phone number, candidate number, ethnicity,
/// and political status) are intentionally omitted.
@immutable
class StudentProfile {
  const StudentProfile({
    required this.studentId,
    required this.name,
    required this.gender,
    required this.dateBirth,
    required this.className,
    required this.majorName,
    required this.academy,
    required this.trainingLevel,
    required this.inGrade,
  });

  /// 学号 (`studentID`).
  final String studentId;

  /// 姓名 (`name`).
  final String name;

  /// 性别 (`gender`).
  final String gender;

  /// 出生日期 (`dateBirth`).
  final String dateBirth;

  /// 班级 (`className`).
  final String className;

  /// 专业 (`majorName`).
  final String majorName;

  /// 学院 (`academy`).
  final String academy;

  /// 学历层次 (`trainingLevel`, e.g. `本科`).
  final String trainingLevel;

  /// 年级 (`inGrade`, e.g. `2024`).
  final String inGrade;

  factory StudentProfile.fromJson(Map<String, dynamic> json) {
    return StudentProfile(
      studentId: json['studentId']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      gender: json['gender']?.toString() ?? '',
      dateBirth: json['dateBirth']?.toString() ?? '',
      className: json['className']?.toString() ?? '',
      majorName: json['majorName']?.toString() ?? '',
      academy: json['academy']?.toString() ?? '',
      trainingLevel: json['trainingLevel']?.toString() ?? '',
      inGrade: json['inGrade']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'studentId': studentId,
        'name': name,
        'gender': gender,
        'dateBirth': dateBirth,
        'className': className,
        'majorName': majorName,
        'academy': academy,
        'trainingLevel': trainingLevel,
        'inGrade': inGrade,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StudentProfile &&
          runtimeType == other.runtimeType &&
          studentId == other.studentId &&
          name == other.name &&
          gender == other.gender &&
          dateBirth == other.dateBirth &&
          className == other.className &&
          majorName == other.majorName &&
          academy == other.academy &&
          trainingLevel == other.trainingLevel &&
          inGrade == other.inGrade;

  @override
  int get hashCode => Object.hash(
        studentId,
        name,
        gender,
        dateBirth,
        className,
        majorName,
        academy,
        trainingLevel,
        inGrade,
      );

  @override
  String toString() =>
      'StudentProfile(studentId: $studentId, name: $name, academy: $academy, majorName: $majorName, className: $className, inGrade: $inGrade)';
}
