# chilleast_core SDK 文档索引

`chilleast_core` 是湖南农业大学校园服务纯 Dart SDK，通过组合根 `CampusApi`（直连模式）或 `ServerCampusApi`（代理转发模式）统一暴露认证会话管理与全部 19 个业务网关。

## 章节导航

| 章节 | 文件 | 涵盖内容 |
| --- | --- | --- |
| **01. 启动与认证** | [01_bootstrap_and_auth.md](01_bootstrap_and_auth.md) | `CampusApi`、`ServerCampusApi`、`FileKeyValueStore`、`TieredCredentialSource`、`CampusSessionManager`、`CampusException` |
| **02. 教务与学习** | [02_academic.md](02_academic.md) | `TimetableGateway`、`ScoreGateway`、`ExamGateway`、`ClassroomGateway`、`HomeworkGateway`、`NoticeGateway` |
| **03. 图书馆** | [03_library.md](03_library.md) | `LibraryGateway`（座位预约）、`LibraryBookGateway`（OPAC 馆藏与借阅） |
| **04. 云盘与数据同步** | [04_cloudisk_and_sync.md](04_cloudisk_and_sync.md) | `CloudiskGateway`、`CloudiskBackupGateway`、`TimetableRulesGateway` |
| **05. 校园生活** | [05_campus_life.md](05_campus_life.md) | `CampusCardGateway`、`TransactionGateway`、`DormitoryGateway`、`ElectricityGateway`、`MockElectricityGateway`、`HotWaterGateway` |
| **06. 校务服务** | [06_campus_services.md](06_campus_services.md) | `SunshineGateway`、`RepairGateway`、`LeaveGateway`、`QuestionnaireGateway` |
| **07. 工具与加解密** | [07_utils_and_crypto.md](07_utils_and_crypto.md) | `SemesterUtils`、`DkywCrypto` |
