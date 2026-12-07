# 01. 启动与认证（Bootstrap & Auth）

本章详细说明 `chilleast_core` 的运行入口、持久化端口、凭据解析、会话生命周期管理（`CampusSessionManager`）以及统一异常体系（`CampusException`）。

---

## 1. 运行入口：`CampusApi`（直连模式）

`CampusApi` 是纯 Dart SDK 的组合根，内部装配了 `CampusSessionManager`、共享同一个 `CampusCookieJar` 的 `SessionDio`，以及全部 19 个懒加载业务网关。

### 1.1 构造函数签名

```dart
CampusApi({
  required KeyValueStore keyValueStore,
  required AuthGateway authGateway,
  CredentialStore? credentialStore,
  CampusLogger? logger,
  SessionDioOptions dioOptions = const SessionDioOptions(),
  CampusCookieJar? cookieJar,
  CampusHttpClient? httpClient,
  Duration? sessionTtl,
  void Function()? onSessionRenewed,
  bool detectSessionExpiry = true,
})
```

### 1.2 参数说明

| 参数名 | 类型 | 必填 | 默认值 | 说明 |
| --- | --- | --- | --- | --- |
| `keyValueStore` | `KeyValueStore` | 是 | - | 非敏感键值存储端口，用于持久化 Cookie、一卡通缓存、电费槽位等 |
| `authGateway` | `AuthGateway` | 是 | - | 认证网关实现，直连场景传 `HunauAuthGateway(...)` |
| `credentialStore` | `CredentialStore?` | 否 | `null` | 学号/密码凭据存储，用于自动续登（无凭据时仅支持 Cookie 恢复） |
| `logger` | `CampusLogger?` | 否 | `null` | 日志回调 `void Function(CampusLogLevel level, String message)` |
| `dioOptions` | `SessionDioOptions` | 否 | `const SessionDioOptions()` | `SessionDio` 的默认 UA 与超时配置（不影响各网关内置专属 UA） |
| `cookieJar` | `CampusCookieJar?` | 否 | 新建实例 | 共享 Cookie 池，不传则内部创建 |
| `httpClient` | `CampusHttpClient?` | 否 | 新建实例 | 登录与 CAS 换票使用的底层 HTTP 客户端 |
| `sessionTtl` | `Duration?` | 否 | `null` | 本地会话最大存活时长；超时后 `ensureAuthenticated()` 将强制重登 |
| `onSessionRenewed` | `void Function()?` | 否 | `null` | 会话刷新/重登成功后的通知回调 |
| `detectSessionExpiry` | `bool` | 否 | `true` | 是否在 `SessionDio` 中自动拦截 CAS 登录页跳转并触发 singleflight 重登 |

### 1.3 核心方法与属性

| 成员 | 签名 | 说明 |
| --- | --- | --- |
| `sessionManager` | `CampusSessionManager` | 会话管理器，控制登录、CAS 换票与 Token |
| `cookieJar` | `CampusCookieJar` | 当前共享 Cookie 池 |
| `sessionDio` | `SessionDio` | 供调用方复用同一会话发自定义请求 |
| `ensureAuthenticated` | `Future<void> ensureAuthenticated({bool force = false})` | 确保会话有效；`force: true` 时强制重登并触发 `onSessionRenewed` |
| `logout` | `Future<void> logout({bool clearCredentials = false})` | 登出并清理持久化 Cookie；`clearCredentials: true` 时同时清空凭据 |

### 1.4 完整调用样例

```dart
import 'package:chilleast_core/chilleast_core.dart';

Future<CampusApi> initCampusApi() async {
  final kvStore = FileKeyValueStore.defaultLocation(); // ~/.chilleast/session.json
  final credStore = InMemoryCredentialStore(
    const CampusCredentials(username: '202300000000', password: 'your_password'),
  );

  final api = CampusApi(
    keyValueStore: kvStore,
    credentialStore: credStore,
    authGateway: HunauAuthGateway(
      clientFactory: (jar) => CampusHttpClient(cookieJar: jar),
    ),
    dioOptions: const SessionDioOptions(
      connectTimeout: Duration(seconds: 15),
      receiveTimeout: Duration(seconds: 30),
    ),
    sessionTtl: const Duration(hours: 6),
    logger: (level, msg) => print('[${level.name}] $msg'),
    onSessionRenewed: () => print('会话已续期'),
  );

  await api.ensureAuthenticated();
  return api;
}
```

---

## 2. 代理入口：`ServerCampusApi`（Web / 服务端转发）

在浏览器端（Web）受限于 CORS 无法直连校园域名时，使用 `ServerCampusApi` 将全部 19 个业务网关路由至 `chilleast-server`（通过 `X-Client-Session` 请求头鉴权）。

### 2.1 `ServerApiClient` 构造函数

```dart
ServerApiClient({
  String baseUrl = ServerApiClient.defaultBaseUrl, // 'https://api.chilleast.soilzhu.su'
  KeyValueStore? keyValueStore,
  CampusLogger? logger,
  Dio? dio,
})
```

### 2.2 `ServerCampusApi` 构造函数

```dart
ServerCampusApi({
  required ServerApiClient serverClient,
  required KeyValueStore keyValueStore,
  CredentialStore? credentialStore,
  CampusLogger? logger,
  void Function()? onSessionRenewed,
})
```

### 2.3 调用样例

```dart
import 'package:chilleast_core/chilleast_core.dart';

Future<ServerCampusApi> initWebServerApi() async {
  final kvStore = InMemoryKeyValueStore();
  final serverClient = ServerApiClient(
    baseUrl: ServerApiClient.defaultBaseUrl,
    keyValueStore: kvStore,
  );

  final api = ServerCampusApi(
    serverClient: serverClient,
    keyValueStore: kvStore,
    credentialStore: InMemoryCredentialStore(),
  );

  // 登录获取 X-Client-Session 并自动持久化到 kvStore
  await api.sessionManager.loginWithCredentials('202300000000', 'your_password');
  return api;
}
```

---

## 3. 持久化与凭据端口

### 3.1 `FileKeyValueStore`

用于 CLI / 桌面端落盘存储会话 Cookie 与非敏感缓存。

- **安全硬约束**：禁止写入包含 `credential`、`password`、`passwd`、`username`、`account` 前缀的键名。
- **原子写入**：先写同目录临时文件再 `rename`，POSIX 下自动设置目录 `700`、文件 `600` 权限。

| 方法 | 签名 | 说明 |
| --- | --- | --- |
| `FileKeyValueStore.defaultLocation` | `factory FileKeyValueStore.defaultLocation({String? home})` | 默认路径 `~/.chilleast/session.json` |
| `getString` / `setString` / `remove` | `Future<...>` | 异步键值读写与删除 |
| `flush` | `Future<void> flush()` | 立即刷盘，防止防抖窗口（默认 250ms）内进程退出丢失数据 |
| `clear` | `Future<void> clear()` | 清空内存与磁盘文件 |

### 3.2 `TieredCredentialSource` 与 `ReadOnlyCredentialStore`

按 `CLI 参数 -> 环境变量 (CHILLEAST_USERNAME / CHILLEAST_PASSWORD) -> 系统 Keyring` 顺序解析凭据，并通过 `ReadOnlyCredentialStore` 防止明文凭据写入磁盘。

```dart
final source = TieredCredentialSource(
  cli: const CampusCredentials(username: '202300000000', password: 'secret'),
  keyring: const CommandKeyringReader(service: 'chilleast', account: 'default'),
);

final ResolvedCredentials? resolved = await source.resolve();
final CredentialStore credStore = ReadOnlyCredentialStore(resolved?.credentials);
```

---

## 4. 会话管理：`CampusSessionManager`

通过 `api.sessionManager` 访问。内置 **Singleflight** 并发去重机制：同一时刻多个并发请求触发重登或换票时，仅执行一次上游认证请求。

### 4.1 `loginWithCredentials`

显式使用学号与密码执行统一认证（CAS/CIMS）与融合门户登录。

```dart
Future<AuthLoginResult> loginWithCredentials(
  String username,
  String password, {
  bool saveCredentials = true,
  void Function(String message)? onProgress,
})
```

- **返回值 `AuthLoginResult`**：
  - `cookieJar` (`CampusCookieJar`)：包含登录态的 Cookie 池
  - `identity` (`PortalIdentity?`)：门户身份（`username`、`realName`、`userId`）
  - `requestCount` (`int`)：握手总请求跳数
  - `elapsed` (`Duration`)：总耗时
- **可能抛出**：`AuthException`（账密错误/空凭据/需要验证码）、`NetworkFailureException`。

### 4.2 `ensureAuthenticated`

```dart
Future<AuthLoginResult> ensureAuthenticated({
  bool force = false,
  void Function(String message)? onProgress,
})
```

- **行为**：当 `force == false` 时优先复用内存或 `KeyValueStore` 恢复的 Cookie；若无有效 Cookie 或超出 `sessionTtl`，则从 `CredentialStore` 读取凭据执行静默登录。

### 4.3 `runWithSession`

```dart
Future<T> runWithSession<T>(
  Future<T> Function(CampusHttpClient client) action, {
  bool retryOnSessionExpired = true,
})
```

- **行为**：在已认证的 `httpClient` 上下文中执行 `action`；若抛出 `SessionExpiredException` 且 `retryOnSessionExpired == true`，自动强制重登并重试一次，结束后自动持久化 Cookie。

### 4.4 `ensureSubsystemSession`

```dart
Future<void> ensureSubsystemSession({
  required Uri serviceUri,
  required String expectedHost,
  String? sessionCookieName,
  List<String> upgradeInsecureHosts = const [],
  Uri? referer,
  int maxHops = 10,
})
```

- **行为**：按 `expectedHost` 去重并发请求，使用有效 TGC 通过 CAS 票据换取子系统本地会话。

### 4.5 `getYdjwxtToken`

```dart
Future<String> getYdjwxtToken({bool forceRefresh = false})
```

- **行为**：获取并缓存移动教务系统（YDJWXT）OAuth JWT Token；传 `forceRefresh: true` 时强制刷新。

### 4.6 完整调用样例

```dart
final session = api.sessionManager;

final res = await session.loginWithCredentials(
  '202300000000',
  'your_password',
  onProgress: (stage) => print(stage),
);
print('已登录: ${res.identity?.realName} (${res.identity?.username})');

// 换取学工系统会话
await session.ensureSubsystemSession(
  serviceUri: Uri.parse('https://xgxt.hunau.edu.cn/'),
  expectedHost: 'xgxt.hunau.edu.cn',
);

// 获取移动教务 Token
final jwt = await session.getYdjwxtToken();
print('YDJWXT Token 长度: ${jwt.length}');
```

---

## 5. 异常处理体系：`CampusException`

所有异常均实现 `Exception` 并携带 `message`、`code`、`cause`、`stackTrace`：

| 异常类 | 触发场景 | 典型处理建议 |
| --- | --- | --- |
| `AuthException` | 账号或密码错误、空凭据、触发验证码、重定向到非信任域名 | 提示用户核对账密或稍后重试 |
| `SessionExpiredException` | 会话过期且自动重登未能恢复 | 引导用户重新登录 |
| `AuthorizationException` | 缺少必要授权上下文（如一卡通 `openid` 或 `idserial`） | 先触发 `campusCard.fetchRechargeInfo()` |
| `UpstreamChangedException` | 学校上游 HTML/JSON 结构发生变化导致解析失败 | 上报日志并提示客户端升级 |
| `NetworkFailureException` | DNS、TLS、超时或连接中断 | 提示检查网络或校园网连接 |
| `CloudiskBackupNotFoundException` | 云盘根目录无 `chilleast-backup-*.json` / `chilleast-modern-*.json` | 作为“首次使用/未同步”的正常分支兜底 |
| `CampusException` | 通用业务错误基类（如服务端返回业务错误提示） | 直接向用户展示 `e.message` |

```dart
try {
  await api.scores.fetchSemesterList();
} on AuthException catch (e) {
  print('认证失败 [${e.code}]: ${e.message}');
} on SessionExpiredException catch (e) {
  print('会话已失效: ${e.message}');
} on NetworkFailureException catch (e) {
  print('网络请求失败: ${e.message}');
} on CampusException catch (e) {
  print('业务异常: ${e.message}');
}
```
