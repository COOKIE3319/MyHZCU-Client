# MyHZCU客户端

Flutter 客户端，使用官方 `material_ui` 实现 Material 3，并采用 Riverpod 和 `go_router`。五个一级页面的占位内容由客户端本地提供。

在本目录使用 Flutter 3.47 或更新的稳定版 SDK 运行以下命令。项目依赖要求 Dart 3.13 或更新的 3.x 版本。

```sh
flutter pub get
flutter run -d chrome
```

```sh
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
flutter build web
```

在不足 600 个逻辑像素的窗口使用底部导航，600 到 839 使用导航轨道，840 及以上使用固定侧栏。在「我的 → 设置 → 页面与显示」可以切换深浅模式和主题色，偏好会保存在设备上。

平台项目生成时采用 `app.myhzcu` 作为应用标识前缀，应用图标使用 Flutter 模板资产。

## GitHub Actions

推送到 `main`、发起面向 `main` 的 PR，或在 Actions 手动运行 `Build client`，都会并行构建三端。产物在对应运行的 **Artifacts** 区域下载，保留 14 天。

| 产物 | 内容 |
| --- | --- |
| `myhzcu-web` | Web 静态发布文件，解压后可用 HTTP 服务预览。 |
| `myhzcu-android` | Release APK，使用项目现有的测试签名配置。 |
| `myhzcu-ios-unsigned` | 未签名的 Release IPA，装到真机前需要匹配的 Apple 签名和描述文件。 |

Web 任务同时运行 Dart 格式检查、静态分析和 Widget 测试。三端使用固定的 Flutter 3.50.1 和项目锁定的 Dart 依赖。

功能规划见[项目规划](docs/PLAN.md)，日常分支、候选版、正式版及签名操作见[开发者文档](docs/DEVELOPMENT.md)。
