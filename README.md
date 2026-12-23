# 笔里哔哩（BiliPocket）

运行在 PenMods 上的哔哩哔哩插件，适用于**有道词典笔 2 代（YDP02X，`320×170`）**与**有道词典笔 3 代（YDP03X，`800×254`）**。

## 功能

- 浏览推荐、热门、排行榜和每周必看，搜索视频。
- 查看视频详情、分 P、合集和 UP 主页。
- 播放视频或音频，支持清晰度选择、字幕、续播与播放线路测速切换。
- 浏览评论、回复和动态，未登录可查看部分热门评论，支持评论点赞与点击头像进入用户主页。
- 扫码（支持点击放大）或浏览器短信登录，查看收藏、稍后再看和观看历史。
- 缓存视频或音频，支持暂停、断点续传、详情页进度与重试、本地播放及删除本地文件。

## 安装与更新

1. 从 [Releases](https://github.com/Haikure/BiliPocket/releases) 下载 `bili_plugin.zip`。
2. 解压，将其中的 `bili_plugin` 文件夹放到设备的 `/userdisk/PenMods/plugins/` 下。
3. 在 PenMods 插件管理中启用「笔里哔哩」。

安装后的目录应为：

```text
/userdisk/PenMods/plugins/bili_plugin/
├── libbili_plugin.so
├── qml/
├── metadata.json
└── icon.png
```

更新时先退出插件，覆盖安装文件后重新打开。保留原目录中的 `cookies.json` 和 `.downloads/`，以保留登录信息与下载进度；从 `v1.x` 升级后可删除原目录中不再使用的 `server` 和 `bili-sms` 可执行文件。

## 使用

### 登录

在「我的」中点击登录，使用手机哔哩哔哩扫码（可点击二维码放大），或在同 Wi-Fi 下通过手机浏览器打开页面显示的本地地址完成短信登录。可用画质和字幕取决于视频及账号权限。

### 播放与设置

默认调用设备上的 mpv。可在「我的 → 设置 → 偏好设置」开启「使用嵌入播放器」，在插件内暂停、拖动进度、长按倍速和缩放。

「优先使用MP4流」会在 MP4 不可用时回退到 DASH。字幕样式和默认字幕可在设置中调整。

### 缓存

- 在视频详情页短按下载按钮添加任务；按钮会实时显示下载进度、暂停、失败重试与「已下载」状态，暂停或失败时点击可直接继续或重试。长按打开缓存；也可从「我的 → 缓存」进入。
- 点击未完成任务可暂停或继续，失败任务可点击重试；未完成任务左滑可移出队列。
- 已完成任务点击可播放本地文件；左滑可选择仅「移出」记录，或「删文件」连同本地音视频与字幕文件一并删除。
- 「全部暂停」后，新任务只排队；「全部开始」恢复下载。退出缓存页不会停止下载，重启后可继续未完成任务。
- 「清除完成」只移除已完成记录，保留本地文件与未完成任务。

视频、音频和字幕保存在 `/userdisk/Music/bili/`。仅移出队列或清除完成记录不会删除已保存的文件。

### 播放线路

在「我的 → 设置 → 播放线路」选择线路或测速。默认自动选择；播放卡顿时可尝试其他线路，设置在下次打开视频时生效。

启动缓冲越少，起播越快，弱网下也更容易卡顿。嵌入播放器遇到网络异常时会尝试换线续播。

## 自行构建

<details>
<summary>展开构建与打包步骤</summary>

需要 Linux、[xmake](https://xmake.io/)、Zig 交叉工具链和 [ARM64 Qt 5.15.2](https://github.com/Redbeanw44602/aarch64-linux-qt-5.15.2)。将下面的 Qt 路径替换为实际 SDK 路径：

```bash
xmake f -c -p linux -a arm64-v8a -m release \
  --toolchain=zigcc \
  --cross=aarch64-linux-gnu.2.27 \
  --qt="/path/to/qt" -y

./package.sh
```

打包脚本会编译插件，并在项目根目录生成 `bili_plugin.zip`。

</details>

`go_server/` 保留旧版服务端源码供参考，不参与当前插件的构建、打包和运行。

## 使用须知

- 嵌入播放需要 PenMods 提供播放器组件；外部播放需要设备上已安装 mpv。
- 登录信息保存在设备本地，请妥善保管设备和账号。
- 本项目仅供学习和测试，请遵守平台规则和内容版权要求。

## 致谢

- [Lyrecoul](https://github.com/Lyrecoul)：提供初始框架。
- [SocialSisterYi / bilibili-API-collect](https://github.com/SocialSisterYi/bilibili-API-collect)：接口资料。
- [bggRGjQaUbCoE / PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus)：部分接口与交互参考。
