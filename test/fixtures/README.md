# Fixtures — 跨语言契约语料

这个目录是 `chilleast_core` / `chilleast_server` / `chilleast-browser` 三方共用的
**输入样本 + 期望输出 + JSON Schema** 契约。测试只认这里的文件，不认「我记得
上游是这么返回的」。

## 每个组里有什么

| 文件 | 作用 | 谁写它 |
| --- | --- | --- |
| `raw.*` / `*.html` / `*.json` | 真实上游响应（脱敏后） | `scripts/extract_har_fixtures.py`（从 HAR 抽）或 `scripts/make_synthetic_fixtures.py`（HAR 缺失时手写） |
| `expected-*.json` | Parser 实际产出的样本 | `dart test test/emit_expected_test.dart` |
| `schema-*.json` | 由 `expected-*.json` 推导的 JSON Schema | `scripts/derive_schema.py` |

**唯一不能被自动生成的是第一行**。`expected` 与 `schema` 都是从解析器/样本推导
出来的，所以它们永远不会「比解析器更正确」——真正锁死行为的断言写在
`test/golden_test.dart` 里。

## 为什么原始样本要按字节提交

`sunshine/form-lying-utf8.html` 声明的 charset 是 `utf-8`，但字节实际是 GBK。
这个矛盾**就是**要测的东西：`SunshineParser.decodeGbkBytes` 必须先发现 UTF-8 解
码失败再回退 GB18030。如果这个文件被"修好"成合法 UTF-8，测试会继续绿，线上却
会全站乱码。所以：

- `.html` / GBK 文件一律**按字节**写入，不要用编辑器重存；
- golden test 里有一条断言专门验证它「确实不能被 UTF-8 解码」。

## 增删改流程

```bash
# 1. 换掉原始样本（HAR 有就用抽取脚本，没有就改 synthetic 脚本）
python3 scripts/extract_har_fixtures.py --only campus-card
python3 scripts/make_synthetic_fixtures.py --only sunshine

# 2. 重新生成期望样本
cd packages/chilleast_core && dart test test/emit_expected_test.dart

# 3. 重新推导 schema
cd - && python3 scripts/derive_schema.py

# 4. 跑契约测试
cd packages/chilleast_core && dart test test/golden_test.dart
```

改动 schema 结构时，把「为什么不按样本严格」的理由写进
`scripts/derive_schema.py` 的 `SAMPLE_ANNOTATIONS`，不要手改 `schema-*.json` ——
下次跑脚本会把手工修改覆盖掉。

`SAMPLE_ANNOTATIONS` 按 **样本**（而非按组）索引：一个组可以有多份 expected
（`cloudisk-backup` 就有 listing 与 document 两份），放宽规则必须挂在具体的
样本上。路径语义有两套，别混：

| 路径写法 | 规则作用于 | 用于 |
| --- | --- | --- |
| `info` / `orders/items` | 该 **object 节点**的属性 | `{"openid": {"type": ["string","null"]}}` |
| `listItems/`（尾斜杠） | 该 **节点自身的** schema 关键字 | 样本数组为空时补 `{"type":"array","items":{...}}` |

脚本自带两道护栏，写错会直接失败而不是静默失效：路径在样本里不存在、或注解指向
的样本不在 `TARGETS` 里，都会 `SystemExit`。这条比看起来重要——放宽规则一旦悄悄
失效，schema 会退回「样本里是 null 就只能是 null」，TS 端 ajv 会开始误杀真实响应。

## 覆盖范围

第一批（P3 已完成，19 份 schema / 19 份 expected）：

| 组 | 原始样本来源 | 覆盖风险 | schema |
| --- | --- | --- | --- |
| `timetable` | 手写（HAR 缺失） | 移动教务 `classTime` 编码、`coursesNote` 补节次、旧版 HTML 课表 td 偏移 | 2 |
| `scores` | 手写 | 非数字成绩（优秀/缓考）、token 失效识别 | 2 |
| `classrooms` | 手写 | `ZWS` 数字/字符串混用、空结果 | 1 |
| `campus-card` | `debug/付款码/*.har` | 付款码 HTML 三件套、`parseInfoText` 正则、兜底扫描返回 null、DKYW 加密载荷 | 2 |
| `electricity`（并入 campus-card 组待补） | — | 余额查询 | 0 |
| `library` | `debug/图书馆*.har` | 座位匹配/占用、OPAC 检索「信息」行分词、详情馆藏逐行拆解 | 3 |
| `repair-orders` | `debug/报修系统/*.har`（11 份） | JSON-RPC 包装、工单状态机、`flow_status` 拆标签/ID、目录名归一化 | 1 |
| `sunshine` | 手写 | GBK 解码、声明 charset 撒谎、复姓提取 | 2 |
| `xgxt-leave` | 手写 | `aaData` 字段、状态机、字符串/数字混用 | 1 |
| `cloudisk-backup` | `debug/学习通网盘/*.har` + 手写 | 双轨文件名解析、三分支仲裁、保留策略 | 2 |
| `timetable-rules` | 手写 | `localData.timetableRules` 嵌套、非法条目丢弃 | 1 |
| `dormitory` | `debug/查询床位.har` | 床位页 HTML、被注释掉的 `createRow` 必须跳过 | 1 |
| `exams` | `debug/mooc1-api.chaoxing.com.har` | 考试结果页（列表为空）与详情时间窗的双行为 | 1 |

第二批（按需随改随补）：`homework`、`notices`、`questionnaire`、`transactions`。

## 脱敏

`scripts/extract_har_fixtures.py` 的 `SCRUB_RULES` 会把学号、姓名、`openid`、
`puid`、`enc`、`token`、Cookie、邮箱、手机号替换成固定假值。提交前请自检：

```bash
grep -rl "<student_id>\|<student_name>" test/fixtures
```

输出为空才允许提交。新增脱敏规则时注意**不要把 `name` 字段一锅端** ——
云盘目录、报修字典里的 `name` 是业务数据（菜单名、字典项），误替换会污染样本。
