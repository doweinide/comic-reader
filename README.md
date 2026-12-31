<p align="center">
  <img src="assets/icon/comicReader.png" alt="" width="80">
</p>

<h1 align="center">Comic Reader</h1>

<p align="center">
  本地优先的开源漫画阅读器，支持 Windows、macOS、iOS 和 Android。<br>
  框选喜欢的分镜，用一句台词或一种颜色找回原页，在另一台设备上接着读。
</p>

<p align="center">
  <a href="#框选分镜"><strong>框选演示</strong></a> ·
  <a href="#阅读模式">阅读模式</a> ·
  <a href="#布局与缩放">布局与缩放</a> ·
  <a href="#找回原页">找回原页</a> ·
  <a href="docs/development.md#项目演示">生成宣传片</a> ·
  <a href="#快速开始">快速开始</a> ·
  <a href="docs/requirements.md">功能与平台支持</a>
</p>

![《幻影之血》桌面详情，左侧为章节目录，右侧为 10 张不同宽高比的书签](docs/media/detail.jpg)

《JOJO 的奇妙冒险》第一部《幻影之血》，读到第 **375 / 848** 页。右侧的 10 张书签按选区比例排成瀑布流，点一张就能回到那一格。

## 框选分镜

第 375 页里，想同时收藏乔纳森的「JOJO 立」和上方的对白？分别框选两次，就能在同一页存下两条书签，各自调整范围、写笔记。

<p align="center">
  <img src="docs/media/selection.gif" width="50%" alt="按住鼠标右键，从左上向右下框住乔纳森的动作，松开进入书签编辑器">
  <img src="docs/media/bookmarks.jpg" width="21%" alt="书签瀑布流中，同一页的人物和对白分别保存了笔记">
  <img src="docs/media/bookmark-grid.jpg" width="21%" alt="切换为等宽方格后，两个选区仍完整显示">
</p>

- **桌面**按住鼠标右键拖出选区。连续滚动时，保持右键按下并滚动滚轮，就能把屏幕外的画面一起选进来。
- **手机**默认双击，第二次按下时直接拖动。也可以原地按住 1.5 秒再拖动，或三指下滑进入框选模式。
- **松手后**拖动边角微调范围，填写注释，点「保存书签」。双页模式可以跨过中缝，连续滚动时拖到视口边缘可以跨页。

[查看框选原图](tool/showcase/frames/selection.jpg) · [查看书签编辑器](tool/showcase/frames/editor.jpg)

## 阅读模式

<p align="center">
  <img src="docs/media/reader.jpg" width="24%" alt="手机单页阅读，显示第 375 页及右下角页码">
  &nbsp;
  <img src="tool/showcase/frames/spread.jpg" width="69%" alt="宽屏双页阅读，示例内页与封面并排显示">
</p>

读单行本时可以选**单页、双页或自动双页**，日漫画册可从右向左翻。看长条漫画时切到**连续滚动**，按宽度适配，放大后仍能上下阅读、左右平移。

想跳过读过的部分，打开「目录与页面总览」，在瀑布流或网格中点缩略图直达原页。浏览总览时，阅读进度保持在原处。

## 布局与缩放

![桌面书架，顶部可继续阅读《幻影之血》，下方按封面浏览漫画和杂志](docs/media/shelf.jpg)

在书架打开「显示设置」。同一批书，**网格**方便看封面，**紧凑网格**能在一屏放下更多书，**列表**便于逐行查看书名和阅读进度。

<p align="center">
  <img src="docs/media/mobile.jpg" width="31%" alt="默认网格，每行三本漫画">
  &nbsp;
  <img src="docs/media/shelf-compact.jpg" width="31%" alt="相同宽度下，紧凑网格每行四本漫画">
  &nbsp;
  <img src="docs/media/shelf-list.jpg" width="31%" alt="列表逐行显示封面、标题、进度百分比和收藏状态">
</p>

### 列表里的封面也能放大

在「缩略图大小」中拖动滑杆，或用 **− / ＋** 逐级调整。左图是缩放面板，右图是把上方列表的封面放大到两倍后的效果。行高也随之增加。

<p align="center">
  <img src="docs/media/shelf-zoom.jpg" width="35%" alt="列表的显示设置，包含缩略图大小滑杆、悬停预览和收藏夹分组">
  &nbsp;
  <img src="docs/media/shelf-list-large.jpg" width="35%" alt="同一列表放大到两倍，封面和行高随之增大">
</p>

手机用双指捏合，macOS 用 **Option + 滚轮**，Windows 用 **Ctrl + 滚轮**。这些默认操作既可调整缩略图大小，也能在阅读时缩放漫画画面。桌面键位可在「设置 → 快捷键」修改。

书签与页面总览可在瀑布流和网格之间切换。网格开启「自动填满宽度」后，窗口变宽或缩小时会重新分配列宽。书架、书签、搜页和阅读器总览分别记住显示偏好。桌面还可以开启「悬停放大预览」，把指针停在缩略图上查看细节。

## 找回原页

<p align="center">
  <img src="docs/media/search.jpg" width="31%" alt="搜索「骨折」，显示《幻影之血》的台词和页码">
  &nbsp;
  <img src="tool/showcase/frames/blue.jpg" width="31%" alt="搜页按蓝色筛选漫画原页">
  &nbsp;
  <img src="tool/showcase/frames/album.jpg" width="31%" alt="角色相册展示已归组的人物画面">
</p>

- **记得一句话**，搜索「骨折」就能找到「原本是複雜骨折的手」，点结果直接打开第 375 页。
- **只记得一片蓝色**，在「搜页」点[色环](tool/showcase/frames/picker.jpg)，从已建立颜色索引的漫画页里筛选。
- **只记得人物**，打开角色相册，按已归组的角色查看出场画面。

## 书库与跨设备阅读

导入PDF、图片型 EPUB、ZIP/CBZ、RAR/CBR、7Z/CB7、TAR/CBT 和压缩 TAR，或扫描本地图片目录。用收藏夹和标签归类，在同一局域网配对设备，按需同步进度、书签、收藏和漫画文件，无需中心服务器。

<details>
<summary><strong>在线漫画</strong> · 多源搜索、追更与离线下载</summary>

从书架「＋ → 在线漫画」搜索，进入目录后加入追更，或选择多个章节下载。完整下载的章节可离线阅读。在[漫画源](tool/showcase/frames/sources.jpg)中还可以连接 Komga、Kavita 和 WebDAV。

<p align="center">
  <img src="tool/showcase/frames/online.jpg" width="31%" alt="多来源漫画搜索结果">
  <img src="tool/showcase/frames/chapters.jpg" width="31%" alt="追更和章节目录">
  <img src="tool/showcase/frames/download.jpg" width="31%" alt="勾选多个章节离线下载">
</p>
</details>

<details>
<summary><strong>局域网同步</strong> · 配对设备与同步范围</summary>

<p align="center">
  <img src="tool/showcase/frames/sync.jpg" width="36%" alt="同步中心的两台在线设备">
  <img src="tool/showcase/frames/sync-options.jpg" width="36%" alt="同步选项和可选的数据范围">
</p>
</details>

<details>
<summary><strong>BT 漫画</strong> · 搜索、选卷与边下边读</summary>

在「在线漫画 → BT」连接 [qBittorrent](docs/development.md#bt-漫画)，通过已启用的插件搜索授权资源，也可粘贴磁力链接或打开种子。图片卷首张下载完成即可开始阅读，压缩包需整卷完成。

<p align="center">
  <img src="tool/showcase/frames/bt-search.jpg" width="31%" alt="搜索授权漫画资源">
  <img src="tool/showcase/frames/bt-select.jpg" width="31%" alt="选择要下载的图片卷">
  <img src="tool/showcase/frames/bt-task.jpg" width="31%" alt="首张图片就绪后可开始阅读">
</p>
</details>

*演示画面由 Flutter 组件测试渲染。台词索引、角色分组、联网服务和设备均使用演示数据。《幻影之血》（荒木飞吕彦／集英社）的封面、内页与书签选区来自本地示例。其他封面选自 David Revoy 的《Pepper & Carrot》、Godai 的《Manga Rider》和两本日本老刊，详见[封面来源与许可](docs/development.md#演示封面)。*

## 快速开始

安装 Flutter，确认自带的 Dart SDK 满足 [pubspec.yaml](pubspec.yaml) 中的 `^3.12.2`。以 macOS 为例，在终端运行以下命令。

```bash
git clone https://github.com/doweinide/comic-reader.git
cd comic-reader
flutter pub get
flutter run -d macos
```

其他平台可用 `flutter devices` 查看设备，再把 `macos` 换成设备 ID。启动后点书架右上角的 **＋ → 导入漫画文件**，选取自己的 CBZ 文件。导入会复制到当前书库，点封面中央的阅读按钮即可开始。演示漫画仅用于测试，不会写入你的书库。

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
