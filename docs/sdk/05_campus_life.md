# 05. 校园生活（Campus Life）

本章涵盖校园卡与充值（`CampusCardGateway`）、消费流水（`TransactionGateway`）、宿舍信息（`DormitoryGateway`）、电费查询与充值（`ElectricityGateway` / `MockElectricityGateway`）以及宿舍热水（`HotWaterGateway`）。

---

## 1. 校园卡与充值：`CampusCardGateway` (`api.campusCard`)

基于 `fin-serv.hunau.edu.cn`，内部维护 `openid` 与 `cachedInfo` 会话上下文（电费与消费流水均依赖此会话）。

### 1.1 状态与缓存属性/方法

| 成员 | 签名 | 说明 |
| --- | --- | --- |
| `openid` | `String? get openid` | 当前已认证的 `fin-serv.hunau.edu.cn` OpenID |
| `cachedInfo` | `CampusCardInfo? get cachedInfo` | 内存缓存的最新校园卡信息（含 `name`、`idserial`、`balance`、`openid`） |
| `getStoredCardInfo` | `Future<CampusCardInfo?> getStoredCardInfo()` | 从 `KeyValueStore` 读取本地持久化的校园卡信息 |
| `clearSession` | `Future<void> clearSession()` | 清除内存与持久化中的校园卡会话状态 |
| `getCampusCardHomeUrl` | `String getCampusCardHomeUrl()` | 获取校园卡主页 URL（若已存在 `openid` 则自动带上鉴权参数） |

### 1.2 业务接口

| 方法 | 签名 | 说明 |
| --- | --- | --- |
| `fetchRechargeInfo` | `Future<CampusCardInfo> fetchRechargeInfo({bool forceRefresh = false})` | 拉取校园卡账户信息（姓名、卡号 `idserial`、余额、`openid`） |
| `fetchPaymentCode` | `Future<CampusCardPaymentCode> fetchPaymentCode({bool forceRefresh = false})` | 获取虚拟校园卡付款码（`qrBase64`、`paycode`、`info`） |
| `queryOrderStatus` | `Future<Map<String, dynamic>> queryOrderStatus(String paycode)` | 查询虚拟卡付款码订单状态 |
| `getAlipayForm` | `Future<String> getAlipayForm(double amount)` | 发起支付宝充值，返回自动跳转提交的 HTML 表单 |
| `createWeChatOrder` | `Future<WeChatRechargeOrder> createWeChatOrder(double amount)` | 发起微信 H5 充值下单，返回 `partnerjourno`、`mwebUrl`、`returnurl` |
| `getWeChatDeepLink` | `Future<String?> getWeChatDeepLink(String mwebUrl)` | 从微信 H5 支付页提取 `weixin://wap/pay?...` 深链 |
| `queryWeChatPayStatus` | `Future<WeChatPayStatusResult> queryWeChatPayStatus({required String partnerjourno, required String returnurl})` | 轮询微信 H5 充值订单状态（`isSuccess`、`isPending`、`message`） |

### 1.3 完整调用样例

```dart
// 1. 优先读本地缓存，再刷新最新账户信息
final cached = await api.campusCard.getStoredCardInfo();
final info = await api.campusCard.fetchRechargeInfo(forceRefresh: cached == null);
print('${info.name} (卡号 ${info.idserial}) 余额: ¥${info.balance}');

// 2. 获取付款码并查询状态
final payCode = await api.campusCard.fetchPaymentCode();
final status = await api.campusCard.queryOrderStatus(payCode.paycode);
print('付款码状态: $status');

// 3. 微信 H5 充值流程
final wxOrder = await api.campusCard.createWeChatOrder(50.0);
final deepLink = await api.campusCard.getWeChatDeepLink(wxOrder.mwebUrl);
print('拉起微信支付: $deepLink');

final wxResult = await api.campusCard.queryWeChatPayStatus(
  partnerjourno: wxOrder.partnerjourno,
  returnurl: wxOrder.returnurl,
);
print('支付结果: success=${wxResult.isSuccess}, pending=${wxResult.isPending}');

// 4. 支付宝充值（在 WebView 中加载返回的 HTML 表单即可拉起）
final alipayHtml = await api.campusCard.getAlipayForm(50.0);
```

---

## 2. 消费流水：`TransactionGateway` (`api.transactions`)

依赖 `ElectricitySessionDelegate`（由 `CampusApi` 自动复用 `campusCard` 会话）。

### 2.1 `queryTransactions`

```dart
Future<List<TransactionRecord>> queryTransactions({
  required String beginDate,
  required String endDate,
  required String tradeType,
})
```

| 参数 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- |
| `beginDate` | `String` | 是 | 起始日期，格式 `yyyy-MM-dd` |
| `endDate` | `String` | 是 | 结束日期，格式 `yyyy-MM-dd` |
| `tradeType` | `String` | 是 | 交易类型枚举值，见 `TransactionType.*.value`：`all` (`'-1'`)、`consume` (`'1'`)、`recharge` (`'2'`)、`subsidy` (`'3'`)、`transfer` (`'4'`) |

- **返回值 `List<TransactionRecord>`**：每项包含 `merchantName`、`amount`、`time`、`tradeType`。

```dart
final records = await api.transactions.queryTransactions(
  beginDate: '2026-09-01',
  endDate: '2026-09-30',
  tradeType: TransactionType.consume.value,
);
for (final r in records) {
  print('${r.time} | ${r.merchantName} | ${r.amount}');
}
```

---

## 3. 宿舍信息：`DormitoryGateway` (`api.dormitory`)

数据源为公寓管理系统 `gy.hunau.edu.cn`。

### 3.1 方法列表

| 方法 | 签名 | 说明 |
| --- | --- | --- |
| `getCachedDormitoryInfo` | `Future<DormitoryInfo?> getCachedDormitoryInfo()` | 读取本地缓存的宿舍信息 |
| `saveCachedDormitoryInfo` | `Future<void> saveCachedDormitoryInfo(DormitoryInfo info)` | 写入本地宿舍信息缓存 |
| `clearCache` | `Future<void> clearCache()` | 清除本地宿舍信息缓存 |
| `fetchDormitoryInfo` | `Future<DormitoryInfo> fetchDormitoryInfo({bool forceRefresh = false})` | 从 `gy.hunau.edu.cn` 拉取最新宿舍分配与床位信息 |

- **`DormitoryInfo` 字段**：`isAssigned`、`building`、`unit`、`floor`、`room`、`bed`、`academicYear`、`termCode`、`termName`、`fields`（`List<DormitoryField>`）。

```dart
final dorm = await api.dormitory.getCachedDormitoryInfo() ??
    await api.dormitory.fetchDormitoryInfo(forceRefresh: true);
if (dorm.isAssigned) {
  print('${dorm.building} ${dorm.room} ${dorm.bed}');
}
```

---

## 4. 电费查询与充值：`ElectricityGateway` (`api.electricity`)

底层使用 `DkywCrypto` 对接财务服务平台，并内置多槽位（默认 `slot = 0`、`1`）的房间与余额本地持久化。

### 4.1 级联查询与充值接口

| 方法 | 签名 | 说明 |
| --- | --- | --- |
| `getAreas` | `Future<List<ElectricityArea>> getAreas()` | 获取可选校区/公寓区域列表 |
| `getBuildings` | `Future<List<ElectricityBuilding>> getBuildings(String areaName)` | 获取指定区域下的楼栋列表 |
| `getRooms` | `Future<List<ElectricityRoom>> getRooms(String areaName, String buildingName)` | 获取指定楼栋下的房间列表（含 `id`、`name`、`mertype`） |
| `getBalance` | `Future<ElectricityBalance> getBalance({required String areaName, required String buildingName, required String roomId, required String mertype, int? slot})` | 查询当前电费余额；传入 `slot` 时自动更新对应槽位的本地缓存 |
| `recharge` | `Future<bool> recharge({required String areaName, required String buildingName, required String roomId, String? roomName, required String mertype, required double amount, int? slot})` | 使用校园卡余额为指定房间充值（元）；前置要求 `campusCard` 已获取 `openid` 与 `idserial` |

### 4.2 槽位持久化接口

| 方法 | 签名 | 说明 |
| --- | --- | --- |
| `getSavedRoom` / `getSavedRooms` | `Future<SavedElectricityRoom?> getSavedRoom({int slot = 0})` / `Future<List<SavedElectricityRoom?>> getSavedRooms({int maxSlots = 2})` | 读取单个或全部槽位保存的宿舍房间 |
| `saveSavedRoom` | `Future<void> saveSavedRoom(SavedElectricityRoom room, {int slot = 0})` | 保存房间到指定槽位 |
| `clearSavedRoom` / `clearAllSavedRooms` | `Future<void> clearSavedRoom({int slot = 0})` / `Future<void> clearAllSavedRooms({int maxSlots = 2})` | 清除单个或全部槽位（含房间与余额缓存） |
| `getSavedBalance` / `getSavedBalances` | `Future<ElectricityBalance?> getSavedBalance({int slot = 0})` / `Future<List<ElectricityBalance?>> getSavedBalances({int maxSlots = 2})` | 读取单个或全部槽位缓存的电费余额 |
| `saveSavedBalance` | `Future<void> saveSavedBalance(ElectricityBalance info, {int slot = 0})` | 手动保存余额缓存 |
| `clearSavedBalance` | `Future<void> clearSavedBalance({int slot = 0})` | 清除指定槽位的余额缓存 |

### 4.3 完整调用样例

```dart
final areas = await api.electricity.getAreas();
final buildings = await api.electricity.getBuildings(areas.first.name);
final rooms = await api.electricity.getRooms(areas.first.name, buildings.first.name);
final room = rooms.first;

// 查询电费并持久化到槽位 0
final bal = await api.electricity.getBalance(
  areaName: areas.first.name,
  buildingName: buildings.first.name,
  roomId: room.id,
  mertype: room.mertype,
  slot: 0,
);
print('当前电费余额: ${bal.balance}');

// 保存常用房间到槽位 0
await api.electricity.saveSavedRoom(
  SavedElectricityRoom(
    areaName: areas.first.name,
    buildingName: buildings.first.name,
    roomId: room.id,
    roomName: room.name,
    mertype: room.mertype,
  ),
  slot: 0,
);

// 充值 20 元（需先通过 api.campusCard.fetchRechargeInfo() 建立校园卡会话）
final ok = await api.electricity.recharge(
  areaName: areas.first.name,
  buildingName: buildings.first.name,
  roomId: room.id,
  roomName: room.name,
  mertype: room.mertype,
  amount: 20.0,
  slot: 0,
);
print('电费充值结果: $ok');
```

### 4.4 离线模拟：`MockElectricityGateway`

提供确定性离线实现，用于 UI 原型或无校园网环境集成测试：

```dart
final mockElec = MockElectricityGateway(keyValueStore: InMemoryKeyValueStore());
final areas = await mockElec.getAreas();
```

---

## 5. 宿舍热水：`HotWaterGateway` (`api.hotWater`)

基于 `fin-serv.hunau.edu.cn`，复用 `ElectricitySessionDelegate` 维护的 `openid`（纯网络接口，本地历史设备与记录缓存由客户端自行管理）。

| 方法 | 签名 | 说明 |
| --- | --- | --- |
| `start` | `Future<HotWaterValveResult> start(String poscode)` | 输入 6 位设备号开阀；失败时抛出 `HotWaterValveException`（区分 `busy` / `offline` / `unknown`） |
| `stop` | `Future<void> stop(String poscode)` | 结束用水并结算 |
| `getRecords` | `Future<List<HotWaterRecord>> getRecords()` | 获取热水消费记录（按上游返回顺序，最新在前） |

```dart
try {
  final valve = await api.hotWater.start('123456');
  print('已开阀: ${valve.posname} (${valve.poscode})');
  await api.hotWater.stop(valve.poscode);
  final records = await api.hotWater.getRecords();
  for (final r in records) {
    print('${r.beginTime} | ${r.poscode} | ${r.duration} | ¥${r.amount}');
  }
} on HotWaterValveException catch (e) {
  print('开阀失败(${e.type.name}): ${e.message}');
}
```
