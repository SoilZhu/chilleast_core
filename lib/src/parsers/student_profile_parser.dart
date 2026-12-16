import '../contracts/campus_exception.dart';
import '../models/student_profile_model.dart';

/// Pure-Dart parser for YDJWXT `/njwhd/student/my` JSON payloads.
class StudentProfileParser {
  StudentProfileParser._();

  /// Parses YDJWXT `/njwhd/student/my` `data` array (or single map) into a
  /// [StudentProfile], keeping only the 9 non-sensitive public fields.
  static StudentProfile parseProfileData(dynamic rawData) {
    Map<String, dynamic>? item;
    if (rawData is List) {
      for (final entry in rawData) {
        if (entry is Map) {
          item = entry.cast<String, dynamic>();
          break;
        }
      }
    } else if (rawData is Map) {
      item = rawData.cast<String, dynamic>();
    }

    if (item == null || item.isEmpty) {
      throw const UpstreamChangedException('移动教务个人信息返回为空');
    }

    String readField(String key) => item![key]?.toString().trim() ?? '';

    final studentId = readField('studentID');
    final name = readField('name');
    if (studentId.isEmpty && name.isEmpty) {
      throw const UpstreamChangedException('移动教务个人信息缺少学号与姓名');
    }

    return StudentProfile(
      studentId: studentId,
      name: name,
      gender: readField('gender'),
      dateBirth: readField('dateBirth'),
      className: readField('className'),
      majorName: readField('majorName'),
      academy: readField('academy'),
      trainingLevel: readField('trainingLevel'),
      inGrade: readField('inGrade'),
    );
  }
}
