# About Aloha

<p align="center">
  <img src="images/icon.png" width="128" alt="Aloha icon">
</p>

## 仓库简介（GitHub About 一行描述）

中文：

> Aloha — iOS 音乐播放器：映匣的音乐目录 + Coda 的沉浸界面，一份代码出真 IPA 与 Gnoix 插件。插件化音源解析、洛雪自定义源、网盘与服务器、桌面小组件、iPhone Duo 适配。

English:

> Aloha — an iOS music player: Yingxia's music catalog + Coda's immersive interface, one codebase shipping a real IPA and a Gnoix plugin. Plugin-based source parsing, Luoxue custom sources, cloud drives & servers, home-screen widgets, iPhone Duo support.

建议 Topics：`ios` `music-player` `swiftui` `youtube-music` `qq-music` `netease` `gnoix` `coda` `yingxia` `sideload`

## 关于 Aloha（中文）

Aloha 是一款 iOS 音乐播放器，为 iPhone（含 iPhone Duo 折叠屏内屏 / 外屏与分屏多任务）打造。

它由两套开源项目的长处合体而成：音乐本身按**映匣**（jo32/tvbox-silicon，GPL-3.0）——QQ 音乐、网易云音乐、酷我、咪咕、Apple Music 的搜索、排行榜、推荐歌单、歌词与歌单导入都在宿主目录里，后续跟随映匣源码同步；沉浸界面按 **Coda**（Wow-CaiCai/Coda，AGPL-3.0-or-later）——推荐 / 探索、Cover Flow、听歌报告、音乐库、简约播放器、沉浸迷你条与宽屏底栏逐项对照源码移植。

播放解析全在插件：宿主不内置音源，装了平台插件才有对应平台，映匣插件只做 tvbox 解析、手动添加地址才启用；洛雪自定义源、爬虫源（原生 + JavaScript）、网盘（夸克 / UC / 115 / 天翼 / 123 / 光鸭 / 云139 / 百度 / 阿里 / 迅雷）与服务器（AList / WebDAV / SMB / Emby / Plex）都在「来源与账号」统一管理。YouTube 先直连即点即播，连不通才按歌名匹配音源兜底；粘贴任意公开 YouTube / Spotify 播放列表链接即可播放与收藏。

同一份代码出两个产物：真正的独立应用 IPA（未签名，LiveContainer / 侧载，后台音频、桌面小组件）与 Gnoix 插件。20 套配色主题、两套图标（Kubai 动图 / 系统）、五套播放器皮肤、AutoMix 智能混音、五种界面语言。

完整功能、安装与借鉴源码清单见 [README](../README.md)；应用内「设置 → 关于 → 开源许可」是同一份致谢清单。Aloha 以 GNU AGPL v3.0 发布。

## About Aloha (English)

Aloha is an iOS music player built for iPhone, including the iPhone Duo foldable's inner and outer screens and split-screen multitasking.

It combines two open-source projects: the music itself follows **Yingxia** (jo32/tvbox-silicon, GPL-3.0) — search, charts, recommended playlists, lyrics and playlist import for QQ Music, NetEase Cloud Music, Kuwo, Migu and Apple Music live in the host catalog and keep syncing with Yingxia's source; the immersive interface follows **Coda** (Wow-CaiCai/Coda, AGPL-3.0-or-later) — Recommend / Explore, Cover Flow, listening reports, music library, the minimal player, the immersive mini bar and the wide bottom bar, ported item by item against its source.

Playback parsing lives entirely in plugins: the host bundles no audio sources, platforms appear only once their plugin is installed, and the Yingxia plugin does tvbox parsing only, enabled after you add an address manually. Luoxue custom sources, crawler sources (native + JavaScript), cloud drives (Quark / UC / 115 / Tianyi / 123 / Guangya / Yun139 / Baidu / Aliyun / Xunlei) and servers (AList / WebDAV / SMB / Emby / Plex) are managed together under Sources & Accounts. YouTube plays direct first, falling back to name-matched sources only when needed; paste any public YouTube / Spotify playlist link to play and collect it.

One codebase ships two artifacts: a real standalone IPA (unsigned, for LiveContainer / sideloading, with background audio and home-screen widgets) and a Gnoix plugin. 20 color themes, two icon sets (animated Kubai / system), five player skins, AutoMix smart mixing, five interface languages.

See the [README](../README.en.md) for full features, installation and the complete credits list; the in-app list (Settings → About → Open Source Licenses) is the same. Aloha is released under the GNU AGPL v3.0.
