# 07. 工具类与加解密（Utils & Crypto）

本章涵盖学期日期计算工具 `SemesterUtils` 与一卡通动态 AES-128-ECB 加解密工具 `DkywCrypto`。

---

## 1. 学期工具：`SemesterUtils`

### 1.1 `isCurrentSemester`

判断指定日期 `date` 是否处于当前大学学期的时间范围内。

```dart
static bool isCurrentSemester(
  DateTime date, {
  DateTime? firstWeekMonday,
  DateTime? referenceTime,
})
```

| 参数 | 类型 | 必填 | 默认值 | 说明 |
| --- | --- | --- | --- | --- |
| `date` | `DateTime` | 是 | - | 待判断的目标日期 |
| `firstWeekMonday` | `DateTime?` | 否 | `null` | 学期第一周周一日期；提供时按 `[firstWeekMonday - 14天, firstWeekMonday + 26周]` 精确判定 |
| `referenceTime` | `DateTime?` | 否 | `DateTime.now()` | 未提供 `firstWeekMonday` 时的参考时间（秋季 `8月1日~次年2月15日`，春季 `2月16日~7月31日`） |

```dart
import 'package:chilleast_core/chilleast_core.dart';

void main() {
  final inTerm = SemesterUtils.isCurrentSemester(
    DateTime(2026, 10, 12),
    firstWeekMonday: DateTime(2026, 9, 7),
  );
  print('是否属于当前学期: $inTerm');
}
```

---

## 2. 一卡通加解密：`DkywCrypto`

实现湖南农业大学一卡通财务服务平台（`fin-serv.hunau.edu.cn` / `dkyw.js`）的动态 AES-128-ECB（PKCS7 填充）与 16 位密钥移位反转混淆算法。

### 2.1 方法列表

| 方法 | 签名 | 说明 |
| --- | --- | --- |
| `genKey` | `static String genKey([int length = 16])` | 生成指定长度的随机字母数字 AES 密钥 |
| `handleKey` | `static String handleKey(String key, bool isEncrypt)` | 对 16 位密钥执行移位与反转混淆（对应前端 `my-encryption.js`） |
| `encryptPayload` | `static String encryptPayload(dynamic data)` | 将对象或 JSON 字符串加密为 `16位编码后Key + Base64密文` |
| `decryptPayload` | `static dynamic decryptPayload(String datajson)` | 解析前 16 位 Key 并解密密文，自动尝试 `jsonDecode` |
| `decryptServerResponse` | `static dynamic decryptServerResponse(dynamic responseData)` | 兼容 `Map{'datajson': ...}`、标准 JSON 字符串、HTML 转义字符串（`&quot;`）及正则提取 |

### 2.2 调用样例

```dart
import 'package:chilleast_core/chilleast_core.dart';

void main() {
  // 1. 加密请求载荷
  final cipher = DkywCrypto.encryptPayload({'amount': 5000, 'room': '302'});

  // 2. 解密标准 datajson 密文
  final plain = DkywCrypto.decryptPayload(cipher);

  // 3. 兼容多种服务端响应包解密
  final fromMap = DkywCrypto.decryptServerResponse({'datajson': cipher});
  final fromHtmlEscaped = DkywCrypto.decryptServerResponse(
    '"{&quot;datajson&quot;:&quot;$cipher&quot;}"',
  );

  print('plain=$plain, fromMap=$fromMap, fromHtmlEscaped=$fromHtmlEscaped');
}
```
