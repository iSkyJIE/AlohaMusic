<p align="center">
  <img src="docs/images/icon.png" width="160" alt="Aloha icon">
</p>

<h1 align="center">Aloha</h1>

<p align="center">
  An iOS music player: Yingxia's music catalog + Coda's immersive interface — two styles, one app.<br>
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

## Music, Recommend, Explore — find the next song.

The Music page is Yingxia's catalog: charts, recommended playlists and new releases in horizontal shelves, with a My Library group gathering Liked, playlists, podcasts and MV. Switch to the Immersive style and Recommend / Explore take on Coda's look — big cards, two-row playlists, covers never cropped.

<p align="center">
  <img src="docs/images/screenshots/music.jpg" width="260" alt="Music">
  <img src="docs/images/screenshots/recommend.jpg" width="260" alt="Recommend">
  <img src="docs/images/screenshots/explore.jpg" width="260" alt="Explore">
</p>

## Albums and playlists, each with its own face.

The page tint comes from the cover — dark playlists stay quiet, bright albums glow. Cover, track count and duration sit in one place, ready to play or collect; Daily Picks changes its face every day.

<p align="center">
  <img src="docs/images/screenshots/playlist.jpg" width="260" alt="Playlist">
  <img src="docs/images/screenshots/album.jpg" width="260" alt="Album">
  <img src="docs/images/screenshots/daily.jpg" width="260" alt="Daily recommendations">
</p>

## Five players, five moods.

The minimal player takes its color from the cover, the background flowing slowly with the music while lyrics light up word by word; the vinyl and white-vinyl players set the record spinning; the card player stays clean; the classic player goes big on the cover, quality badge in plain sight.

<p align="center">
  <img src="docs/images/screenshots/player-minimal.jpg" width="260" alt="Minimal player">
  <img src="docs/images/screenshots/player-vinyl.jpg" width="260" alt="Vinyl player">
  <img src="docs/images/screenshots/player-white.jpg" width="260" alt="White vinyl player">
</p>

<p align="center">
  <img src="docs/images/screenshots/player-card.jpg" width="260" alt="Card player">
  <img src="docs/images/screenshots/player-classic.jpg" width="260" alt="Classic player">
</p>

## Turn it sideways, flip through covers.

In landscape, Daily Picks and the music library become a Cover Flow with reflections — slide past each cover, and the one resting in the center is the next song.

<p align="center">
  <img src="docs/images/screenshots/coverflow.jpg" width="820" alt="Cover Flow in landscape">
</p>

<p align="center">
  <img src="docs/images/screenshots/coverflow-library.jpg" width="820" alt="Library Cover Flow in landscape">
</p>

## Unfold the inner screen, get the wide bar.

On the iPhone Duo's expanded inner screen, the bottom becomes a wide bar: an adaptive capsule player, lyrics and play-queue panels switching in place, and a queue you can drag to reorder. In split screen, the bar follows the window size.

<p align="center">
  <img src="docs/images/screenshots/wide-music.jpg" width="820" alt="Music in landscape">
</p>

<p align="center">
  <img src="docs/images/screenshots/wide-recommend.jpg" width="820" alt="Recommend in landscape">
</p>

<p align="center">
  <img src="docs/images/screenshots/wide-queue.jpg" width="820" alt="Play queue in landscape">
</p>

## Sources & Accounts, and your listening report.

Add sources and sign in under Sources & Accounts, where cloud drives, servers and local files live too. The listening report tallies time and favorites by week, month or year and makes share cards; the two styles switch with one tap in Settings.

<p align="center">
  <img src="docs/images/screenshots/sources.jpg" width="260" alt="Sources & Accounts">
  <img src="docs/images/screenshots/report.jpg" width="260" alt="Listening report">
  <img src="docs/images/screenshots/settings.jpg" width="260" alt="Settings">
</p>

## Appearance, your call.

20 color themes run through the whole app and apply the moment you tap; edit which tabs show and their order, and keep the start page, loading-animation patterns and playback settings close at hand. The More page gathers Recommend, Explore, the listening report and the music library.

<p align="center">
  <img src="docs/images/screenshots/appearance.jpg" width="260" alt="Appearance & tab bar">
  <img src="docs/images/screenshots/themes.jpg" width="260" alt="Color themes">
  <img src="docs/images/screenshots/tabbar.jpg" width="260" alt="Edit tab bar">
</p>

<p align="center">
  <img src="docs/images/screenshots/playback.jpg" width="260" alt="Playback settings">
  <img src="docs/images/screenshots/loading.jpg" width="260" alt="Loading animation">
  <img src="docs/images/screenshots/more.jpg" width="260" alt="More">
</p>

---

## What is Aloha

Aloha is a music player built for iPhone, including the iPhone Duo foldable's inner and outer screens and split-screen multitasking. It combines two open-source projects, ported item by item against their source rather than reinvented:

- **The music itself follows Yingxia** （映匣）: search, charts, recommended playlists, new releases, artist and album pages, lyrics and playlist import. The catalog lives in the app and keeps syncing with Yingxia's source. This interface is the **Default** style.
- **The immersive interface follows Coda**: Recommend / Explore, Cover Flow, listening reports, music library, the minimal player, the immersive mini bar and the wide-screen bottom bar. This interface is the **Immersive** style.

Switch styles in Settings with one tap — the mini bar, global search and album/playlist detail follow the style, while color themes, icons and the player apply in both. Online content needs a source added and signed in under Sources & Accounts before it can be searched and played; local files, servers and cloud drives are unaffected.

## Features

### Music & search

- Search, charts, recommended playlists, new releases, artist and album pages, horizontally scrolling shelves
- Global search follows the style: Immersive uses the Explore search page (full-volume results, tap a suggested word to search at once), Default uses Yingxia's global search; global / explore / music-page search states stay separate
- A "My Library" group gathers Liked, albums & playlists, artists, My Playlists, podcasts, MV, cached, servers and local music, collapsibly
- A full podcast section: search, subscriptions, resume, up-next list and show pages
- MV page and a Latest MV shelf: tap a song to open its MV directly, looked up across several routes, with a clear notice when none is found
- Paste any public playlist link to collect and play it; YouTube public playlists play direct the moment you tap, falling back to matching by song name only when direct fails
- Playlist import, My Playlists, Liked Songs, collected albums & playlists, cached songs; the Immersive style has a Downloaded page whose download button opens the cached-songs page
- Word-by-word lyrics with translation and romaji where the source provides them, lock-screen lyrics, online TTML lyrics; comments; listening reports (week / month / year / all, trend chart and share cards); music library sorted by recency

### Sources & Accounts

- Import as many custom audio sources as you like, with auto-update; recommended-source channels can be toggled and keyed, and each source can be marked "lossy first"
- Luoxue source linkage: installing the default source also installs the collected Luoxue sources into the Luoxue custom-source list (some enabled by default, the rest manual); the Luoxue page has a latency-check button, showing milliseconds or failure after each title
- Draggable play order; one shared resolver serves the whole app — search, playback, downloads and preload all take the same chain
- Quality and source preference are linked: changing quality syncs the Wi-Fi / cellular sliders, moving either slider syncs the other and the global quality; the player's quality badge opens the source-preference page directly
- Song cache writes while playing, HLS segment caching; downloads and cached-song management
- Cloud drives: QR / web / SMS sign-in, browsing and playback, hide signed-out drives, pin / favorite files
- Servers and local files: add a server to browse and play; on-device files, imported folders, audio from Photos videos
- iCloud sync, backup & restore, storage breakdown

### Interface & player

- Two styles: Immersive (Coda elements) / Default (Yingxia elements); 20 color themes applied app-wide — normal text and icons stay primary/secondary, theme color accents selection and highlight only, applied the moment you tap
- Five player skins: minimal (landscape: cover + controls left, lyrics right, background flowing slowly with the music, real failure reason shown on top), vinyl, white vinyl, card and classic; player style stays in sync between project settings and music settings
- AutoMix smart mixing: BeatNet beat analysis + EQ low-frequency swap into the next track (iOS 18+, onset fallback below)
- Two icon sets: animated Kubai icons (still at rest, play once on tap) and system icons, applied everywhere
- Editable tab bar (which tabs show, and their order), start page, tab labels, collapse-on-scroll
- Loading animation follows settings: dots (patterns and parameters adjustable) / classic, tinted by the color theme; skeletons use pale theme tones
- Five interface languages: English / Simplified Chinese / Traditional Chinese / Japanese / Korean; source content follows the interface language, with optional Simplified/Traditional conversion

### Widgets & Duo

- Two home-screen widgets: Yingxia style + cover-immersive style, with playback controls in small / medium / large; the cover style keeps faces in frame, and now-playing is published on cold start and when leaving to the background
- iPhone Duo support: the expanded inner screen in landscape gets Coda's wide bottom bar — adaptive capsule player, lyrics / play-queue panels switching in place, queue drag-reorder and delete, AirPlay button; Cover Flow paging in wide screen
- Split-screen switches the bar by window size, not device orientation; the outer screen and narrow windows keep the phone form
- The minimal player's device icon follows the actual system output route (speaker / headphones / AirPlay and more); tap it for the system route picker

## Download & install

Download the latest IPA from [Releases](https://github.com/iSkyJIE/AlohaMusic/releases). The package is unsigned — install with LiveContainer, TrollStore, AltStore / SideStore or another sideloading tool; with TrollStore present, in-app updates install automatically.

Requires iOS 17 or later. Home-screen widgets need a direct IPA install (guest apps in LiveContainer never get widgets), and the signature must grant the extension an App Group. Building needs Xcode 27 / SDK 27.2+ (for iPhone Duo adaptation); development happens on `dev`, and `main` merges only after on-device verification before a formal release.

## Credits

Aloha stands on open-source projects. Each entry lists what was used, under which license, and where it lives; the in-app list (Settings → About → Open Source Licenses) is the same.

### Directly ported / integrated

| Project | What Aloha uses | License |
| --- | --- | --- |
| [jo32/tvbox-silicon](https://github.com/jo32/tvbox-silicon) (Yingxia) | Aloha's own music: the content catalog (search, shelves, lyrics, import), the Default style and mini bar, the My Library group and podcasts, Sources & Accounts, Kubai icon artwork and motion strips, drive sign-in and browsing | GPL-3.0 |
| [Wow-CaiCai/Coda](https://github.com/Wow-CaiCai/Coda) | The whole Immersive style: Recommend / Explore, Cover Flow, listening reports, music library, Downloaded page, minimal player, immersive mini bar and wide bottom bar, AutoMix, About / update / storage pages | AGPL-3.0-or-later |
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

## License

Aloha is released under the [GNU AGPL v3.0](LICENSE). The Yingxia parts follow GPL-3.0, the Coda parts AGPL-3.0-or-later, the BeatNet model CC BY 4.0, and the remaining projects their own licenses listed above.
