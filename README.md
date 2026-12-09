# chilleast_core

[自在东湖](https://github.com/SoilZhu/ChillEast) 的核心业务与协议层 SDK。

---

## 模块

| 模块 | 路径 | 说明 |
| --- | --- | --- |
| **认证与会话** | `lib/src/auth/` | CAS / 信息门户 / 超星通行证登录、子系统票据交换、共享 `CampusCookieJar` 及 Singleflight 会话管理（`CampusSessionManager`） |
| **运行入口** | `lib/src/bootstrap/` | 统一组合根 `CampusApi`、绑定共享 Cookie 池的 `SessionDio` 与纯 Dart 本地存储 `FileKeyValueStore` |
| **教务与学习** | `lib/src/contracts/`、`lib/src/services/` | 课表、成绩与学期、考试安排、空教室查询、作业及校园通知 |
| **图书馆** | `lib/src/contracts/`、`lib/src/services/` | 座位预约（选座、快速匹配、签到、退座）与 OPAC 馆藏检索 |
| **校园生活** | `lib/src/contracts/`、`lib/src/services/` | 校园卡信息与付款码、消费流水、宿舍信息、电费查询与充值 |
| **校务服务** | `lib/src/contracts/`、`lib/src/services/` | 阳光服务、后勤报修、学工请假与问卷 |
| **云盘与同步** | `lib/src/contracts/`、`lib/src/services/` | 超星云盘文件读写与双轨云备份同步（`CloudiskBackupGateway`） |

---

## 安装

在 `pubspec.yaml` 中通过 Git 依赖引入，建议锁定版本标签：

```yaml
dependencies:
  chilleast_core:
    git:
      url: <chilleast_core 仓库地址>
      ref: v0.1.0
```

在本地同时开发 `chilleast_core` 与上层应用时，可在上层项目的 `pubspec_overrides.yaml` 中配置本地路径覆盖：

```yaml
dependency_overrides:
  chilleast_core:
    path: ../chilleast_core
```

---

## 快速开始

```dart
import 'package:chilleast_core/chilleast_core.dart';

Future<void> main() async {
  final api = CampusApi(
    keyValueStore: myKeyValueStore,
    credentialStore: myCredentialStore,
    authGateway: HunauAuthGateway(
      clientFactory: (jar) => CampusHttpClient(cookieJar: jar),
    ),
  );

  await api.sessionManager.loginWithCredentials('学号', '密码');
  final timetable = await api.timetable.fetchSemesterTimetable();
}
```

---

## 开发与测试

```bash
dart pub get
dart analyze --fatal-infos
dart test
```

`test/fixtures/` 目录包含各上游接口的脱敏 HTML/JSON 样本与 Schema 校验规则，可用于回归测试及跨语言实现对齐。

---

## 接口契约与 SDK 文档

- **Dart SDK 开发文档**：[docs/sdk/README.md](docs/sdk/README.md)

面向外部服务端的 REST 接口规范：

- 总览索引：[docs/ts_server_contract.md](docs/ts_server_contract.md)
- 分域契约：[docs/contracts/](docs/contracts/)

---

## 开源协议与商标声明

- **源代码协议**：采用 [MIT License](LICENSE) 开源。
- **商标与名称限制**：MIT 协议仅授权源代码本身，**不授予**使用 **ChillEast**、**自在东湖** 等项目名称、Logo、标识或相关域名的权利。详见 [TRADEMARK.md](TRADEMARK.md)。
