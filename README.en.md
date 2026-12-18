<p align="center">
  <img src="docs/images/icon.png" width="160" alt="Aloha icon">
</p>

<h1 align="center">Aloha</h1>

<p align="center">
  An iOS music player: Yingxia's music catalog + Coda's immersive interface, one codebase shipping a real IPA and a Gnoix plugin.<br>
  <a href="README.md">简体中文</a> · <a href="docs/ABOUT.md">About</a> · <a href="https://github.com/iSkyJIE/AlohaMusic/releases">Download</a>
</p>

<p align="center">
  <img src="docs/images/icon-A.png" width="72" alt="Icon A">
  <img src="docs/images/icon-B.png" width="72" alt="Icon B">
  <img src="docs/images/icon-C.png" width="72" alt="Icon C">
  <img src="docs/images/icon-D.png" width="72" alt="Icon D">
  <img src="docs/images/icon-E.png" width="72" alt="Icon E">
  <img src="docs/images/icon-F.png" width="72" alt="Icon F">
  <img src="docs/images/icon-G.png" width="72" alt="Icon G">
  <img src="docs/images/icon-H.png" width="72" alt="Icon H">
  <img src="docs/images/icon-I.png" width="72" alt="Icon I">
</p>
<p align="center"><sub>The 9 in-app icon sets</sub></p>

## What is Aloha

Aloha is a music player built for iPhone — including the iPhone Duo foldable's inner and outer screens and split-screen multitasking. It combines the strengths of two open-source projects:

- **The music itself follows Yingxia** （映匣）: search, charts, recommended playlists, new releases, lyrics and playlist import for QQ Music, NetEase Cloud Music, Kuwo, Migu and Apple Music. The catalog lives in the host and keeps syncing with Yingxia's source.
- **The immersive interface follows Coda**: Recommend / Explore, Cover Flow, listening reports, music library, the minimal player, the immersive mini bar and the wide-screen bottom bar — ported item by item against Coda's source.
- **Playback parsing lives entirely in plugins**: the host bundles no audio-source parsers. Install a plugin to get parsing; without one, that platform simply does not appear. YouTube plays direct first, falling back to name-matched audio sources only when direct playback fails.

One codebase, two artifacts:

| Artifact | Notes |
| --- | --- |
| `Aloha-x.y.z.ipa` | A real standalone app (unsigned) for LiveContainer / sideloading, with background audio and home-screen widgets |
| `Aloha-x.y.z.gnoixplugin.zip` | The Gnoix plugin build, same features as the IPA (except widgets) |

## Features

### Music & search

- Host catalog: QQ / NetEase / Kuwo / Migu / Apple search, charts, recommended playlists, new releases, artist and album pages
- Global search follows the style: immersive uses the Explore search page ("All" = platform plugins + host catalog + extensions + crawler sources), classic uses Yingxia's global search
- Paste any public YouTube / Spotify playlist link and play it; public playlists can be collected
- Playlist import, My Playlists, Liked Songs, collected albums & playlists, cached songs
- Lyrics (word-by-word / translation / romaji where the source provides them), comments, listening reports, music library

### Sources & plugins

- Platform plugins (Coda-compatible): QQ, NetEase, Kuwo, Migu, Qishui, YouTube and more appear only once installed; accounts are managed together under Sources & Accounts
- Yingxia plugin: tvbox playback parsing only — one entry, one account card. The IPA bundles no source and adds none by default; parsing exists only after you add an address manually
- Luoxue (LX Music) custom sources: import as many as you like, with auto-update; recommended-source channels can be toggled and keyed
- Crawler music sources: native type 1 / type 4 and JavaScript (type 3) script sources actually run — search, shelves, collections and playback share one entry point
- Draggable play order with per-source "lossy first" marking; one shared resolver across the whole app
- Song cache writes while playing, HLS segment caching; downloads, quality picker, source preference

### Sources & Accounts

- Cloud drives: Quark, UC, 115, Tianyi, 123, Guangya, Yun139, Baidu, Aliyun, Xunlei — QR / web / SMS sign-in, browsing and playback (Aliyun and Xunlei are sign-in only, same as Yingxia)
- Servers: AList, WebDAV, SMB, Emby / Jellyfin, Plex
- Local files: on-device Documents, imported folders, audio from Photos videos
- Hide signed-out drives; pin / favorite drive files

### Interface & player

- Two styles: Immersive (Coda elements) / Classic (Yingxia elements) — mini bar, global search and album/playlist detail follow the style
- Five player skins, including Coda's minimal player (landscape: cover + controls left, lyrics right)
- 20 color themes applied app-wide; theme color accents selection/highlight only; loading animation (dots / classic) follows settings and is theme-tinted
- Two icon sets: animated Kubai icons (play once on tap) and system icons, applied everywhere
- iPhone Duo support: the expanded inner screen in landscape gets the iPad wide bottom bar (adaptive capsule player, lyrics / queue panels, AirPlay); split-screen switches the bar by window size
- Two home-screen widgets (Yingxia style + cover-immersive style), controls in small / medium / large; requires direct IPA install
- AutoMix smart mixing (BeatNet beat analysis + EQ low-frequency swap, iOS 18+)
- Five interface languages: English / Simplified Chinese / Traditional Chinese / Japanese / Korean; source content follows the interface language

## Install

Download the latest release from [Releases](https://github.com/iSkyJIE/AlohaMusic/releases):

- **IPA**: unsigned — install with LiveContainer, TrollStore, AltStore / SideStore or another sideloading tool. With TrollStore present, in-app updates install automatically.
- **Gnoix plugin**: import `Aloha-x.y.z.gnoixplugin.zip` into Gnoix.

Requires iOS 17 or later. Home-screen widgets need the IPA installed directly (guest apps in LiveContainer never get widgets), and the signature must grant the extension an App Group.

## Plugin source

Add the plugin source URL on Aloha's plugin page to install / update plugins:

- Aloha plugin source: `https://raw.githubusercontent.com/iSkyJIE/AppData/main/AlohaMusic/index.json`
- Coda-compatible source (same packages, `.codaplugin` extension): `https://raw.githubusercontent.com/iSkyJIE/AppData/main/AlohaMusic/coda-index.json`

Plugins in the source:

| Plugin | Notes |
| --- | --- |
| Yingxia （映匣） | tvbox playback parsing only; enable after adding a parsing address manually |
| YouTube | YouTube Music sign-in / library / recommend / explore / charts / lyrics / comments / playlist management, with collectible public playlists |

## Credits — source code Aloha builds on

Aloha stands on open-source projects. Each entry lists what was used, under which license, and where it lives; the in-app list (Settings → About → Open Source Licenses) is the same.

### Directly ported / integrated

| Project | What Aloha uses | License |
| --- | --- | --- |
| [jo32/tvbox-silicon](https://github.com/jo32/tvbox-silicon) (Yingxia) | Aloha's own music: the host content catalog (QQ / NetEase / Kuwo / Migu / Apple search, shelves, lyrics, import), the classic style and mini bar, Sources & Accounts (drives / local files / Luoxue / recommended sources / play order), Kubai icon artwork and motion strips, drive sign-in and browsing | GPL-3.0 |
| [Wow-CaiCai/Coda](https://github.com/Wow-CaiCai/Coda) | The whole immersive style: Recommend / Explore, Cover Flow, listening reports, music library, minimal player, immersive mini bar and iPad wide bottom bar, AutoMix, About / update / storage pages, the plugin system and platform-plugin spec | AGPL-3.0-or-later |
| [kubai087/kubai-icons](https://github.com/kubai087/kubai-icons) | Kubai icon layer definitions and hover motion: the 40 icons Yingxia ships without a strip had their motion strips captured from upstream the same way Yingxia captured its own | MIT |
| [mjhydri/BeatNet](https://github.com/mjhydri/BeatNet) | AutoMix beat / downbeat analysis model `BeatNetBDA.mlmodelc` (converted to Core ML by MeloX, brought in via Coda, weights unchanged; see `Resources/BeatNet/BeatNet.md`) | CC BY 4.0 |
| [youshen2/MeloX](https://github.com/youshen2/MeloX) | The BeatNet Core ML conversion and AutoMix analyzer adaptation (via Coda) | GPL-3.0-only |
| YouTube Music plugin from [GJY1026/coda-plugins](https://github.com/GJY1026/coda-plugins) (FeoEarth) | The base of Aloha's YouTube plugin: sign-in / library / recommend / explore / charts / lyrics / comments / playlist management, following upstream updates; its LICENSE and THIRD_PARTY.md ship unchanged in the package | AGPL-3.0-or-later |

### Also credited via the Coda / Yingxia license lists

These are the integrated / dependency / reference projects named in Coda's upstream `ThirdPartyNotices` and Yingxia's license page; Aloha's in-app license page keeps the same grouping:

- Derived: [missuo/kumone](https://github.com/missuo/kumone) (LGPL-3.0)
- Integrated: [dimitris-c/AudioStreaming](https://github.com/dimitris-c/AudioStreaming) (MIT), [XIaodou0416/Beans-Music](https://github.com/XIaodou0416/Beans-Music) (MIT), [WXRIW/Lyricify-Lyrics-Helper](https://github.com/WXRIW/Lyricify-Lyrics-Helper) (Apache-2.0), [sodahub-org/libresoda](https://github.com/sodahub-org/libresoda) (AGPL-3.0-or-later), [guohuiyuan/music-lib](https://github.com/guohuiyuan/music-lib), [Mintcolour/bodian-music-api](https://github.com/Mintcolour/bodian-music-api) (AGPL-3.0), [sodahub-org/sodam](https://github.com/sodahub-org/sodam), [lucide-icons/lucide](https://github.com/lucide-icons/lucide) (ISC)
- Dependencies: [amll-dev/amll-ttml-db](https://github.com/amll-dev/amll-ttml-db) (CC0-1.0), [sparkle-project/Sparkle](https://github.com/sparkle-project/Sparkle) (MIT)
- Reference only: [MakcRe/KuGouMusicApi](https://github.com/MakcRe/KuGouMusicApi), [moli-lihuashi/Mineradio-Vision](https://github.com/moli-lihuashi/Mineradio-Vision), [1970905901/kgka_Music_hl](https://github.com/1970905901/kgka_Music_hl), [jsososo/QQMusicApi](https://github.com/jsososo/QQMusicApi) (GPL-3.0), [Yyyangshenghao/simple-music](https://github.com/Yyyangshenghao/simple-music) (GPL-3.0), [GitHub-ZC/wp_MusicApi](https://github.com/GitHub-ZC/wp_MusicApi), [MeoProject/lx-music-api-server](https://github.com/MeoProject/lx-music-api-server), [lyswhut/lx-music-mobile](https://github.com/lyswhut/lx-music-mobile) (Apache-2.0), [jiajia2222/Moumusic](https://github.com/jiajia2222/Moumusic) (LGPL-3.0), [chongya369/qqmusic-api-py](https://github.com/chongya369/qqmusic-api-py), [XxHuberrr/Mineradio-paused](https://github.com/XxHuberrr/Mineradio-paused) (GPL-3.0), [zihe114514/qishui-reverse-report](https://github.com/zihe114514/qishui-reverse-report), [Px-asen/Twilight-Echo-plugins](https://github.com/Px-asen/Twilight-Echo-plugins), [jayfunc/BetterLyrics](https://github.com/jayfunc/BetterLyrics), [FFmpeg/FFmpeg](https://github.com/FFmpeg/FFmpeg) (LGPL-2.1+)

The YouTube plugin's own third-party notices (YouTube.js, ytmusicapi, Metrolist, …) are in its package's `THIRD_PARTY.md`.

Platform names and trademarks belong to their owners. Aloha is not affiliated with those platforms or the projects' authors; rights in service content remain with the respective owners.

## Building

- Xcode 27 / SDK 27.2+ (required for iPhone Duo adaptation), deployment target iOS 17
- CI (GitHub Actions) produces both the IPA and the Gnoix plugin; formal releases are published under Releases
- Development happens on `dev`; `main` merges only after on-device verification

## License

Aloha is released under the [GNU AGPL v3.0](LICENSE). The Yingxia parts follow GPL-3.0, the Coda parts AGPL-3.0-or-later, the BeatNet model CC BY 4.0, and the remaining projects their own licenses listed above.
