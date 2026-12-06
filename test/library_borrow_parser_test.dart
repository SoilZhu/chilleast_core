import 'package:chilleast_core/chilleast_core.dart';
import 'package:test/test.dart';

void main() {
  group('LibraryBookParser borrow status', () {
    test('parses empty 0-book lendStatus HTML', () {
      const html = '''
<!DOCTYPE html>
<html>
<body>
<input id="sn" value="ABC123SN">
<div class="resoult">
  <div class="content">
    <header><div class="num"><h1>目前借书0本</h1></div></header>
    <div class="article"><article></article></div>
  </div>
</div>
</body>
</html>
''';
      final status = LibraryBookParser.parseBorrowStatusFromHtml(html);
      expect(status.totalCount, 0);
      expect(status.statusTitle, '目前借书0本');
      expect(status.sn, 'ABC123SN');
      expect(status.records, isEmpty);
    });

    test('parses borrowed book cards and renew parameters', () {
      const html = '''
<!DOCTYPE html>
<html>
<body>
<input id="sn" value="SN_VAL">
<input type="hidden" name="token" value="TOK_VAL">
<div class="resoult">
  <div class="content">
    <header><div class="num"><h1>目前借书1本</h1></div></header>
    <div class="article"><article>
      <div class="tableLib">
        <div class="titBox">深入理解计算机系统</div>
        <div class="tableCon">
          <table>
            <tr><th>作者：</th><td>Randal E. Bryant</td></tr>
            <tr><th>条码号：</th><td>B0012345</td></tr>
            <tr><th>索书号：</th><td>TP31/123</td></tr>
            <tr><th>馆藏地：</th><td>图书馆三楼</td></tr>
            <tr><th>借阅日期：</th><td>2026-11-20</td></tr>
            <tr><th>应还日期：</th><td class="dueDate">2026-12-20</td></tr>
            <tr><th>续借次数：</th><td class="renewCount">0</td></tr>
            <tr><th>续借日期：</th><td class="renewDate"></td></tr>
            <tr style="display:none"><td class="renewParam">PARAM_XYZ</td></tr>
            <tr style="display:none"><td class="renewMsg"></td></tr>
          </table>
        </div>
      </div>
    </article></div>
  </div>
</div>
</body>
</html>
''';
      final status = LibraryBookParser.parseBorrowStatusFromHtml(html);
      expect(status.totalCount, 1);
      expect(status.sn, 'SN_VAL');
      expect(status.token, 'TOK_VAL');
      expect(status.records, hasLength(1));

      final rec = status.records.first;
      expect(rec.title, '深入理解计算机系统');
      expect(rec.author, 'Randal E. Bryant');
      expect(rec.barcode, 'B0012345');
      expect(rec.callNumber, 'TP31/123');
      expect(rec.location, '图书馆三楼');
      expect(rec.borrowDate, '2026-11-20');
      expect(rec.dueDate, '2026-12-20');
      expect(rec.renewCount, '0');
      expect(rec.renewParam, 'PARAM_XYZ');
      expect(rec.canRenew, isTrue);
    });
  });

  group('LibraryBookParser renew result', () {
    test('parses successful renewAjax JSON', () {
      final res = LibraryBookParser.parseRenewResultFromJson({
        'errorMsg': '',
        'renewResult':
            '{"renewMsg":"","dueDate":"2027-01-20","renewDate":"2026-12-07","renewTimes":"1","renewState":"true"}',
      });
      expect(res.success, isTrue);
      expect(res.dueDate, '2027-01-20');
      expect(res.renewDate, '2026-12-07');
      expect(res.renewTimes, '1');
    });

    test('parses errorMsg failure', () {
      final res = LibraryBookParser.parseRenewResultFromJson({
        'errorMsg': '已达最大续借次数',
        'renewResult': 'null',
      });
      expect(res.success, isFalse);
      expect(res.message, '已达最大续借次数');
    });
  });
}
