# 家庭库存 Home Inventory

面向 Android 的 Flutter 家庭库存应用，一个 NFC 标签代表一件独立物品，仓库可选绑定 NFC 标签。

支持规划中的两种登记流程：

- 扫描物品 → 选择出库或入库 → 选择已有仓库 → 确认登记。
- 扫描仓库 → 选择出库或入库 → 扫描物品 → 确认登记。

本地优先，规划支持远端、局域网、手机之间的网络及蓝牙同步。双方 `homeID` 一致即可交换数据，最后更新时间较新的版本默认生效，并保存更新历史和冲突。

## 当前状态

应用已接入 SQLite：仓库、物品和家庭名称重启后保留。仓库和物品支持多图片及首图预览；物品可直接选择分类和子标签，并按仓库、分类及子标签组合筛选。通过“设置 → 修改分类和标签”管理“分类 → 父标签 → 子标签”；父标签仅作分组，删除需两次确认并级联清除下级标签及物品关联，保留物品。在“设置 → 添加测试数据”中可添加一次样品进行验证，操作见 [SQLite 接入说明](docs/sqlite-storage.md)。

NFC 已支持前台默认监听、空标签写入 UUID、按仓库/物品/未定义展示、未绑定物品筛选及按物品 UUID 快速绑定；覆盖已有标签需确认，写后验证成功再保存关联，见 [NFC 使用说明](docs/nfc.md)。同步及真实硬件读写验收尚未完成。

详细任务与验收标准见 [开发计划](docs/development-plan.md)，初始环境检查结果见 [初始化验证](docs/initial-validation.md)。

## 开发

初始化环境：Flutter 3.44.8 stable / Dart 3.12.2。安装 Android SDK，并按提示手动接受所需许可：

```sh
flutter doctor -v
flutter doctor --android-licenses
flutter pub get
flutter analyze
flutter test
flutter run -d <android-device-id>
flutter build apk --debug
```

使用 `flutter devices` 查看设备 ID。NFC 和蓝牙必须在真实 Android 设备上验收。

## 代码组织

```text
lib/
  main.dart                         # 启动入口
  app.dart                          # 应用与主题
  presentation/                    # 四菜单外壳与预览状态
  features/inventory/presentation/  # 家与累计统计
  features/catalog/presentation/    # 仓库和物品管理表单
  features/settings/presentation/   # 设置页面
test/                               # 自动化测试
docs/                               # 开发计划与验证记录
android/                            # Android 宿主
```

数据库、同步协议、设备接入按阶段引入；不在初始化阶段创建空实现。Android application ID 暂为 Flutter 模板值 `com.example.home_inventory`，正式分发前需确定应用标识及签名。
