# 03. 图书馆（Library）

本章涵盖超星图书馆座位预约（`LibraryGateway`）与学校 OPAC 馆藏检索及借阅管理（`LibraryBookGateway`）。

---

## 1. 座位预约：`LibraryGateway` (`api.library`)

### 1.1 方法总览

| 分类 | 方法 | 签名 | 说明 |
| --- | --- | --- | --- |
| 概览 | `fetchIndexData` | `Future<LibraryIndexData> fetchIndexData()` | 获取当前预约、近期预约及图书馆预约规则配置 |
| 阅览室 | `fetchRoomList` | `Future<List<LibraryRoomModel>> fetchRoomList({required String day})` | 获取指定日期（`yyyy-MM-dd`）的阅览室列表 |
| 窗口校验 | `checkReserveWindow` | `Future<Map<String, dynamic>> checkReserveWindow({required int roomId, required String day})` | 检查指定阅览室在目标日期的预约窗口状态 |
| 座位图 | `fetchSeatGrid` | `Future<LibrarySeatGridData> fetchSeatGrid({required int roomId})` | 获取阅览室二维网格坐标、座位列表及障碍物配置 |
| 占用查询 | `fetchUsedSeats` | `Future<Set<String>> fetchUsedSeats({required int roomId, required String startTime, required String endTime, required String day})` | 获取指定时间段（`HH:mm`）内已被占用的座位号集合 |
| 标准选座 | `submitReservation` | `Future<LibraryReserveModel> submitReservation({required int roomId, required String seatNum, required String day, required String startTime, required String endTime})` | 提交标准选座预约 |
| 快速选座 | `fetchLevels` | `Future<List<String>> fetchLevels({required int type, String? firstLevelName, String? secondLevelName})` | 逐级获取馆舍/楼层/阅览室名称（`type`: `0`=馆舍, `1`=楼层, `2`=房间） |
| 快速选座 | `fetchLiveStartEndTime` | `Future<Map<String, dynamic>> fetchLiveStartEndTime()` | 获取当前可快速预约的日期与起止时间 |
| 快速选座 | `matchSeat` | `Future<LibraryMatchedSeatModel> matchSeat({required String startTime, required String endTime, String firstLevelName = '', String secondLevelName = '', String thirdLevelName = ''})` | 自动匹配可用座位 |
| 快速选座 | `submitQuickReservation` | `Future<LibraryReserveModel> submitQuickReservation({required int roomId, required String seatNum, required String day, required String startTime, required String endTime})` | 提交快速匹配到的座位预约 |
| 预约履约 | `cancelReservation` | `Future<bool> cancelReservation(int reserveId)` | 取消未开始的预约 |
| 预约履约 | `signInSeat` | `Future<bool> signInSeat(LibraryReserveModel reserve)` | 座位签到 |
| 预约履约 | `signBackSeat` | `Future<bool> signBackSeat(LibraryReserveModel reserve, {String? objectId})` | 退座释放 |

### 1.2 标准选座完整样例

```dart
const day = '2026-10-12';
final index = await api.library.fetchIndexData();
print('当前生效预约数: ${index.curReserves.length}');

final rooms = await api.library.fetchRoomList(day: day);
final room = rooms.first;

// 检查是否处于可预约窗口
final window = await api.library.checkReserveWindow(roomId: room.id, day: day);
print('窗口状态: $window');

// 获取座位网格并剔除已占座位
final grid = await api.library.fetchSeatGrid(roomId: room.id);
final used = await api.library.fetchUsedSeats(
  roomId: room.id,
  startTime: '08:00',
  endTime: '22:00',
  day: day,
);
final available = grid.seats.where((s) => !used.contains(s.seatNum)).toList();

if (available.isNotEmpty) {
  final reserve = await api.library.submitReservation(
    roomId: room.id,
    seatNum: available.first.seatNum,
    day: day,
    startTime: '08:00',
    endTime: '22:00',
  );
  print('预约成功 ID: ${reserve.id}, 座位: ${reserve.seatNum}');

  // 签到与退座
  await api.library.signInSeat(reserve);
  await api.library.signBackSeat(reserve);
}
```

### 1.3 快速匹配完整样例

```dart
final buildings = await api.library.fetchLevels(type: 0);
final floors = await api.library.fetchLevels(type: 1, firstLevelName: buildings.first);
final rooms = await api.library.fetchLevels(
  type: 2,
  firstLevelName: buildings.first,
  secondLevelName: floors.first,
);

final live = await api.library.fetchLiveStartEndTime();
final startTime = live['startTime']?.toString() ?? '08:00';
final endTime = live['endTime']?.toString() ?? '22:00';
final liveDay = live['day']?.toString() ?? '2026-10-12';

final matched = await api.library.matchSeat(
  startTime: startTime,
  endTime: endTime,
  firstLevelName: buildings.first,
  secondLevelName: floors.first,
  thirdLevelName: rooms.first,
);

final quickReserve = await api.library.submitQuickReservation(
  roomId: matched.roomId,
  seatNum: matched.seatNum,
  day: liveDay,
  startTime: startTime,
  endTime: endTime,
);
await api.library.cancelReservation(quickReserve.id);
```

---

## 2. OPAC 馆藏与借阅：`LibraryBookGateway` (`api.libraryBooks`)

### 2.1 `searchBooks`

全量分页检索 OPAC 馆藏图书，支持取消令牌与进度回调。

```dart
Future<LibraryBookSearchResult> searchBooks({
  required String keyword,
  String searchType = 'title',
  CancelToken? cancelToken,
  void Function(int current, int total)? onProgress,
})
```

| 参数 | 类型 | 必填 | 默认值 | 说明 |
| --- | --- | --- | --- | --- |
| `keyword` | `String` | 是 | - | 搜索关键词 |
| `searchType` | `String` | 否 | `'title'` | 检索字段类型（如 `'title'`、`'author'`、`'isbn'`） |
| `cancelToken` | `CancelToken?` | 否 | `null` | Dio 取消令牌，用于中断翻页请求 |
| `onProgress` | `void Function(int, int)?` | 否 | `null` | 翻页进度 `(当前已拉取页, 总页数)` |

- **返回值 `LibraryBookSearchResult`**：包含 `books`（`List<LibraryBook>`）、`totalCount`、`totalPages`。

### 2.2 `fetchBookDetail`

```dart
Future<LibraryBookDetail> fetchBookDetail(LibraryBook book)
```

- **返回值 `LibraryBookDetail`**：包含 `title`、`author`、`callNumber`、`isbn`、`publishInfo`、`summary`、`holdings`（`List<LibraryBookHolding>`，含 `barcode`、`location`、`status`、`callNumber` 等）以及 `catalogItems`。

### 2.3 `getBorrowingRecords` 与 `renewBook`

```dart
Future<LibraryBorrowStatus> getBorrowingRecords({CancelToken? cancelToken})

Future<LibraryRenewResult> renewBook({
  required String sn,
  required String token,
  required String renewParam,
  CancelToken? cancelToken,
})
```

- **`LibraryBorrowStatus`**：包含 `totalCount`、`statusTitle`、`sn`、`token`、`records`（`List<LibraryBorrowRecord>`）。
- **`LibraryRenewResult`**：包含 `success`（`bool`）、`message`（`String`）、`dueDate`、`renewDate`、`renewTimes`。

```dart
final searchRes = await api.libraryBooks.searchBooks(
  keyword: '计算机网络',
  onProgress: (cur, total) => print('OPAC 加载中: $cur/$total'),
);

if (searchRes.books.isNotEmpty) {
  final detail = await api.libraryBooks.fetchBookDetail(searchRes.books.first);
  for (final h in detail.holdings) {
    print('${h.location} | 索书号: ${h.callNumber} | 状态: ${h.status}');
  }
}

final status = await api.libraryBooks.getBorrowingRecords();
for (final rec in status.records) {
  print('${rec.title} | 应还: ${rec.dueDate} | 已续借: ${rec.renewCount}');
}

if (status.records.isNotEmpty) {
  final renew = await api.libraryBooks.renewBook(
    sn: status.sn,
    token: status.token,
    renewParam: status.records.first.renewParam,
  );
  print('续借结果: ${renew.success} - ${renew.message}');
}
```
