# Comic Reader

Comic Reader 是一款用 Flutter 构建的本地优先漫画阅读器，面向 Windows、macOS、iOS 和 Android。你可以直接打开本地书库，用书签保存喜欢的分镜，也可以凭一句台词或一种颜色找回某一页。

- **阅读与收藏**：支持图片目录、ZIP/CBZ 和未压缩的 TAR/CBT。可为同一页的不同区域添加书签，也能跨页框选。
- **内容检索**：按已识别的台词、页面颜色查找原页，在角色相册中浏览人物出场记录。
- **跨设备阅读**：在局域网内选择同步阅读进度、书签、收藏或漫画文件，无需中心服务器。
- **在线书库**：连接 Komga 或 WebDAV，按来源查找漫画，下载章节后离线阅读。

项目在 [doweinide/comic-reader](https://github.com/doweinide/comic-reader) 的 `main` 分支维护。欢迎通过 [Issues](https://github.com/doweinide/comic-reader/issues) 反馈问题。提交截图或日志前请遮盖私人书库内容、路径和账号信息。

## 快速开始

安装 Flutter，确保其自带的 Dart SDK 满足 [pubspec.yaml](pubspec.yaml) 的版本要求。以 macOS 为例：

```bash
git clone https://github.com/doweinide/comic-reader.git
cd comic-reader
flutter pub get
flutter run -d macos
```

其他平台可用 `flutter devices` 查看设备，再把 `macos` 换成对应的设备 ID。Apple 平台签名和正式构建请参考[平台与构建](docs/development.md#平台与构建)。

## 项目文档

- [需求与实现状态](docs/requirements.md)列出了功能范围、平台差异和待验收项。
- [开发注意事项](docs/development.md)介绍了模块边界、代码生成、测试和发布流程。
- [协作规则](AGENTS.md)说明了修改代码时的文档与验证要求。

项目源代码采用 [GPL-3.0-only](LICENSE) 许可。第三方组件与数据保留各自的许可声明。
