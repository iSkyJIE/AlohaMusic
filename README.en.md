<p align="center">
  <img src="docs/images/icon.png" width="160" alt="Aloha icon">
</p>

<h1 align="center">Aloha</h1>

<p align="center">
  An iOS music player: Yingxia's music catalog + Coda's immersive interface.<br>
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

- **The music itself follows Yingxia** （映匣）: search, charts, recommended playlists, new releases, lyrics and playlist import. The catalog lives in the app and keeps syncing with Yingxia's source.
- **The immersive interface follows Coda**: Recommend / Explore, Cover Flow, listening reports, music library, the minimal player, the immersive mini bar and the wide-screen bottom bar — ported item by item against Coda's source.

Online content needs a source added and signed in under Sources & Accounts before it can be searched and played.

## Features

### Music & search

- Search, charts, recommended playlists, new releases, artist and album pages
- Global search follows the style: immersive uses the Explore search page, classic uses Yingxia's global search
- Paste any public playlist link and play it; public playlists can be collected
- Playlist import, My Playlists, Liked Songs, collected albums & playlists, cached songs
- Lyrics (word-by-word / translation / romaji where the source provides them), comments, listening reports, music library

### Sources & Accounts

- Custom audio sources: import as many as you like, with auto-update; recommended-source channels can be toggled and keyed
- Draggable play order with per-source "lossy first" marking; one shared resolver across the whole app
- Song cache writes while playing, HLS segment caching; downloads, quality picker, source preference
- Cloud drives: QR / web / SMS sign-in, browsing and playback; hide signed-out drives, pin / favorite files
- Servers and local files: add a server to browse and play; on-device files, imported folders, audio from Photos videos

### Interface & player

- Two styles: Immersive (Coda elements) / Classic (Yingxia elements) — mini bar, global search and album/playlist detail follow the style
- Five player skins, including Coda's minimal player (landscape: cover + controls left, lyrics right, background flowing slowly with the music)
- 20 color themes applied app-wide; theme color accents selection/highlight only; loading animation (dots / classic) follows settings and is theme-tinted
- Two icon sets: animated Kubai icons (play once on tap) and system icons, applied everywhere
- iPhone Duo support: the expanded inner screen in landscape gets the wide bottom bar (adaptive capsule player, lyrics / queue panels, AirPlay); split-screen switches the bar by window size
- Two home-screen widgets (Yingxia style + cover-immersive style), controls in small / medium / large
- AutoMix smart mixing (BeatNet beat analysis + EQ low-frequency swap, iOS 18+)
- Five interface languages: English / Simplified Chinese / Traditional Chinese / Japanese / Korean; source content follows the interface language

## Install

Download the latest release from [Releases](https://github.com/iSkyJIE/AlohaMusic/releases). The package is unsigned — install with LiveContainer, TrollStore, AltStore / SideStore or another sideloading tool. With TrollStore present, in-app updates install automatically.

Requires iOS 17 or later. Home-screen widgets need a direct install (guest apps in LiveContainer never get widgets), and the signature must grant the extension an App Group.

## Credits — source code Aloha builds on

Aloha stands on open-source projects. Each entry lists what was used, under which license, and where it lives; the in-app list (Settings → About → Open Source Licenses) is the same.

### Directly ported / integrated

| Project | What Aloha uses | License |
| --- | --- | --- |
| [jo32/tvbox-silicon](https://github.com/jo32/tvbox-silicon) (Yingxia) | Aloha's own music: the content catalog (search, shelves, lyrics, import), the classic style and mini bar, Sources & Accounts, Kubai icon artwork and motion strips, drive sign-in and browsing | GPL-3.0 |
| [Wow-CaiCai/Coda](https://github.com/Wow-CaiCai/Coda) | The whole immersive style: Recommend / Explore, Cover Flow, listening reports, music library, minimal player, immersive mini bar and wide bottom bar, AutoMix, About / update / storage pages | AGPL-3.0-or-later |
| [kubai087/kubai-icons](https://github.com/kubai087/kubai-icons) | Kubai icon layer definitions and hover motion: the 40 icons Yingxia ships without a strip had their motion strips captured from upstream the same way Yingxia captured its own | MIT |
| [mjhydri/BeatNet](https://github.com/mjhydri/BeatNet) | AutoMix beat / downbeat analysis model `BeatNetBDA.mlmodelc` (converted to Core ML by MeloX, brought in via Coda, weights unchanged; see `Resources/BeatNet/BeatNet.md`) | CC BY 4.0 |
| [youshen2/MeloX](https://github.com/youshen2/MeloX) | The BeatNet Core ML conversion and AutoMix analyzer adaptation (via Coda) | GPL-3.0-only |
| [GJY1026/coda-plugins](https://github.com/GJY1026/coda-plugins) (FeoEarth) | Sign-in / library / recommend / explore / charts / lyrics / comments / playlist management, following upstream updates; its LICENSE and THIRD_PARTY.md ship unchanged | AGPL-3.0-or-later |

### Also credited via the Coda / Yingxia license lists

These are the integrated / dependency / reference projects named in Coda's upstream `ThirdPartyNotices` and Yingxia's license page; Aloha's in-app license page keeps the same grouping:

- Derived: [missuo/kumone](https://github.com/missuo/kumone) (LGPL-3.0)
- Integrated: [dimitris-c/AudioStreaming](https://github.com/dimitris-c/AudioStreaming) (MIT), [XIaodou0416/Beans-Music](https://github.com/XIaodou0416/Beans-Music) (MIT), [WXRIW/Lyricify-Lyrics-Helper](https://github.com/WXRIW/Lyricify-Lyrics-Helper) (Apache-2.0), [sodahub-org/libresoda](https://github.com/sodahub-org/libresoda) (AGPL-3.0-or-later), [guohuiyuan/music-lib](https://github.com/guohuiyuan/music-lib), [Mintcolour/bodian-music-api](https://github.com/Mintcolour/bodian-music-api) (AGPL-3.0), [sodahub-org/sodam](https://github.com/sodahub-org/sodam), [lucide-icons/lucide](https://github.com/lucide-icons/lucide) (ISC)
- Dependencies: [amll-dev/amll-ttml-db](https://github.com/amll-dev/amll-ttml-db) (CC0-1.0), [sparkle-project/Sparkle](https://github.com/sparkle-project/Sparkle) (MIT)
- Reference only: [MakcRe/KuGouMusicApi](https://github.com/MakcRe/KuGouMusicApi), [moli-lihuashi/Mineradio-Vision](https://github.com/moli-lihuashi/Mineradio-Vision), [1970905901/kgka_Music_hl](https://github.com/1970905901/kgka_Music_hl), [jsososo/QQMusicApi](https://github.com/jsososo/QQMusicApi) (GPL-3.0), [Yyyangshenghao/simple-music](https://github.com/Yyyangshenghao/simple-music) (GPL-3.0), [GitHub-ZC/wp_MusicApi](https://github.com/GitHub-ZC/wp_MusicApi), [MeoProject/lx-music-api-server](https://github.com/MeoProject/lx-music-api-server), [lyswhut/lx-music-mobile](https://github.com/lyswhut/lx-music-mobile) (Apache-2.0), [jiajia2222/Moumusic](https://github.com/jiajia2222/Moumusic) (LGPL-3.0), [chongya369/qqmusic-api-py](https://github.com/chongya369/qqmusic-api-py), [XxHuberrr/Mineradio-paused](https://github.com/XxHuberrr/Mineradio-paused) (GPL-3.0), [zihe114514/qishui-reverse-report](https://github.com/zihe114514/qishui-reverse-report), [Px-asen/Twilight-Echo-plugins](https://github.com/Px-asen/Twilight-Echo-plugins), [jayfunc/BetterLyrics](https://github.com/jayfunc/BetterLyrics), [FFmpeg/FFmpeg](https://github.com/FFmpeg/FFmpeg) (LGPL-2.1+)

Rights in service content remain with the respective owners. Aloha is not affiliated with the projects' authors.

## Building

- Xcode 27 / SDK 27.2+ (required for iPhone Duo adaptation), deployment target iOS 17
- Formal releases are published under Releases
- Development happens on `dev`; `main` merges only after on-device verification

## License

Aloha is released under the [GNU AGPL v3.0](LICENSE). The Yingxia parts follow GPL-3.0, the Coda parts AGPL-3.0-or-later, the BeatNet model CC BY 4.0, and the remaining projects their own licenses listed above.
