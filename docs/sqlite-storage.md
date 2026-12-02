# SQLite 存储基础

本项目采用 SQLite + Drift。数据库入口为
`lib/data/local/app_database.dart`，默认数据库名为 `home_inventory`，
由 `drift_flutter` 在应用文档目录管理数据库文件。
原生存储方案支持 Android、Windows、Linux 和 macOS；当前仓库尚未创建
桌面平台工程，接入依赖不代表已经完成 PC 客户端。

## 当前接入范围

- 已加入运行依赖、代码生成工具、数据库连接入口和 schema version 1。
- 每个连接启用外键检查，支持注入内存或文件连接进行测试。
- 测试覆盖建库、关闭后重新打开以及事务失败回滚。
- 尚未创建业务表，也未替换现有页面的内存状态。应用启动目前不打开数据库。
  仓库删除、物品移动等业务规则仍以开发计划 P1 的待确认项为准。

业务落地时，由应用持有并关闭数据库实例，Repository 负责读写；
UI 不直接执行 SQL。业务变更、流水和同步变更记录必须在同一事务内提交。
新增表或修改已有结构时维护 schemaVersion 和明确的迁移步骤，
禁止通过删除数据库处理升级。

## 生成和验证

```sh
dart run build_runner build
flutter analyze
flutter test
```

生成的 `app_database.g.dart` 随源码维护。

## 后续 PC 查看客户端

如果使用 Flutter，可复用数据库和 Repository 层，但需要另外创建桌面工程、
实现桌面界面并进行平台验证。若使用其他技术，也可以使用相同的同步协议。
每台设备维护自己的本地数据库，通过开发计划中的版本化协议同步变更；
不通过网络共享或覆盖运行中的 SQLite 文件。PC 首版仅查看的权限应在
业务接口层明确实现，SQLite 的接入本身不决定客户端权限。

参考：[Drift 平台支持](https://drift.simonbinder.eu/platforms/)、
[Drift 初始化](https://drift.simonbinder.eu/setup/)。
