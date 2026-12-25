# MyHZCU 客户端

面向浙大城市学院在校生的 Flutter 跨平台客户端，使用官方 `material_ui` 实现 Material 3，状态管理与路由分别采用 Riverpod 和 `go_router`。

## 当前功能

- **多端自适应导航与主题**：首页、服务、社区、消息、我的五项导航（`< 600` 底部栏、`600–839` 导航轨道、`>= 840` 固定侧栏），支持深浅模式与主题色持久化。
- **统一身份认证（CAS）**：支持系统加密凭据存储、8 小时 TGT 静默续期与城院门户票据直通。
- **日程表与桌面小组件**：接入城院门户课表接口，支持真实时间轴与冲突分栏排版、自建日程、详情/编辑抽屉、首页横向日程卡片及 Android 桌面小组件。
- **一码通**：接入 `iappdd` → `iapp` 实时码接口，内置纯 Dart 3DES-ECB + CRC-16/CCITT-FALSE 编解码器，支持联网自动刷新、断网离线出码与卡片信息解码页。
- **我的信息**：通过 CAS 免登场景管理（`cjgl` / `cjh52`），展示基础信息与折叠画像分组、支持时段内编辑提交，并将基础学生档案加密持久化供其他服务复用。
- **寝室门锁**：使用共享学生档案手机号拉取并加密缓存宿舍门锁钥匙，首次开锁按需申请蓝牙权限，通过原生 BLE 通道完成离线一键开锁与自动关锁。
- **课程请假**：通过 CAS 免登场景管理（`cjgl` / `cjh52`），支持查看请假记录与审批流程、发起请假（选择在修文化课、上传请假凭证）、删除与手动销假，并打通日程表「快速请假」自动预填时段与匹配课程。
- **教务系统（考试安排 / 成绩查询 / 选课）**：通过 CAS 免登 `ijw.hzcu.edu.cn`，支持按学年学期查询考试安排（并在加载日程表时自动同步写入日程表）、查询成绩与加权绩点/分项成绩，以及分板块筛选课程、查看已选与 7×12 学期占用、手动选课与退课（不含自动抢课）。
- **内置开发者模式**：在「我的 → 设置 → 版本号」连续点击开启悬浮调试器，可查看日志、会话状态与可调配置。

## 目录结构

```text
├── assets/images/          # 静态图片资源（按模块分目录：brand / yimatong）
├── docs/                   # 规划文档（PLAN.md）、开发指南（DEVELOPMENT.md）与参考图
├── lib/
│   ├── main.dart           # 应用入口与本地偏好初始化
│   └── src/
│       ├── app/            # 外壳、响应式导航、路由、主题与一级页分发
│       ├── core/           # 跨模块基础能力（auth、cjgl、jw、profile、debug）
│       └── features/       # 独立业务模块（academic、schedule、services、yimatong、user_info、dorm_lock、course_leave、settings）
└── test/                   # 与 lib/src/ 镜像对应的单元测试与 Widget 测试
```

## 快速开始

在本目录使用 Flutter 3.47 或更新的稳定版 SDK 运行（依赖要求 Dart 3.13+）：

```sh
flutter pub get --enforce-lockfile
flutter run -d chrome
```

提交前检查：

```sh
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
flutter build web --release
```

## GitHub Actions

推送到 `main`、发起面向 `main` 的 PR，或在 Actions 手动运行 `Build client`，都会并行构建三端。产物在对应运行的 **Artifacts** 区域下载，保留 14 天。

| 产物 | 内容 |
| --- | --- |
| `myhzcu-web` | Web 静态发布文件，解压后可用 HTTP 服务预览。 |
| `myhzcu-android` | Release APK，使用项目现有的测试签名配置。 |
| `myhzcu-ios-unsigned` | 未签名的 Release IPA，装到真机前需要匹配的 Apple 签名和描述文件。 |

Web 任务同时运行 Dart 格式检查、静态分析和 Widget 测试。三端使用固定的 Flutter 3.50.1 和项目锁定的 Dart 依赖。

功能规划见[项目规划](docs/PLAN.md)，日常分支、候选版、正式版及签名操作见[开发者文档](docs/DEVELOPMENT.md)。
