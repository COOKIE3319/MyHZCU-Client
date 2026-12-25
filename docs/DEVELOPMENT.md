# MyHZCU客户端开发者文档

## 本地开发

从 GitHub 克隆 `MyHZCU-Client`，在仓库根目录运行下面的命令。CI 使用 Flutter 3.50.1，Dart 和依赖版本随 Flutter SDK 与 `pubspec.lock` 固定。

```sh
flutter pub get --enforce-lockfile
flutter run -d chrome
```

- `lib/src/app/` 包含应用外壳、响应式导航、`go_router` 路由、Material 3 主题与一级页分发。
- `lib/src/core/` 包含跨模块基础能力（`auth/` 统一身份认证与门户会话、`cjgl/` 场景管理免登与接口签名、`jw/` 正方教务会话与协议客户端、`profile/` 加密共享学生档案、`debug/` 开发者模式与悬浮调试器）。
- `lib/src/features/` 按业务模块隔离功能代码（`academic/`、`schedule/`、`services/`、`yimatong/`、`user_info/`、`dorm_lock/`、`course_leave/`、`settings/`），新增校园服务统一放入本目录。
- `assets/images/` 按模块分目录存放资源（`brand/`、`yimatong/`），在 `pubspec.yaml` 中按目录声明。
- `test/` 镜像 `lib/src/` 结构（`app/`、`core/`、`features/`），包含单元测试与 Widget 测试。
- Android 构建使用 JDK 17、API 36、Build Tools 36.0.0 和 NDK 28.2.13676358。设置 `ANDROID_HOME` 后运行 `flutter build apk --release`。
- iOS 构建需要 Xcode。使用 `flutter build ipa --release --no-codesign` 生成归档。真机开发调试可通过 Xcode 的 Signing & Capabilities 选择自己的开发团队。

## 功能开发与合并

1. 从最新的 `main` 创建功能或修复分支，例如 `feat/timetable`。
2. 提交前运行格式检查、静态分析和测试。
3. 推送分支并向 `main` 提 PR，确认 `Build client` 的 Web 检查通过后合并。Android 和 iOS 的构建结果仍可在同一次 Actions 运行中查看。
4. 合并后的构建结果可在对应 Actions 运行的 **Artifacts** 区域下载。版本号在准备发版时统一更新。

`main` 已启用分支保护。GitHub 要求通过 PR 合并并通过 Web 检查，单人维护时可以自己合并。

```sh
git switch main
git pull --ff-only
git switch -c feat/timetable
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
```

## 候选版

1. 为发版准备一个 PR，在 `pubspec.yaml` 更新 `version: X.Y.Z+N`。每次准备新的可分发构建时递增构建号 `N`。
2. 从已经合并到 `main` 的目标提交打候选标签，标签里的 `X.Y.Z` 必须与 `pubspec.yaml` 一致。
3. `Release client` 跑完三端后会创建一个 GitHub Pre-release，附带 Web ZIP、测试签名 APK、未签名 IPA 和 SHA-256 校验清单。
4. 在浏览器和真机验收。iPhone 试装时用 Xcode 对这一提交做开发签名。若发现问题，提交修复并发 `rc.2`，保留上一轮标签以便追溯。

```sh
git switch main
git pull --ff-only
git tag -a v0.2.0-rc.1 -m 'MyHZCU 0.2.0 release candidate 1'
git push origin v0.2.0-rc.1
```

也可从仓库主分支在 Actions 手动运行 `Release client`，输入候选标签格式。此方式会验证当前提交的版本并试跑打包，结果留在 Actions。

## 正式版

完成真机验收后，用正式标签指向**已发布候选版的同一提交**。正式工作流会校验候选版、版本号和签名凭据，构建三端，并验证两个移动端的签名。全部成功后才创建正式 GitHub Release。

```sh
git fetch origin --tags
git tag -a v0.2.0 'v0.2.0-rc.1^{commit}' -m 'MyHZCU 0.2.0'
git push origin v0.2.0
```

正式版附带 Web 静态 ZIP、签名 APK、签名 IPA 和 `SHA256SUMS.txt`。iOS 采用 Ad Hoc 分发，安装范围为描述文件登记的设备。应用商店分发和 Web 线上部署各自走对应渠道。

### 正式签名凭据

由维护者在仓库 **Settings → Secrets and variables → Actions** 配置以下 Secrets。证书和密钥文件留在本地安全位置，仓库只管理 Secret 名称。

| Secret | 内容 |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | Android 正式签名 keystore 的 Base64 |
| `ANDROID_KEYSTORE_PASSWORD` | keystore 密码 |
| `ANDROID_KEY_ALIAS` | 签名密钥别名 |
| `ANDROID_KEY_PASSWORD` | 签名密钥密码 |
| `IOS_CERTIFICATE_BASE64` | 带私钥的 Apple Distribution `.p12` 文件的 Base64 |
| `IOS_CERTIFICATE_PASSWORD` | `.p12` 文件密码 |
| `IOS_PROVISIONING_PROFILE_BASE64` | 匹配 `app.myhzcu.myHzcu` 和目标设备的 Ad Hoc 描述文件的 Base64 |

工作流在临时 runner 上用凭据签名。缺少凭据时，正式版会在构建前停止，候选版构建仍可运行。构建或配置问题修复后，可在失败的 Actions 运行中重跑。代码发生变化时，发新的候选标签并重新验收。
