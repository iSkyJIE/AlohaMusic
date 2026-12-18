<p align="center">
  <img src="docs/images/icon.png" width="160" alt="Aloha 图标">
</p>

<h1 align="center">Aloha</h1>

<p align="center">
  一款 iOS 音乐播放器：映匣的音乐目录 + Coda 的沉浸界面，同一份代码出真 IPA 与 Gnoix 插件。<br>
  <a href="README.en.md">English</a> · <a href="docs/ABOUT.md">About</a> · <a href="https://github.com/iSkyJIE/AlohaMusic/releases">下载</a>
</p>

<p align="center">
  <img src="docs/images/icon-A.png" width="72" alt="图标 A">
  <img src="docs/images/icon-B.png" width="72" alt="图标 B">
  <img src="docs/images/icon-C.png" width="72" alt="图标 C">
  <img src="docs/images/icon-D.png" width="72" alt="图标 D">
  <img src="docs/images/icon-E.png" width="72" alt="图标 E">
  <img src="docs/images/icon-F.png" width="72" alt="图标 F">
  <img src="docs/images/icon-G.png" width="72" alt="图标 G">
  <img src="docs/images/icon-H.png" width="72" alt="图标 H">
  <img src="docs/images/icon-I.png" width="72" alt="图标 I">
</p>
<p align="center"><sub>应用内可选的 9 套图标</sub></p>

## Aloha 是什么

Aloha 是一款为 iPhone（含 iPhone Duo 折叠屏的内屏/外屏、分屏多任务）打造的音乐播放器。它把两套开源项目的长处合在一起：

- **音乐本身按映匣**：QQ 音乐、网易云音乐、酷我、咪咕、Apple Music 的搜索、排行榜、推荐歌单、新碟上架、歌词与歌单导入，目录在宿主内，后续更新跟随映匣源码同步。
- **沉浸界面按 Coda**：推荐 / 探索、Cover Flow、听歌报告、音乐库、简约播放器、沉浸迷你条与宽屏底栏，逐项对照 Coda 源码移植。
- **播放解析全在插件**：宿主不内置音源解析。装上插件才有解析；不装插件就没有对应平台的内容。YouTube 先直连即点即播，连不通才按歌名匹配音源兜底。

同一份代码出两个产物：

| 产物 | 说明 |
| --- | --- |
| `Aloha-x.y.z.ipa` | 真正的独立应用（未签名），LiveContainer / 侧载安装，后台音频、桌面小组件 |
| `Aloha-x.y.z.gnoixplugin.zip` | Gnoix 插件版，功能与 IPA 一致（桌面小组件除外） |

## 功能

### 音乐与搜索

- 宿主目录：QQ / 网易 / 酷我 / 咪咕 / Apple 搜索、排行榜、推荐歌单、新碟上架、歌手与专辑页
- 全局搜索分风格：沉浸用探索搜索独立页（「综合」全量：平台插件 + 宿主目录 + 扩展 + 爬虫源），经典用映匣全局搜索
- 粘贴任意公开 YouTube / Spotify 播放列表链接直接播；公开歌单可收藏
- 歌单导入、我的歌单、我喜欢的歌曲、专辑和歌单收藏、已缓存
- 歌词（逐字 / 翻译 / 罗马音视来源而定）、评论、听歌报告、音乐库

### 音源与插件

- 平台插件（Coda 兼容）：QQ、网易、酷我、咪咕、汽水、YouTube 等平台装了才出现，账号在「来源与账号」统一管理
- 映匣插件：只做 tvbox 播放解析，一个条目、一张账号卡；IPA 不内置源、不默认添加，手动添加地址才有
- 洛雪音乐自定义源：导入多少用多少，接自动更新；推荐音源渠道可开关、填密钥
- 爬虫音乐源：原生 type 1 / type 4 与 JavaScript（type 3）脚本源真正运行，搜索 / 货架 / 合集 / 播放同一入口
- 播放顺序可拖拽排序，每个源可单独标记「有损优先」；全项目共用同一套音源解析
- 歌曲缓存边播边写，HLS 分片缓存；下载、音质选择、音源优选

### 来源与账号

- 网盘：夸克、UC、115、天翼、123、光鸭、云139、百度、阿里、迅雷，扫码 / 网页 / 短信登录，浏览与播放（阿里、迅雷只登录不浏览，与映匣一致）
- 服务器：AList、WebDAV、SMB、Emby / Jellyfin、Plex
- 本地文件：本机 Documents、导入文件夹、从照片选视频播音频
- 隐藏未登录的网盘、网盘文件置顶 / 收藏

### 界面与播放器

- 两种风格：沉浸（Coda 元素）/ 经典（映匣元素），迷你条、全局搜索、专辑歌单详情随风格切换
- 五套播放器皮肤，含 Coda 简约播放器（横屏左封面控制器、右歌词）
- 20 套配色主题全应用统一，主题色只点缀选中 / 高亮；加载动画（圆点 / 经典）跟随设置并染主题色
- 两套图标：Kubai 动图图标（点按动一次）与系统图标，全应用生效
- iPhone Duo 适配：内屏展开横屏用 iPad 宽屏底栏（自适应胶囊播放器、歌词 / 队列面板、AirPlay），分屏按窗口宽高切换底栏
- 桌面小组件两种（映匣形 + 封面沉浸形），小 / 中 / 大都有控制器；需 IPA 直装
- AutoMix 智能混音（BeatNet 节拍分析 + EQ 低频交换，iOS 18+）
- 五种界面语言：English / 简体中文 / 繁體中文 / 日本語 / 한국어，来源内容文字跟随界面语言

## 安装

到 [Releases](https://github.com/iSkyJIE/AlohaMusic/releases) 下载最新正式版：

- **IPA**：未签名包，用 LiveContainer、TrollStore（巨魔）或 AltStore / SideStore 等侧载工具安装。已装 TrollStore 时应用内更新可自动安装。
- **Gnoix 插件**：把 `Aloha-x.y.z.gnoixplugin.zip` 导入 Gnoix。

系统要求：iOS 17 或更高。桌面小组件需要 IPA 直接安装（LiveContainer 里的客体应用不会出现小组件），且签名须给扩展授予 App Group。

## 插件源

在 Aloha 的插件页添加插件源地址即可安装 / 更新插件：

- Aloha 插件源：`https://raw.githubusercontent.com/iSkyJIE/AppData/main/AlohaMusic/index.json`
- Coda 兼容插件源（同一批插件包，`.codaplugin` 扩展名）：`https://raw.githubusercontent.com/iSkyJIE/AppData/main/AlohaMusic/coda-index.json`

源内插件：

| 插件 | 说明 |
| --- | --- |
| 映匣 | 只做 tvbox 播放解析，手动添加解析地址后启用 |
| YouTube | YouTube Music 登录 / 音乐库 / 推荐 / 探索 / 排行榜 / 歌词 / 评论 / 歌单管理，可收藏公开播放列表 |

## 借鉴与使用的源码

Aloha 站在开源项目的肩膀上。逐项列清用了什么、什么许可证、链接在哪；应用内「设置 → 关于 → 开源许可」是同一份清单。

### 直接移植 / 整合

| 项目 | 用了什么 | 许可证 |
| --- | --- | --- |
| [jo32/tvbox-silicon](https://github.com/jo32/tvbox-silicon)（映匣） | Aloha 本身的音乐：宿主内容目录（QQ / 网易 / 酷我 / 咪咕 / Apple 搜索、货架、歌词、导入）、经典风格界面与迷你条、来源与账号页（网盘 / 本地文件 / 洛雪 / 推荐音源 / 播放顺序）、Kubai 图标素材与动图 strip、网盘登录与浏览 | GPL-3.0 |
| [Wow-CaiCai/Coda](https://github.com/Wow-CaiCai/Coda) | 沉浸风格全套：推荐 / 探索、Cover Flow、听歌报告、音乐库、简约播放器、沉浸迷你条与 iPad 宽屏底栏、AutoMix、关于 / 更新 / 存储页、插件系统与平台插件规范 | AGPL-3.0-or-later |
| [kubai087/kubai-icons](https://github.com/kubai087/kubai-icons) | Kubai 图标的图层定义与 hover 动效：映匣未带 strip 的 40 个图标按映匣的方法从上游捕获动图 strip | MIT |
| [mjhydri/BeatNet](https://github.com/mjhydri/BeatNet) | AutoMix 的节拍 / 小节分析模型 `BeatNetBDA.mlmodelc`（经 MeloX 转 Core ML、随 Coda 引入，权重未改；说明见 `Resources/BeatNet/BeatNet.md`） | CC BY 4.0 |
| [youshen2/MeloX](https://github.com/youshen2/MeloX) | BeatNet 的 Core ML 转换与 AutoMix 分析器适配（经 Coda 引入） | GPL-3.0-only |
| [GJY1026/coda-plugins](https://github.com/GJY1026/coda-plugins) 的 YouTube Music 插件（FeoEarth） | Aloha 的 YouTube 插件以它为底子：登录 / 音乐库 / 推荐 / 探索 / 排行榜 / 歌词 / 评论 / 歌单管理，并跟进上游更新；包内 LICENSE 与 THIRD_PARTY.md 原样保留 | AGPL-3.0-or-later |

### 随 Coda / 映匣许可清单一并致谢

以下项目是 Coda 上游 `ThirdPartyNotices` 与映匣许可页中列明的整合 / 依赖 / 参考项目，Aloha 的应用内许可页按同一分组保留致谢：

- 派生：[missuo/kumone](https://github.com/missuo/kumone)（LGPL-3.0）
- 整合：[dimitris-c/AudioStreaming](https://github.com/dimitris-c/AudioStreaming)（MIT）、[XIaodou0416/Beans-Music](https://github.com/XIaodou0416/Beans-Music)（MIT）、[WXRIW/Lyricify-Lyrics-Helper](https://github.com/WXRIW/Lyricify-Lyrics-Helper)（Apache-2.0）、[sodahub-org/libresoda](https://github.com/sodahub-org/libresoda)（AGPL-3.0-or-later）、[guohuiyuan/music-lib](https://github.com/guohuiyuan/music-lib)、[Mintcolour/bodian-music-api](https://github.com/Mintcolour/bodian-music-api)（AGPL-3.0）、[sodahub-org/sodam](https://github.com/sodahub-org/sodam)、[lucide-icons/lucide](https://github.com/lucide-icons/lucide)（ISC）
- 依赖：[amll-dev/amll-ttml-db](https://github.com/amll-dev/amll-ttml-db)（CC0-1.0）、[sparkle-project/Sparkle](https://github.com/sparkle-project/Sparkle)（MIT）
- 仅参考：[MakcRe/KuGouMusicApi](https://github.com/MakcRe/KuGouMusicApi)、[moli-lihuashi/Mineradio-Vision](https://github.com/moli-lihuashi/Mineradio-Vision)、[1970905901/kgka_Music_hl](https://github.com/1970905901/kgka_Music_hl)、[jsososo/QQMusicApi](https://github.com/jsososo/QQMusicApi)（GPL-3.0）、[Yyyangshenghao/simple-music](https://github.com/Yyyangshenghao/simple-music)（GPL-3.0）、[GitHub-ZC/wp_MusicApi](https://github.com/GitHub-ZC/wp_MusicApi)、[MeoProject/lx-music-api-server](https://github.com/MeoProject/lx-music-api-server)、[lyswhut/lx-music-mobile](https://github.com/lyswhut/lx-music-mobile)（Apache-2.0）、[jiajia2222/Moumusic](https://github.com/jiajia2222/Moumusic)（LGPL-3.0）、[chongya369/qqmusic-api-py](https://github.com/chongya369/qqmusic-api-py)、[XxHuberrr/Mineradio-paused](https://github.com/XxHuberrr/Mineradio-paused)（GPL-3.0）、[zihe114514/qishui-reverse-report](https://github.com/zihe114514/qishui-reverse-report)、[Px-asen/Twilight-Echo-plugins](https://github.com/Px-asen/Twilight-Echo-plugins)、[jayfunc/BetterLyrics](https://github.com/jayfunc/BetterLyrics)、[FFmpeg/FFmpeg](https://github.com/FFmpeg/FFmpeg)（LGPL-2.1+）

YouTube 插件自身的第三方声明（YouTube.js、ytmusicapi、Metrolist 等）见插件包内的 `THIRD_PARTY.md`。

各平台名称与商标归其权利人所有。Aloha 与上述平台及项目作者无隶属关系；内容权利归各自权利人。

## 构建

- Xcode 27 / SDK 27.2+（iPhone Duo 适配需要），部署目标 iOS 17
- CI（GitHub Actions）出 IPA 与 Gnoix 插件两个产物；正式版在 Releases 发布
- 开发走 `dev` 分支，真机验收后才合并 `main` 发正式版

## 许可证

Aloha 以 [GNU AGPL v3.0](LICENSE) 发布。映匣部分遵循 GPL-3.0，Coda 部分遵循 AGPL-3.0-or-later，BeatNet 模型遵循 CC BY 4.0，其余项目见上表各自许可证。
