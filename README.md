# Comic Reader

本地优先的漫画管理与阅读器，目标平台为 Windows、macOS、iOS、Android。支持图片目录、ZIP/CBZ 阅读，通过局域网同步阅读进度、收藏等元数据与漫画文件。

项目源代码采用 [GPL-3.0-only](LICENSE) 许可。第三方组件与数据保留各自的许可声明。

## 项目文档

- [需求与实现状态](docs/requirements.md)：功能范围、已具备能力与未完成项。
- [开发注意事项](docs/development.md)：技术栈、模块边界、数据与平台约束、验证和构建方法。
- [AGENTS.md](AGENTS.md)：修改前必读和每次变更同步文档的规则。

## 快速开始

需要 Flutter，以及满足 [pubspec.yaml](pubspec.yaml) 约束的 Dart SDK。

```bash
flutter pub get
flutter run -d macos
```

按本机目标平台调整运行设备。常规检查：

```bash
flutter analyze
flutter test
```

修改 Drift 定义后重新生成代码：

```bash
dart run build_runner build --delete-conflicting-outputs
```

签名、平台权限和发布构建见[开发注意事项](docs/development.md)。功能是否实现或完成验收，以需求文档为准。
