<p align="center">
  <img src="assets/icon/comicReader.png" alt="" width="80">
</p>

<h1 align="center">Comic Reader</h1>

<p align="center">
  本地优先的开源漫画阅读器<br>
  Windows · macOS · iOS · Android
</p>

<p align="center">
  <a href="docs/development.md#项目演示"><strong>本地生成宣传片</strong></a> ·
  <a href="#快速开始">快速开始</a> ·
  <a href="docs/requirements.md">功能与平台支持</a> ·
  <a href="https://github.com/doweinide/comic-reader/issues">反馈问题</a>
</p>

![桌面书架中，《海风来信》停在第一话第 10 页，下方是 8 本漫画和杂志的封面及阅读进度](docs/media/shelf.jpg)

## 只记得一句台词，也能找到那一页

上次读到第 10 页，想找的却是那句「下一站，就是海。」在书库里[搜索「海」](docs/media/search.jpg)，书名和已识别的台词会分开列出。点中台词，直接回到第 15 页。喜欢海边驶过的列车，也喜欢风里扬起的红围巾？在同一页框选两次，就能把它们存成两条书签，分别写下笔记。

<p align="center">
  <img src="docs/media/mobile.jpg" width="31%" alt="窄屏书架，显示续读入口和全书进度">
  &nbsp;
  <img src="docs/media/reader.jpg" width="31%" alt="从台词命中打开《海风来信》第 15 页">
  &nbsp;
  <img src="docs/media/bookmarks.jpg" width="31%" alt="深色模式下的书签瀑布流，同一页有两条独立分镜笔记">
</p>

*封面选自 David Revoy 的《Pepper & Carrot》、Godai 的《Manga Rider》和两本日本老刊，详见[封面来源与许可](docs/development.md#演示封面)。虚构的《海风来信》使用 AI 生成插画。界面由 Flutter 组件测试渲染，台词索引、角色分组和联网数据均为演示数据。*

| 想做什么 | 在 Comic Reader 里怎么做 |
| --- | --- |
| 整理本地漫画 | 导入 ZIP / CBZ、未压缩的 TAR / CBT，或扫描图片目录。用收藏夹和标签归类。 |
| 按自己的习惯读 | 切换单页、双页、自动双页或连续滚动。支持从右向左翻页，也能保存长图中的阅读位置。 |
| 找回某个画面 | 按颜色筛选原页，搜索已识别的对白，或从角色相册查看人物出场页。 |
| 换设备接着读 | 在同一局域网配对，选择同步进度、书签、收藏或漫画文件，无需中心服务器。 |
| 在线找书和追更 | 从书架「＋ → 在线漫画」搜索多个来源，加入追更，批量下载章节。已下载的完整章节可离线阅读。 |
| 连接自建书库 | 在「漫画源」中添加 Komga、Kavita 或 WebDAV，启用后可按书名搜索。 |
| 按卷下载 BT 资源 | 「在线漫画 → BT」连接 [qBittorrent](docs/development.md#bt-漫画)。通过已启用的插件搜索授权资源，也可以粘贴磁力链接或打开种子。图片卷首张下载完成即可边下边读，压缩包需整卷完成。 |

## 快速开始

安装 Flutter，确认自带的 Dart SDK 满足 [pubspec.yaml](pubspec.yaml) 中的 `^3.12.2`。以 macOS 为例，在终端运行以下命令。

```bash
git clone https://github.com/doweinide/comic-reader.git
cd comic-reader
flutter pub get
flutter run -d macos
```

其他平台可用 `flutter devices` 查看设备，再把 `macos` 换成设备 ID。启动后点书架右上角的 **＋ → 导入漫画文件**，选取自己的 CBZ 文件。导入会复制到当前书库，点封面中央的阅读按钮即可开始。演示漫画仅用于测试，不会写入你的书库。

桌面端按住鼠标右键拖动即可框选分镜。手机默认双击后拖动，或长按 1.5 秒再拖动。松开后在编辑器中保存书签。

## 参与开发

```bash
flutter test test/showcase_test.dart
flutter analyze
flutter test
```

- [开发注意事项](docs/development.md)包含[平台构建](docs/development.md#平台与构建)、[验证入口](docs/development.md#验证入口)和[截图与宣传片生成方法](docs/development.md#项目演示)。
- [需求与实现状态](docs/requirements.md)列出功能边界和待验收项。提交改动前请阅读[协作规则](AGENTS.md)。
- [提交问题](https://github.com/doweinide/comic-reader/issues)时请注明设备、系统版本、文件格式和复现步骤，遮盖私人书目、路径和账号信息。

源码采用 [GPL-3.0-only](LICENSE) 许可。第三方组件与数据保留各自的许可声明。
