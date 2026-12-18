import 'dart:convert';
import 'dart:typed_data';

import 'package:chilleast_core/chilleast_core.dart';
import 'package:dio/dio.dart';
import 'package:test/test.dart';

class _JwxtStubAdapter implements HttpClientAdapter {
  _JwxtStubAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

class _NoopAuthGateway implements AuthGateway {
  @override
  Future<void> exchangeCasTicket(
    CampusHttpClient client, {
    required Uri serviceUri,
    required String expectedHost,
    String? sessionCookieName,
    List<String> upgradeInsecureHosts = const [],
    Uri? referer,
    int maxHops = 10,
  }) async {}

  @override
  Future<String> fetchYdjwxtToken(CampusHttpClient client, {Uri? oauthUri}) async =>
      '';

  @override
  Future<AuthLoginResult> login(
    String username,
    String password, {
    CampusCookieJar? targetJar,
    void Function(String message)? onProgress,
  }) async =>
      AuthLoginResult(cookieJar: targetJar ?? CampusCookieJar());

  @override
  Future<bool> verifySsoSession(CampusHttpClient client) async => true;
}

void main() {
  group('JwxtHtmlParser', () {
    test('parsePersonalTimetable parses courses and multiple blocks', () {
      const html = '''
      <table id="timetable">
        <tr><th></th><th>星期一</th><th>星期二</th><th>星期三</th><th>星期四</th><th>星期五</th><th>星期六</th><th>星期日</th></tr>
        <tr>
          <th>第一大节<br/>0102节</th>
          <td><div class="kbcontent">高等数学A<br/><font title="教师">张老师</font><br/><font title="周次(节次)">1-16周</font><br/><font title="教室">一教101</font></div></td>
          <td><div class="kbcontent"></div></td>
          <td><div class="kbcontent">大学物理A2<br/><font title="教师">李老师</font><br/><font title="周次(节次)">1-8周</font><br/><font title="教室">七教202</font>---------------------线性代数<br/><font title="教师">王老师</font><br/><font title="周次(节次)">9-16周</font><br/><font title="教室">四教303</font></div></td>
          <td></td><td></td><td></td><td></td>
        </tr>
      </table>
      <table id="dataTables">
        <tr><th colspan="9">无课表课程</th></tr>
        <tr><th>序号</th><th>上课班级</th><th>课程编号</th><th>课程名称</th><th>授课教师</th><th>排课人数</th><th>选课人数</th><th>课程性质</th><th>课程属性</th></tr>
        <tr><th>1</th><td>计科26-1</td><td>B692J10004</td><td>电子技术课程设计</td><td>罗老师</td><td>100</td><td>98</td><td>专业必修课</td><td>必修</td></tr>
      </table>
      ''';

      final entries = JwxtHtmlParser.parsePersonalTimetable(html);
      expect(entries, hasLength(4));
      expect(entries[0].dayOfWeek, 1);
      expect(entries[0].courseName, '高等数学A');
      expect(entries[0].teacher, '张老师');
      expect(entries[0].weeksText, '1-16周');
      expect(entries[0].classroom, '一教101');
      expect(entries[1].dayOfWeek, 3);
      expect(entries[1].courseName, '大学物理A2');
      expect(entries[2].dayOfWeek, 3);
      expect(entries[2].courseName, '线性代数');
      expect(entries[3].dayOfWeek, 0);
      expect(entries[3].rowLabel, '无课表课程');
      expect(entries[3].courseName, '电子技术课程设计');
      expect(entries[3].teacher, '罗老师');
    });

    test('parseMatrixTimetable parses class/teacher/classroom/course matrices', () {
      const html = '''
      <table id="timetable">
        <tr><th></th><th colspan="2">星期一</th><th colspan="2">星期二</th><th colspan="2">星期三</th><th colspan="2">星期四</th><th colspan="2">星期五</th><th colspan="2">星期六</th><th colspan="2">星期日</th><th>备注</th></tr>
        <tr><th>课程\\节次</th><th>0102</th><th>0304</th><th>0102</th><th>0304</th><th>0102</th><th>0304</th><th>0102</th><th>0304</th><th>0102</th><th>0304</th><th>0102</th><th>0304</th><th>0102</th><th>0304</th><th>备注</th></tr>
        <tr>
          <td>计算机26-1</td>
          <td><div class="kbcontent1">B101001<br/>程序设计基础<br/>计算机26-1班<br/>陈老师(1-16周)<br/>十一教201</div></td>
          <td></td>
          <td></td>
          <td><div class="kbcontent1">B101002<br/>离散数学<br/>计算机26-1班<br/>赵老师(2-14周)<br/>七教105</div></td>
          <td></td><td></td><td></td><td></td><td></td><td></td><td></td><td></td><td></td><td></td><td></td>
        </tr>
      </table>
      ''';

      final entries = JwxtHtmlParser.parseMatrixTimetable(html);
      expect(entries, hasLength(2));
      expect(entries[0].rowLabel, '计算机26-1');
      expect(entries[0].dayOfWeek, 1);
      expect(entries[0].sectionSlot, '0102');
      expect(entries[0].courseCode, 'B101001');
      expect(entries[0].courseName, '程序设计基础');
      expect(entries[0].teacher, '陈老师');
      expect(entries[0].weeksText, '(1-16周)');
      expect(entries[0].classroom, '十一教201');
      expect(entries[1].dayOfWeek, 2);
      expect(entries[1].sectionSlot, '0304');
      expect(entries[1].courseName, '离散数学');
    });

    test('parseScheduleAdjustments parses 16-column rows', () {
      const html = '''
      <table class="layui-table">
        <tr><th>序号</th><th>课程编号</th><th>课程名称</th><th>上课教师</th><th>上课班级</th><th>课程开课院系</th><th>调课类型</th><th>上课周次</th><th>调前时间</th><th>调前地点</th><th>调整周次</th><th>调后周次</th><th>调后时间</th><th>调后地点</th><th>调课方式</th><th>状态</th></tr>
        <tr><td>1</td><td>C001</td><td>数据结构</td><td>周老师</td><td>计科25-1</td><td>信息学院</td><td>补课</td><td>1-16</td><td>周一1-2节</td><td>一教101</td><td>第5周</td><td>第6周</td><td>周三3-4节</td><td>一教102</td><td>教师申请</td><td>已审核</td></tr>
      </table>
      ''';

      final items = JwxtHtmlParser.parseScheduleAdjustments(html);
      expect(items, hasLength(1));
      expect(items.first.courseName, '数据结构');
      expect(items.first.newTime, '周三3-4节');
      expect(items.first.status, '已审核');
    });

    test('parseTrainingPlanExecution and parseTrainingProgram parse tables', () {
      const execHtml = '''
      <table id="dataList" class="layui-table">
        <tr><th>序号</th><th>开课学期</th><th>课程编号</th><th>课程名称</th><th>开课单位</th><th>学分</th><th>总学时</th><th>考核方式</th><th>课程性质</th><th>课程属性</th><th>是否考试</th><th>考试成绩</th></tr>
        <tr><td>1</td><td>2026-2027-1</td><td>B1001</td><td>高等数学A1</td><td>理学院</td><td>4.5</td><td>72</td><td>考试</td><td>必修</td><td>通识基础</td><td>是</td><td>90</td></tr>
      </table>
      ''';
      final courses = JwxtHtmlParser.parseTrainingPlanExecution(execHtml);
      expect(courses, hasLength(1));
      expect(courses.first.courseName, '高等数学A1');
      expect(courses.first.credits, '4.5');
      expect(courses.first.examScore, '90');

      const programHtml = '''
      <table id="dataList">
        <tr><td>一、培养目标：培养高素质人才</td></tr>
        <tr><td>三、课程设置总表
          <table id="mxh">
            <tr><th>课程体系</th><th>课程编号</th><th>课程名称</th><th>完成情况</th><th>课程性质</th><th>课程属性</th><th>学分</th><th>讲课学时</th><th>实践学时</th><th>线上学时</th><th>实验学时</th><th>总学时</th><th>开设学期</th></tr>
            <tr><td>必修 (应修 148 / 已修 98.25)</td><td>B621L10005</td><td>中国近现代史纲要</td><td>已修(91)</td><td>公共必修课</td><td>必修</td><td>3</td><td>48</td><td>0</td><td>0</td><td>0</td><td>48</td><td>1</td></tr>
            <tr><td>B451L02100</td><td>高等数学A1</td><td>已修(80)</td><td>公共必修课</td><td>必修</td><td>5</td><td>80</td><td>0</td><td>0</td><td>0</td><td>80</td><td>1</td></tr>
            <tr><td>小计</td><td>8</td><td>128</td><td>0</td><td>0</td><td>0</td><td>128</td><td></td></tr>
          </table>
        </td></tr>
      </table>
      ''';
      final program = JwxtHtmlParser.parseTrainingProgram(programHtml);
      expect(program.objectives, ['一、培养目标：培养高素质人才']);
      expect(program.groups, hasLength(1));
      expect(program.groups.first.title, '必修 (应修 148 / 已修 98.25)');
      expect(program.groups.first.summaryCredits, '8');
      expect(program.groups.first.courses, hasLength(2));
      expect(program.groups.first.courses.first.courseName, '中国近现代史纲要');
      expect(program.groups.first.courses.first.completionStatus, '已修(91)');
      expect(program.groups.first.courses.last.courseName, '高等数学A1');
    });

    test('parseAjaxOptions and parseSectionCount parse JSON responses', () {
      final options = JwxtHtmlParser.parseAjaxOptions(
        '[{"dmmc":"计算机科学与技术","dm":"4507"}]',
      );
      expect(options.single.value, '4507');
      expect(options.single.label, '计算机科学与技术');
      expect(JwxtHtmlParser.parseSectionCount('{"mtdjs":12,"success":true}'), 12);
    });

    test('parseQueryOptions extracts select dropdowns and default semester', () {
      const html = '''
      <select id="xnxqh">
        <option value="2026-2027-2">2026-2027-2</option>
        <option value="2026-2027-1" selected>2026-2027-1</option>
      </select>
      <select id="skyx">
        <option value="">-请选择-</option>
        <option value="45">[45]信息与智能科学技术学院</option>
      </select>
      <select id="sknj">
        <option value="">-请选择-</option>
        <option value="2026">2026</option>
      </select>
      <select id="xqid">
        <option value="">-请选择-</option>
        <option value="1">校本部</option>
      </select>
      ''';

      final opts = JwxtHtmlParser.parseQueryOptions(html);
      expect(opts.defaultSemester, '2026-2027-1');
      expect(opts.semesters, hasLength(2));
      expect(opts.departments.last.value, '45');
      expect(opts.grades.last.value, '2026');
      expect(opts.campuses.last.label, '校本部');
    });
  });

  group('JwxtGatewayImpl', () {
    test('uses non-WebVPN http://jwxt.hunau.edu.cn/jsxsd endpoints', () async {
      final jar = CampusCookieJar();
      jar.absorbFromResponse(
        Uri.parse('http://jwxt.hunau.edu.cn/jsxsd/'),
        ['JSESSIONID=fake-jwxt-sid; Path=/jsxsd'],
      );
      final dio = Dio(BaseOptions(validateStatus: (_) => true));
      final adapter = _JwxtStubAdapter((options) async {
        if (options.uri.path.endsWith('/kbcx/getJxlByAjax')) {
          return ResponseBody.fromString(
            jsonEncode([
              {'dmmc': '七教', 'dm': '08'},
            ]),
            200,
          );
        }
        return ResponseBody.fromString('<table class="layui-table"></table>', 200);
      });
      dio.httpClientAdapter = adapter;

      final session = CampusSessionManager(
        authGateway: _NoopAuthGateway(),
        cookieJar: jar,
      );
      final gateway = JwxtGatewayImpl(dio: dio, sessionManager: session);

      final buildings = await gateway.fetchBuildings(campusId: '1');
      expect(buildings.single.label, '七教');
      expect(
        adapter.requests.single.uri.toString(),
        equals('http://jwxt.hunau.edu.cn/jsxsd/kbcx/getJxlByAjax'),
      );

      await gateway.fetchScheduleAdjustments(semester: '2026-2027-1');
      expect(
        adapter.requests.last.uri.toString(),
        equals('http://jwxt.hunau.edu.cn/jsxsd/xskb/loadTtkMxList'),
      );
    });
  });
}
