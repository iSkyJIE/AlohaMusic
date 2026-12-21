#!/usr/bin/env python3
"""Generate Aloha.xcodeproj/project.pbxproj — dual product.

One codebase, two products (Jack 2026-12-11): the AlohaPlugin
framework (.gnoixplugin for the Gnoix host) and the standalone
Aloha app (.ipa). Both targets compile Sources/AlohaCore +
Sources/AlohaUI; the plugin target adds the plugin layer
(AlohaPluginEntry/AlohaModule, links GnoixPluginKit), the app
target adds App/ (entry, model, native environment) and defines
ALOHA_APP. Everything is named Aloha; the GitHub repo name is the
only legacy name left, and it is not in this tree.

The structure mirrors the proven YTDLPPlugin.xcodeproj from the Gnoix
template (same object layout, same build settings, same 24-hex id
scheme) with only names, file lists and the bundle id changed. Run
after adding/removing a source file:

    python3 scripts/gen-xcodeproj.py

and verify with:

    python3 scripts/check-project.py
"""
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

CORE_FILES = [
    "Models.swift",
    "PlaylistURLParser.swift",
    "PlaylistStore.swift",
    "PlaybackQueue.swift",
    "URLSession+Compat.swift",
    "MediaResolution.swift",
    "PlaybackTimeline.swift",
    "MusicPlatform.swift",
    "MusicSourceErrors.swift",
    "PluginSettings.swift",
    "CloudMusicChannels.swift",
    "SourceResolver.swift",
    "LXSourceInfo.swift",
    "LXSourceLibrary.swift",
    "MD5.swift",
    "SHA256.swift",
    "MusicCollections.swift",
    "MusicBrowse.swift",
    "MusicCatalogs.swift",
    "MusicMiguKuwo.swift",
    "MusicCollectionCatalogs.swift",
    "NeteaseCollections.swift",
    "AppleMusicCatalog.swift",
    "SpotifyClient.swift",
    "FavoritesStore.swift",
    "MusicMatching.swift",
    "Database.swift",
    "MusicOwnLibraries.swift",
    "LocalFolders.swift",
    "MusicServerKeychain.swift",
    "MusicLyrics.swift",
    "MusicLyricsAppearance.swift",
    "MusicLyricsAPI.swift",
    "MusicLyricsChoice.swift",
    "MusicProber.swift",
    "MusicProbe.swift",
    "MusicSourceHealth.swift",
    "MusicExtensions.swift",
    "PlaybackHistory.swift",
    "DownloadsStore.swift",
    "DownloadQueue.swift",
    "DownloadResume.swift",
    "DownloadStorageUsage.swift",
    "HLSPlaylist.swift",
    "ZipArchive.swift",
    "MusicHomeSections.swift",
    "PlaybackStartWatch.swift",
    "CoverImageCache.swift",
    "MusicServers.swift",
    "AlohaDriveCore.swift",
    "AlohaDriveClients.swift",
    "AlohaDriveMediaServers.swift",
    "AlohaDriveSMB.swift",
    "AlohaDriveLogin.swift",
    "MusicServerLibrary.swift",
    "MusicLocalLibrary.swift",
    "MusicPlaylistImport.swift",
    "MusicPlaylistReaders.swift",
    "MusicPlaylistMatching.swift",
    "MusicSound.swift",
    "MusicLevelling.swift",
    "LookupDatabase.swift",
    "MusicLikedLibrary.swift",
    "SettingsBackup.swift",
    "MusicPlayOrder.swift",
    "AlohaAutoMixEngine.swift",
    "SongCache.swift",
    "AlohaPodcastCore.swift",
]
PLUGIN_FILES = [
    "AlohaPluginEntry.swift",
    "AlohaPluginWebPage.swift",
    "AlohaModule.swift",
    "AlohaContext.swift",
    "AlohaHomeView.swift",
    "PlayerViewModel.swift",
    "Localization.swift",
    "NowPlayingView.swift",
    "VideoPlayerView.swift",
    "PluginSettingsStore.swift",
    "CloudMusicSubscription.swift",
    "SettingsView.swift",
    "AlohaAutoMix.swift",
    "AlohaAutoMixPlanner.swift",
    "MusicPlayOrderView.swift",
    "MusicSearchView.swift",
    "LXHostAPI.swift",
    "JSCSourceRuntime.swift",
    "LXMusicProvider.swift",
    "LXSourceLibraryStore.swift",
    "MusicProbeInspector.swift",
    "LXSourcesView.swift",
    "MusicBrowseView.swift",
    "MusicCollectionView.swift",
    "MusicArtistView.swift",
    "AppleMusicAlbumView.swift",
    "FavoritesView.swift",
    "ExtHostAPI.swift",
    "ExtRuntime.swift",
    "ExtLXBridge.swift",
    "ExtProvider.swift",
    "ExtLibraryStore.swift",
    "ExtSourcesView.swift",
    "LyricsView.swift",
    "LyricsAppearanceView.swift",
    "LyricsPickerView.swift",
    "SavedCoverImage.swift",
    "RecentSearches.swift",
    "MusicDownloadsView.swift",
    "MusicPlayerSkins.swift",
    "GlassKit.swift",
    "LiveScene.swift",
    "TurntableStage.swift",
    "ColorThemes.swift",
    "CachedCoverImage.swift",
    "MusicPlaylistImportView.swift",
    "MusicServerViews.swift",
    "MusicLocalViews.swift",
    "MusicOwnQA.swift",
    "MusicOwnViews.swift",
    "AlohaDrivePages.swift",
    "MusicOwnSettings.swift",
    "MusicSongPicker.swift",
    "MusicPlaylistArtwork.swift",
    "MusicPlaylistPrompt.swift",
    "HeroDots.swift",
    "LiquidGlass.swift",
    "MusicAudioTap.swift",
    "MusicLevellingMedia.swift",
    "MusicSoundController.swift",
    "MusicSoundView.swift",
    "MusicFloatingLyrics.swift",
    "MusicLikedArtistsView.swift",
    "KubaiIcons.swift",
    "AlohaDisclaimer.swift",
    "AlohaAccounts.swift",
    "AlohaPluginInstall.swift",
    "AlohaPluginManifest.swift",
    "AlohaPluginArchive.swift",
    "AlohaPluginCrypto.swift",
    "AlohaPluginHostPreload.swift",
    "AlohaPluginStores.swift",
    "AlohaPluginDecrypt.swift",
    "AlohaPluginRuntime.swift",
    "AlohaPluginModels.swift",
    "AlohaScriptPlatform.swift",
    "AlohaPluginManager.swift",
    "AlohaPluginInterface.swift",
    "AlohaPlatformMark.swift",
    "AlohaPluginBrowse.swift",
    "AlohaListeningReport.swift",
    "AlohaLibraryView.swift",
    "AlohaCodaPlayerSkin.swift",
    "AlohaCoverFlow.swift",
    "AlohaLiquidGlassTabBar.swift",
    "SongCachePlayback.swift",
    "AlohaPodcasts.swift",
    "AlohaMusicVideos.swift",
]

# File-reference ids (3000... series) and build-file ids (2000... series).
# (1.0.93) The old scheme gave core and plugin their own two-hex
# ranges that grew toward each other — core 60.. upward, plugin 40..
# upward — and the 41st plugin file (the five Wave 3 view files) met
# the core range at 0x60: a duplicate id makes Xcode silently drop a
# file from the build (see below), so the scheme changed instead of
# the ranges moving again. Ids are now three hex digits (21-char
# prefix + %03X, still 24 chars): core 0x100 + index, plugin
# 0x800 + index, loose resources 0xC00 + index. The three bands
# can never meet (2048 slots each), and appending a file never
# renumbers an existing one. The fixed template ids (0x00D,
# 0x020..0x024) sit below all three bands and are untouched.
#
# History: the original 9 core files kept ids 01..09 and the
# original 7 plugin files 0B..11; core's extended range used to be
# 30.., which only holds 16 files (30..3F). The 17th added core file
# (index 25, FavoritesStore.swift) spilled into 40 and collided with
# plugin index 7 (PluginSettingsStore.swift), so Xcode silently
# skipped the duplicate build file and CI failed with "cannot find
# 'Favorites' in scope" (Build #87). The generator now asserts all
# ids are unique.
def core_id(i):
    return 0x100 + i

def plugin_id(i):
    return 0x800 + i

core_refs = {f: "300000000000000000000%03X" % core_id(i) for i, f in enumerate(CORE_FILES)}
plugin_refs = {f: "300000000000000000000%03X" % plugin_id(i) for i, f in enumerate(PLUGIN_FILES)}
core_builds = {f: "200000000000000000000%03X" % core_id(i) for i, f in enumerate(CORE_FILES)}
plugin_builds = {f: "200000000000000000000%03X" % plugin_id(i) for i, f in enumerate(PLUGIN_FILES)}
KIT_REF = "300000000000000000000020"
KIT_BUILD = "200000000000000000000020"
STRINGS_VARIANT = "300000000000000000000021"
STRINGS_ZH = "300000000000000000000022"
STRINGS_EN = "300000000000000000000023"
STRINGS_HANT = "300000000000000000000030"
STRINGS_JA = "300000000000000000000031"
STRINGS_KO = "300000000000000000000032"
PLIST_REF = "300000000000000000000024"

# Loose Resources bundled into the framework (1.0.27): the studio
# (Slim: VinylBase/VinylArm are HEIC q95, ~360 KB smaller than
# the PNGs; VinylNoise stays PNG — noise HEIC was 5x larger.)
# turntable's Figma layers and the 3D stage model. They were
# hand-added to the pbxproj in 1.0.27 and the generator never knew
# them — regenerating silently dropped them from the framework, so
# the turntable stage rendered nothing. They live here now.
# (1.0.87) Their ids moved from 080..085 to 0C0..0C5: the core
# extended range (60..) reached 0x80 with the 42nd core file and
# collided with them. (1.0.93) Under the three-hex scheme they are
# 0xC00..0xC06; the core band (0x100..) and plugin band (0x800..)
# can never reach them.
RESOURCE_FILES = [
    ("VinylBase.heic", "image.heic"),
    ("VinylArm.heic", "image.heic"),
    ("VinylOverlay.png", "image.png"),
    ("VinylSpindle.png", "image.png"),
    ("VinylNoise.png", "image.png"),
    ("turntable.glb", "file"),
    ("turntable-walnut.glb", "file"),
    # Bundled legal texts (Jack 2026-12-16, Coda AboutView
    # OpenSourceLicensesView): LICENSE/COPYING ship in both
    # products and open in the in-app document sheet, not links.
    ("LICENSE", "text"),
    ("COPYING", "text"),
    # BeatNet compiled model folder (AutoMix): a folder
    # reference, copied as BeatNet/BeatNetBDA.mlmodelc into
    # both products, with its CC BY 4.0 notice beside it
    # (BeatNet.md). Coda bundles the same folder through
    # SwiftPM .copy (Package.swift:58-60); the lookup is
    # subdirectory "BeatNet" either way.
    ("BeatNet", "folder"),
]
RESOURCE_IDS = ["300000000000000000000%03X" % (0xC00 + i) for i in range(len(RESOURCE_FILES))]
RESOURCE_BUILDS = ["200000000000000000000%03X" % (0xC00 + i) for i in range(len(RESOURCE_FILES))]

# The sound engine's C kernel (1.0.106): Yingxia's
# `MusicSound.c/.h`, in Sources/AlohaSoundC with a clang module
# map in include/ so Swift can `import AlohaSoundC` in this one
# target (HEADER_SEARCH_PATHS + SWIFT_INCLUDE_PATHS below point
# at include/). The .c compiles in Sources; the header and the
# module map are file references only. Ids in the 0x400 band,
# clear of core (0x100), plugin (0x800) and resources (0xC00).
C_FILES = [
    ("MusicSound.c", "sourcecode.c.c", True),
    ("MusicSound.h", "sourcecode.c.h", False),
    ("module.modulemap", "text", False),
]
C_IDS = ["300000000000000000000%03X" % (0x400 + i) for i in range(len(C_FILES))]
C_BUILDS = ["200000000000000000000%03X" % (0x400 + i) for i in range(len(C_FILES))]

# The standalone app layer (dual product): app-only Swift files in
# App/, compiled only into the Aloha app target. The app target
# also compiles every core file and every UI file except the
# plugin layer (entry + module), with ALOHA_APP defined. Ids use
# a 001-prefixed band so they can never meet the plugin bands.
APP_FILES = [
    "AlohaApp.swift",
    "AppModel.swift",
    "AppEnvironment.swift",
    "WidgetPublisher.swift",
]
PLUGIN_LAYER = {"AlohaPluginEntry.swift", "AlohaModule.swift"}
APP_SHARED = CORE_FILES + [f for f in PLUGIN_FILES if f not in PLUGIN_LAYER]
app_refs = {f: "300000000000000000001%03X" % i for i, f in enumerate(APP_FILES)}
app_builds = {f: "200000000000000000001%03X" % i for i, f in enumerate(APP_FILES)}
# App-target build entries for the shared sources + C kernel +
# resources (build files are per-target; file refs are shared).
app_shared_builds = {f: "200000000000000000002%03X" % i for i, f in enumerate(APP_SHARED)}
APP_C_BUILD = "200000000000000000002F00"
APP_STRINGS_BUILD = "200000000000000000002F01"
APP_RESOURCE_BUILDS = ["200000000000000000002%03X" % (0xF10 + i) for i in range(len(RESOURCE_FILES))]
ASSETS_REF = "300000000000000000001100"
ASSETS_BUILD = "200000000000000000001100"
APP_PLIST_REF = "300000000000000000001101"
INFOPLIST_VARIANT = "300000000000000000001102"
INFOPLIST_ZH = "300000000000000000001103"
INFOPLIST_EN = "300000000000000000001104"
INFOPLIST_HANT = "300000000000000000001110"
INFOPLIST_JA = "300000000000000000001111"
INFOPLIST_KO = "300000000000000000001112"
APP_INFOPLIST_BUILD = "200000000000000000001102"
# Kubai artwork catalog (Resources/Kubai.xcassets), compiled
# into BOTH targets so plugin + app render the same icons.
KUBAI_REF = "300000000000000000001105"
KUBAI_BUILD = "200000000000000000001105"
APP_KUBAI_BUILD = "200000000000000000001106"

# Every generated id must be unique and exactly 24 hex chars: a
# duplicate makes Xcode silently drop a file from the build (see the
# 30../40.. collision above), and an overflowed id corrupts the
# project. Fail loudly here instead of in CI.
_all_ids = (
    list(core_refs.values()) + list(plugin_refs.values())
    + list(core_builds.values()) + list(plugin_builds.values())
    + [KIT_REF, KIT_BUILD, STRINGS_VARIANT, STRINGS_ZH, STRINGS_EN, STRINGS_HANT, STRINGS_JA, STRINGS_KO, PLIST_REF]
    + RESOURCE_IDS + RESOURCE_BUILDS + C_IDS + C_BUILDS
    + list(app_refs.values()) + list(app_builds.values())
    + list(app_shared_builds.values())
    + [APP_C_BUILD, APP_STRINGS_BUILD, ASSETS_REF, ASSETS_BUILD,
       APP_PLIST_REF, INFOPLIST_VARIANT, INFOPLIST_ZH, INFOPLIST_EN, INFOPLIST_HANT, INFOPLIST_JA, INFOPLIST_KO,
       APP_INFOPLIST_BUILD, KUBAI_REF, KUBAI_BUILD, APP_KUBAI_BUILD] + APP_RESOURCE_BUILDS
)
assert len(_all_ids) == len(set(_all_ids)), \
    "duplicate xcodeproj id: %s" % sorted({i for i in _all_ids if _all_ids.count(i) > 1})
assert all(len(i) == 24 for i in _all_ids), "xcodeproj id is not 24 hex chars"
FRAMEWORK_PRODUCT = "10000000000000000000000D"

ALL_SWIFT = CORE_FILES + PLUGIN_FILES


def ref(f):
    return core_refs.get(f) or plugin_refs[f]


def build(f):
    return core_builds.get(f) or plugin_builds[f]


def path_of(f):
    return '"URLSession+Compat.swift"' if f == "URLSession+Compat.swift" else f


build_files = "\n".join(
    "\t\t%s /* %s in Sources */ = {isa = PBXBuildFile; fileRef = %s /* %s */; };"
    % (build(f), f, ref(f), f) for f in ALL_SWIFT)
build_files += (
    "\n\t\t%s /* GnoixPluginKit.framework in Frameworks */ = {isa = PBXBuildFile; fileRef = %s /* GnoixPluginKit.framework */; };"
    % (KIT_BUILD, KIT_REF))
build_files += (
    "\n\t\t%s /* Localizable.strings in Resources */ = {isa = PBXBuildFile; fileRef = %s /* Localizable.strings */; };"
    % ("200000000000000000000021", STRINGS_VARIANT))
build_files += "\n" + "\n".join(
    "\t\t%s /* %s in Resources */ = {isa = PBXBuildFile; fileRef = %s /* %s */; };"
    % (RESOURCE_BUILDS[i], name, RESOURCE_IDS[i], name) for i, (name, _) in enumerate(RESOURCE_FILES))
build_files += "\n" + "\n".join(
    "\t\t%s /* %s in Sources */ = {isa = PBXBuildFile; fileRef = %s /* %s */; };"
    % (C_BUILDS[i], name, C_IDS[i], name) for i, (name, _, compiled) in enumerate(C_FILES) if compiled)
build_files += (
    "\n\t\t%s /* Kubai.xcassets in Resources */ = {isa = PBXBuildFile; fileRef = %s /* Kubai.xcassets */; };"
    % (KUBAI_BUILD, KUBAI_REF))
# App-target build files (dual product): app layer + shared sources
# + C kernel + resources, all distinct build entries from the
# plugin target's.
build_files += "\n" + "\n".join(
    "\t\t%s /* %s in Sources */ = {isa = PBXBuildFile; fileRef = %s /* %s */; };"
    % (app_builds[f], f, app_refs[f], f) for f in APP_FILES)
build_files += "\n" + "\n".join(
    "\t\t%s /* %s in Sources */ = {isa = PBXBuildFile; fileRef = %s /* %s */; };"
    % (app_shared_builds[f], f, ref(f), f) for f in APP_SHARED)
build_files += (
    "\n\t\t%s /* MusicSound.c in Sources */ = {isa = PBXBuildFile; fileRef = %s /* MusicSound.c */; };"
    % (APP_C_BUILD, C_IDS[0]))
build_files += (
    "\n\t\t%s /* Localizable.strings in Resources */ = {isa = PBXBuildFile; fileRef = %s /* Localizable.strings */; };"
    % (APP_STRINGS_BUILD, STRINGS_VARIANT))
build_files += "\n" + "\n".join(
    "\t\t%s /* %s in Resources */ = {isa = PBXBuildFile; fileRef = %s /* %s */; };"
    % (APP_RESOURCE_BUILDS[i], name, RESOURCE_IDS[i], name) for i, (name, _) in enumerate(RESOURCE_FILES))
build_files += (
    "\n\t\t%s /* Assets.xcassets in Resources */ = {isa = PBXBuildFile; fileRef = %s /* Assets.xcassets */; };"
    % (ASSETS_BUILD, ASSETS_REF))
build_files += (
    "\n\t\t%s /* InfoPlist.strings in Resources */ = {isa = PBXBuildFile; fileRef = %s /* InfoPlist.strings */; };"
    % (APP_INFOPLIST_BUILD, INFOPLIST_VARIANT))
build_files += (
    "\n\t\t%s /* Kubai.xcassets in Resources */ = {isa = PBXBuildFile; fileRef = %s /* Kubai.xcassets */; };"
    % (APP_KUBAI_BUILD, KUBAI_REF))
# Widget extension (Yingxia project.yml:80-102 shape): the
# AlohaWidgets app-extension compiles Widgets/Extension +
# Widgets/Shared + Widgets/Resources; the app compiles the
# shared file too (publisher + command channel) and embeds the
# appex. Ids in the 003xxx band, clear of every other band.
WIDGET_BUILD_FILES = (
    "\n\t\t200000000000000000003000 /* AlohaWidgets.swift in Sources */ = {isa = PBXBuildFile; fileRef = 300000000000000000003000 /* AlohaWidgets.swift */; };"
    "\n\t\t200000000000000000003001 /* AlohaWidgetShared.swift in Sources */ = {isa = PBXBuildFile; fileRef = 300000000000000000003001 /* AlohaWidgetShared.swift */; };"
    "\n\t\t200000000000000000003002 /* AlohaWidgetShared.swift in Sources */ = {isa = PBXBuildFile; fileRef = 300000000000000000003001 /* AlohaWidgetShared.swift */; };"
    "\n\t\t200000000000000000003010 /* Localizable.strings in Resources */ = {isa = PBXBuildFile; fileRef = 300000000000000000003010 /* Localizable.strings */; };"
    "\n\t\t200000000000000000003020 /* AlohaWidgets.appex in Embed App Extensions */ = {isa = PBXBuildFile; fileRef = 10000000000000000000020D /* AlohaWidgets.appex */; settings = {ATTRIBUTES = (RemoveHeadersOnCopy, ); }; };"
)
build_files += WIDGET_BUILD_FILES

file_refs = "\n".join(
    "\t\t%s /* %s */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = %s; sourceTree = \"<group>\"; };"
    % (ref(f), f, path_of(f)) for f in ALL_SWIFT)
file_refs += (
    "\n\t\t%s /* zh-Hans */ = {isa = PBXFileReference; lastKnownFileType = text.plist.strings; name = \"zh-Hans\"; path = \"zh-Hans.lproj/Localizable.strings\"; sourceTree = \"<group>\"; };"
    % STRINGS_ZH)
file_refs += (
    "\n\t\t%s /* en */ = {isa = PBXFileReference; lastKnownFileType = text.plist.strings; name = en; path = \"en.lproj/Localizable.strings\"; sourceTree = \"<group>\"; };"
    % STRINGS_EN)
for _lang, _id in (("zh-Hant", STRINGS_HANT), ("ja", STRINGS_JA), ("ko", STRINGS_KO)):
    file_refs += (
        "\n\t\t%s /* %s */ = {isa = PBXFileReference; lastKnownFileType = text.plist.strings; name = \"%s\"; path = \"%s.lproj/Localizable.strings\"; sourceTree = \"<group>\"; };"
        % (_id, _lang, _lang, _lang))
file_refs += (
    "\n\t\t%s /* GnoixPluginKit.framework */ = {isa = PBXFileReference; lastKnownFileType = wrapper.framework; name = GnoixPluginKit.framework; path = \"$(GNOIX_PATH)/GnoixPluginKit.framework\"; sourceTree = SOURCE_ROOT; };"
    % KIT_REF)
file_refs += (
    "\n\t\t%s /* GnoixPlugin-Info.plist */ = {isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = \"GnoixPlugin-Info.plist\"; sourceTree = \"<group>\"; };"
    % PLIST_REF)
file_refs += "\n" + "\n".join(
    "\t\t%s /* %s */ = {isa = PBXFileReference; lastKnownFileType = %s; path = %s; sourceTree = \"<group>\"; };"
    % (RESOURCE_IDS[i], name, kind, name) for i, (name, kind) in enumerate(RESOURCE_FILES))
file_refs += "\n" + "\n".join(
    "\t\t%s /* %s */ = {isa = PBXFileReference; lastKnownFileType = %s; path = \"%s\"; sourceTree = \"<group>\"; };"
    % (C_IDS[i], name, kind, name if compiled else "include/" + name)
    for i, (name, kind, compiled) in enumerate(C_FILES))
file_refs += "\n" + "\n".join(
    "\t\t%s /* %s */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = %s; sourceTree = \"<group>\"; };"
    % (app_refs[f], f, f) for f in APP_FILES)
file_refs += (
    "\n\t\t%s /* Assets.xcassets */ = {isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; path = Assets.xcassets; sourceTree = \"<group>\"; };"
    % ASSETS_REF)
file_refs += (
    "\n\t\t%s /* Info.plist */ = {isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = \"<group>\"; };"
    % APP_PLIST_REF)
file_refs += (
    "\n\t\t%s /* Kubai.xcassets */ = {isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; path = Kubai.xcassets; sourceTree = \"<group>\"; };"
    % KUBAI_REF)
file_refs += (
    "\n\t\t%s /* zh-Hans */ = {isa = PBXFileReference; lastKnownFileType = text.plist.strings; name = \"zh-Hans\"; path = \"zh-Hans.lproj/InfoPlist.strings\"; sourceTree = \"<group>\"; };"
    % INFOPLIST_ZH)
file_refs += (
    "\n\t\t%s /* en */ = {isa = PBXFileReference; lastKnownFileType = text.plist.strings; name = en; path = \"en.lproj/InfoPlist.strings\"; sourceTree = \"<group>\"; };"
    % INFOPLIST_EN)
for _lang, _id in (("zh-Hant", INFOPLIST_HANT), ("ja", INFOPLIST_JA), ("ko", INFOPLIST_KO)):
    file_refs += (
        "\n\t\t%s /* %s */ = {isa = PBXFileReference; lastKnownFileType = text.plist.strings; name = \"%s\"; path = \"%s.lproj/InfoPlist.strings\"; sourceTree = \"<group>\"; };"
        % (_id, _lang, _lang, _lang))
file_refs += (
    "\n\t\t300000000000000000003000 /* AlohaWidgets.swift */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = AlohaWidgets.swift; sourceTree = \"<group>\"; };"
    "\n\t\t300000000000000000003001 /* AlohaWidgetShared.swift */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = AlohaWidgetShared.swift; sourceTree = \"<group>\"; };"
    "\n\t\t300000000000000000003002 /* Info.plist */ = {isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = \"<group>\"; };"
    "\n\t\t300000000000000000003003 /* AlohaWidgets.entitlements */ = {isa = PBXFileReference; lastKnownFileType = text.plist.entitlements; path = AlohaWidgets.entitlements; sourceTree = \"<group>\"; };"
)
for _lang, _id in (("zh-Hans", "300000000000000000003011"), ("en", "300000000000000000003012"),
                   ("zh-Hant", "300000000000000000003013"), ("ja", "300000000000000000003014"),
                   ("ko", "300000000000000000003015")):
    file_refs += (
        "\n\t\t%s /* %s */ = {isa = PBXFileReference; lastKnownFileType = text.plist.strings; name = \"%s\"; path = \"%s.lproj/Localizable.strings\"; sourceTree = \"<group>\"; };"
        % (_id, _lang, _lang, _lang))

app_children = ",\n".join(
    ["\t\t\t\t%s /* %s */" % (app_refs[f], f) for f in APP_FILES] +
    ["\t\t\t\t%s /* Assets.xcassets */" % ASSETS_REF,
     "\t\t\t\t%s /* Info.plist */" % APP_PLIST_REF])
app_sources_files = ",\n".join(
    ["\t\t\t\t%s /* %s in Sources */" % (app_builds[f], f) for f in APP_FILES] +
    ["\t\t\t\t200000000000000000003002 /* AlohaWidgetShared.swift in Sources */"] +
    ["\t\t\t\t%s /* %s in Sources */" % (app_shared_builds[f], f) for f in APP_SHARED] +
    ["\t\t\t\t%s /* MusicSound.c in Sources */" % APP_C_BUILD])
app_resources_files = ",\n".join(
    ["%s /* Localizable.strings in Resources */" % APP_STRINGS_BUILD] +
    ["\t\t\t\t%s /* %s in Resources */" % (APP_RESOURCE_BUILDS[i], name)
     for i, (name, _) in enumerate(RESOURCE_FILES)] +
    ["\t\t\t\t%s /* Assets.xcassets in Resources */" % ASSETS_BUILD,
     "\t\t\t\t%s /* InfoPlist.strings in Resources */" % APP_INFOPLIST_BUILD,
     "\t\t\t\t%s /* Kubai.xcassets in Resources */" % APP_KUBAI_BUILD])

# NOTE: items carry NO trailing comma — ",\n".join() supplies the
# separators. A trailing comma here produced `,,` between items, which
# is an empty array element and makes xcodebuild reject the whole
# project as corrupt ("cannot be parsed", CI run 47773729733).
core_children = ",\n".join(
    "\t\t\t\t%s /* %s */" % (ref(f), f) for f in CORE_FILES)
plugin_children = ",\n".join(
    "\t\t\t\t%s /* %s */" % (ref(f), f) for f in PLUGIN_FILES)
c_children = ",\n".join(
    "\t\t\t\t%s /* %s */" % (C_IDS[i], name) for i, (name, _, _) in enumerate(C_FILES))
sources_files = ",\n".join(
    ["\t\t\t\t%s /* %s in Sources */" % (build(f), f) for f in ALL_SWIFT] +
    ["\t\t\t\t%s /* %s in Sources */" % (C_BUILDS[i], name)
     for i, (name, _, compiled) in enumerate(C_FILES) if compiled])

# The Resources group children and the Resources build phase
# files: the strings variant first, then the six loose resources.
# The first item carries no leading tabs here — the template
# supplies them — the rest do.
resources_group_children = ",\n".join(
    ["%s /* Localizable.strings */" % STRINGS_VARIANT] +
    ["\t\t\t\t%s /* %s */" % (RESOURCE_IDS[i], name) for i, (name, _) in enumerate(RESOURCE_FILES)] +
    ["\t\t\t\t%s /* Kubai.xcassets */" % KUBAI_REF])
resources_phase_files = ",\n".join(
    ["200000000000000000000021 /* Localizable.strings in Resources */"] +
    ["\t\t\t\t%s /* %s in Resources */" % (RESOURCE_BUILDS[i], name) for i, (name, _) in enumerate(RESOURCE_FILES)] +
    ["\t\t\t\t%s /* Kubai.xcassets in Resources */" % KUBAI_BUILD])

pbxproj = """// !$*UTF8*$!
{
\tarchiveVersion = 1;
\tclasses = {
\t};
\tobjectVersion = 56;
\tobjects = {

/* Begin PBXBuildFile section */
%s
/* End PBXBuildFile section */

/* Begin PBXFileReference section */
\t\t%s /* AlohaPlugin.framework */ = {isa = PBXFileReference; explicitFileType = wrapper.framework; includeInIndex = 0; path = AlohaPlugin.framework; sourceTree = BUILT_PRODUCTS_DIR; };
\t\t10000000000000000000010D /* Aloha.app */ = {isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = Aloha.app; sourceTree = BUILT_PRODUCTS_DIR; };
\t\t10000000000000000000020D /* AlohaWidgets.appex */ = {isa = PBXFileReference; explicitFileType = wrapper.app-extension; includeInIndex = 0; path = AlohaWidgets.appex; sourceTree = BUILT_PRODUCTS_DIR; };
%s
/* End PBXFileReference section */

/* Begin PBXFrameworksBuildPhase section */
\t\t100000000000000000000004 /* Frameworks */ = {
\t\t\tisa = PBXFrameworksBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
\t\t\t\t%s /* GnoixPluginKit.framework in Frameworks */,
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t};
\t\t100000000000000000000104 /* Frameworks */ = {
\t\t\tisa = PBXFrameworksBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t};
\t\t100000000000000000000204 /* Frameworks */ = {
\t\t\tisa = PBXFrameworksBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t};
/* End PBXFrameworksBuildPhase section */

/* Begin PBXContainerItemProxy section */
\t\t100000000000000000000207 /* PBXContainerItemProxy */ = {
\t\t\tisa = PBXContainerItemProxy;
\t\t\tcontainerPortal = 100000000000000000000001 /* Project object */;
\t\t\tproxyType = 1;
\t\t\tremoteGlobalIDString = 100000000000000000000202;
\t\t\tremoteInfo = AlohaWidgets;
\t\t};
/* End PBXContainerItemProxy section */

/* Begin PBXCopyFilesBuildPhase section */
\t\t100000000000000000000206 /* Embed App Extensions */ = {
\t\t\tisa = PBXCopyFilesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tdstPath = "";
\t\t\tdstSubfolderSpec = 13;
\t\t\tfiles = (
\t\t\t\t200000000000000000003020 /* AlohaWidgets.appex in Embed App Extensions */,
\t\t\t);
\t\t\tname = "Embed App Extensions";
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t};
/* End PBXCopyFilesBuildPhase section */

/* Begin PBXGroup section */
\t\t100000000000000000000006 = {
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\t100000000000000000000106 /* App */,
\t\t\t\t100000000000000000000220 /* Widgets */,
\t\t\t\t100000000000000000000007 /* Sources */,
\t\t\t\t10000000000000000000000A /* Resources */,
\t\t\t\t10000000000000000000000B /* Frameworks */,
\t\t\t\t10000000000000000000000C /* Products */,
\t\t\t\t%s /* GnoixPlugin-Info.plist */,
\t\t\t);
\t\t\tsourceTree = "<group>";
\t\t};
\t\t100000000000000000000007 /* Sources */ = {
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\t100000000000000000000008 /* AlohaCore */,
\t\t\t\t100000000000000000000009 /* AlohaUI */,
\t\t\t\t10000000000000000000000F /* AlohaSoundC */,
\t\t\t);
\t\t\tpath = Sources;
\t\t\tsourceTree = "<group>";
\t\t};
\t\t100000000000000000000008 /* AlohaCore */ = {
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
%s
\t\t\t);
\t\t\tpath = AlohaCore;
\t\t\tsourceTree = "<group>";
\t\t};
\t\t100000000000000000000009 /* AlohaUI */ = {
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
%s
\t\t\t);
\t\t\tpath = AlohaUI;
\t\t\tsourceTree = "<group>";
\t\t};
\t\t10000000000000000000000F /* AlohaSoundC */ = {
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
%s
\t\t\t);
\t\t\tpath = AlohaSoundC;
\t\t\tsourceTree = "<group>";
\t\t};
\t\t100000000000000000000106 /* App */ = {
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
%s
\t\t\t);
\t\t\tpath = App;
\t\t\tsourceTree = "<group>";
\t\t};
\t\t100000000000000000000220 /* Widgets */ = {
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\t100000000000000000000221 /* Extension */,
\t\t\t\t100000000000000000000222 /* Shared */,
\t\t\t\t100000000000000000000223 /* Resources */,
\t\t\t);
\t\t\tpath = Widgets;
\t\t\tsourceTree = "<group>";
\t\t};
\t\t100000000000000000000221 /* Extension */ = {
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\t300000000000000000003000 /* AlohaWidgets.swift */,
\t\t\t\t300000000000000000003002 /* Info.plist */,
\t\t\t\t300000000000000000003003 /* AlohaWidgets.entitlements */,
\t\t\t);
\t\t\tpath = Extension;
\t\t\tsourceTree = "<group>";
\t\t};
\t\t100000000000000000000222 /* Shared */ = {
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\t300000000000000000003001 /* AlohaWidgetShared.swift */,
\t\t\t);
\t\t\tpath = Shared;
\t\t\tsourceTree = "<group>";
\t\t};
\t\t100000000000000000000223 /* Resources */ = {
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\t300000000000000000003010 /* Localizable.strings */,
\t\t\t);
\t\t\tpath = Resources;
\t\t\tsourceTree = "<group>";
\t\t};
\t\t10000000000000000000000A /* Resources */ = {
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\t%s,
\t\t\t\t%s /* InfoPlist.strings */,
\t\t\t);
\t\t\tpath = Resources;
\t\t\tsourceTree = "<group>";
\t\t};
\t\t10000000000000000000000B /* Frameworks */ = {
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\t%s /* GnoixPluginKit.framework */,
\t\t\t);
\t\t\tname = Frameworks;
\t\t\tsourceTree = "<group>";
\t\t};
\t\t10000000000000000000000C /* Products */ = {
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\t%s /* AlohaPlugin.framework */,
\t\t\t\t10000000000000000000010D /* Aloha.app */,
\t\t\t\t10000000000000000000020D /* AlohaWidgets.appex */,
\t\t\t);
\t\t\tname = Products;
\t\t\tsourceTree = "<group>";
\t\t};
/* End PBXGroup section */

/* Begin PBXNativeTarget section */
\t\t100000000000000000000002 /* AlohaPlugin */ = {
\t\t\tisa = PBXNativeTarget;
\t\t\tbuildConfigurationList = 100000000000000000000011 /* Build configuration list for PBXNativeTarget "AlohaPlugin" */;
\t\t\tbuildPhases = (
\t\t\t\t100000000000000000000003 /* Sources */,
\t\t\t\t100000000000000000000004 /* Frameworks */,
\t\t\t\t100000000000000000000005 /* Resources */,
\t\t\t);
\t\t\tbuildRules = (
\t\t\t);
\t\t\tdependencies = (
\t\t\t);
\t\t\tname = AlohaPlugin;
\t\t\tproductName = AlohaPlugin;
\t\t\tproductReference = %s /* AlohaPlugin.framework */;
\t\t\tproductType = "com.apple.product-type.framework";
\t\t};
\t\t100000000000000000000102 /* Aloha */ = {
\t\t\tisa = PBXNativeTarget;
\t\t\tbuildConfigurationList = 100000000000000000000110 /* Build configuration list for PBXNativeTarget "Aloha" */;
\t\t\tbuildPhases = (
\t\t\t\t100000000000000000000103 /* Sources */,
\t\t\t\t100000000000000000000104 /* Frameworks */,
\t\t\t\t100000000000000000000105 /* Resources */,
\t\t\t\t100000000000000000000206 /* Embed App Extensions */,
\t\t\t);
\t\t\tbuildRules = (
\t\t\t);
\t\t\tdependencies = (
\t\t\t\t100000000000000000000208 /* PBXTargetDependency */,
\t\t\t);
\t\t\tname = Aloha;
\t\t\tproductName = Aloha;
\t\t\tproductReference = 10000000000000000000010D /* Aloha.app */;
\t\t\tproductType = "com.apple.product-type.application";
\t\t};
\t\t100000000000000000000202 /* AlohaWidgets */ = {
\t\t\tisa = PBXNativeTarget;
\t\t\tbuildConfigurationList = 100000000000000000000210 /* Build configuration list for PBXNativeTarget "AlohaWidgets" */;
\t\t\tbuildPhases = (
\t\t\t\t100000000000000000000203 /* Sources */,
\t\t\t\t100000000000000000000204 /* Frameworks */,
\t\t\t\t100000000000000000000205 /* Resources */,
\t\t\t);
\t\t\tbuildRules = (
\t\t\t);
\t\t\tdependencies = (
\t\t\t);
\t\t\tname = AlohaWidgets;
\t\t\tproductName = AlohaWidgets;
\t\t\tproductReference = 10000000000000000000020D /* AlohaWidgets.appex */;
\t\t\tproductType = "com.apple.product-type.app-extension";
\t\t};
/* End PBXNativeTarget section */

/* Begin PBXTargetDependency section */
\t\t100000000000000000000208 /* PBXTargetDependency */ = {
\t\t\tisa = PBXTargetDependency;
\t\t\ttarget = 100000000000000000000202 /* AlohaWidgets */;
\t\t\ttargetProxy = 100000000000000000000207 /* PBXContainerItemProxy */;
\t\t};
/* End PBXTargetDependency section */

/* Begin PBXProject section */
\t\t100000000000000000000001 /* Project object */ = {
\t\t\tisa = PBXProject;
\t\t\tattributes = {
\t\t\t\tBuildIndependentTargetsInParallel = 1;
\t\t\t\tLastUpgradeCheck = 1500;
\t\t\t\tTargetAttributes = {
\t\t\t\t\t100000000000000000000002 /* AlohaPlugin */ = {
\t\t\t\t\t\tCreatedOnToolsVersion = 15.0;
\t\t\t\t\t};
\t\t\t\t\t100000000000000000000102 /* Aloha */ = {
\t\t\t\t\t\tCreatedOnToolsVersion = 15.0;
\t\t\t\t\t};
\t\t\t\t\t100000000000000000000202 /* AlohaWidgets */ = {
\t\t\t\t\t\tCreatedOnToolsVersion = 15.0;
\t\t\t\t\t};
\t\t\t\t};
\t\t\t};
\t\t\tbuildConfigurationList = 100000000000000000000010 /* Build configuration list for PBXProject "AlohaPlugin" */;
\t\t\tcompatibilityVersion = "Xcode 14.0";
\t\t\tdevelopmentRegion = zh-Hans;
\t\t\thasScannedForEncodings = 0;
\t\t\tknownRegions = (
\t\t\t\ten,
\t\t\t\tzh-Hans,
\t\t\t\tzh-Hant,
\t\t\t\tja,
\t\t\t\tko,
\t\t\t\tBase,
\t\t\t);
\t\t\tmainGroup = 100000000000000000000006;
\t\t\tproductRefGroup = 10000000000000000000000C /* Products */;
\t\t\tprojectDirPath = "";
\t\t\tprojectRoot = "";
\t\t\ttargets = (
\t\t\t\t100000000000000000000002 /* AlohaPlugin */,
\t\t\t\t100000000000000000000102 /* Aloha */,
\t\t\t\t100000000000000000000202 /* AlohaWidgets */,
\t\t\t);
\t\t};
/* End PBXProject section */

/* Begin PBXResourcesBuildPhase section */
\t\t100000000000000000000005 /* Resources */ = {
\t\t\tisa = PBXResourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
\t\t\t\t%s,
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t};
\t\t100000000000000000000105 /* Resources */ = {
\t\t\tisa = PBXResourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
\t\t\t\t%s,
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t};
\t\t100000000000000000000205 /* Resources */ = {
\t\t\tisa = PBXResourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
\t\t\t\t200000000000000000003010 /* Localizable.strings in Resources */,
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t};
/* End PBXResourcesBuildPhase section */

/* Begin PBXSourcesBuildPhase section */
\t\t100000000000000000000003 /* Sources */ = {
\t\t\tisa = PBXSourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
%s
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t};
\t\t100000000000000000000103 /* Sources */ = {
\t\t\tisa = PBXSourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
%s
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t};
\t\t100000000000000000000203 /* Sources */ = {
\t\t\tisa = PBXSourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
\t\t\t\t200000000000000000003000 /* AlohaWidgets.swift in Sources */,
\t\t\t\t200000000000000000003001 /* AlohaWidgetShared.swift in Sources */,
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t};
/* End PBXSourcesBuildPhase section */

/* Begin PBXVariantGroup section */
\t\t%s /* Localizable.strings */ = {
\t\t\tisa = PBXVariantGroup;
\t\t\tchildren = (
\t\t\t\t%s /* zh-Hans */,
\t\t\t\t%s /* en */,
\t\t\t\t%s /* zh-Hant */,
\t\t\t\t%s /* ja */,
\t\t\t\t%s /* ko */,
\t\t\t);
\t\t\tname = Localizable.strings;
\t\t\tsourceTree = "<group>";
\t\t};
\t\t%s /* InfoPlist.strings */ = {
\t\t\tisa = PBXVariantGroup;
\t\t\tchildren = (
\t\t\t\t%s /* zh-Hans */,
\t\t\t\t%s /* en */,
\t\t\t\t%s /* zh-Hant */,
\t\t\t\t%s /* ja */,
\t\t\t\t%s /* ko */,
\t\t\t);
\t\t\tname = InfoPlist.strings;
\t\t\tsourceTree = "<group>";
\t\t};
\t\t300000000000000000003010 /* Localizable.strings */ = {
\t\t\tisa = PBXVariantGroup;
\t\t\tchildren = (
\t\t\t\t300000000000000000003011 /* zh-Hans */,
\t\t\t\t300000000000000000003012 /* en */,
\t\t\t\t300000000000000000003013 /* zh-Hant */,
\t\t\t\t300000000000000000003014 /* ja */,
\t\t\t\t300000000000000000003015 /* ko */,
\t\t\t);
\t\t\tname = Localizable.strings;
\t\t\tsourceTree = "<group>";
\t\t};
/* End PBXVariantGroup section */

/* Begin XCBuildConfiguration section */
\t\t100000000000000000000012 /* Debug */ = {
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {
\t\t\t\tALWAYS_SEARCH_USER_PATHS = NO;
\t\t\t\tCLANG_ENABLE_MODULES = YES;
\t\t\t\tCODE_SIGN_STYLE = Automatic;
\t\t\t\tCURRENT_PROJECT_VERSION = 1;
\t\t\t\tDEVELOPMENT_TEAM = "";
\t\t\t\t// Directory containing a built GnoixPluginKit.framework.
\t\t\t\t// Override on the command line: GNOIX_PATH=/path/to/dir
\t\t\t\tGNOIX_PATH = "$(SRCROOT)/../Gnoix";
\t\t\t\tMARKETING_VERSION = 1.0.0;
\t\t\t\tSWIFT_VERSION = 5.0;
\t\t\t};
\t\t\tname = Debug;
\t\t};
\t\t100000000000000000000013 /* Release */ = {
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {
\t\t\t\tALWAYS_SEARCH_USER_PATHS = NO;
\t\t\t\tCLANG_ENABLE_MODULES = YES;
\t\t\t\tCODE_SIGN_STYLE = Automatic;
\t\t\t\tCURRENT_PROJECT_VERSION = 1;
\t\t\t\tDEVELOPMENT_TEAM = "";
\t\t\t\t// Directory containing a built GnoixPluginKit.framework.
\t\t\t\t// Override on the command line: GNOIX_PATH=/path/to/dir
\t\t\t\tGNOIX_PATH = "$(SRCROOT)/../Gnoix";
\t\t\t\tMARKETING_VERSION = 1.0.0;
\t\t\t\tSWIFT_VERSION = 5.0;
\t\t\t};
\t\t\tname = Release;
\t\t};
\t\t100000000000000000000014 /* Debug */ = {
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {
\t\t\t\tCODE_SIGN_IDENTITY = "";
\t\t\t\tCODE_SIGN_STYLE = Automatic;
\t\t\t\tDEBUG_INFORMATION_FORMAT = dwarf;
\t\t\t\tDEFINES_MODULE = YES;
\t\t\t\tDYLIB_COMPATIBILITY_VERSION = 1;
\t\t\t\tDYLIB_CURRENT_VERSION = 1;
\t\t\t\tDYLIB_INSTALL_NAME_BASE = "@rpath";
\t\t\t\t// Kingfisher is a GnoixPluginKit dependency; Xcode 26
\t\t\t\t// puts its framework in a Kingfisher/ subfolder of the
\t\t\t\t// products dir, and Swift 6.2's dependency scanner
\t\t\t\t// refuses to build without it on the search path
\t\t\t\t// ("unable to resolve module dependency:
\t\t\t\t// 'Kingfisher'"). A missing dir is ignored, so this
\t\t\t\t// stays harmless on older Xcodes.
\t\t\t\tFRAMEWORK_SEARCH_PATHS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"$(GNOIX_PATH)",
\t\t\t\t\t"$(GNOIX_PATH)/Kingfisher",
\t\t\t\t);
\t\t\t\tHEADER_SEARCH_PATHS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"$(SRCROOT)/Sources/AlohaSoundC/include",
\t\t\t\t);
\t\t\t\tINFOPLIST_FILE = "GnoixPlugin-Info.plist";
\t\t\t\tINSTALL_PATH = "$(LOCAL_LIBRARY_DIR)/Frameworks";
\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 17.0;
\t\t\t\tLD_RUNPATH_SEARCH_PATHS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"@executable_path/Frameworks",
\t\t\t\t\t"@loader_path/Frameworks",
\t\t\t\t);
\t\t\t\tMACH_O_TYPE = mh_dylib;
\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = com.gnoix.plugin.aloha;
\t\t\t\tPRODUCT_NAME = "$(TARGET_NAME)";
\t\t\t\tSDKROOT = iphoneos;
\t\t\t\tSWIFT_INCLUDE_PATHS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"$(SRCROOT)/Sources/AlohaSoundC/include",
\t\t\t\t);
\t\t\t\tSKIP_INSTALL = YES;
\t\t\t\tSUPPORTS_MACCATALYST = NO;
\t\t\t\tSWIFT_OPTIMIZATION_LEVEL = "-Onone";
\t\t\t\tTARGETED_DEVICE_FAMILY = "1,2";
\t\t\t};
\t\t\tname = Debug;
\t\t};
\t\t100000000000000000000015 /* Release */ = {
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {
\t\t\t\tASSETCATALOG_COMPILER_OPTIMIZATION = space;
\t\t\t\tCODE_SIGN_IDENTITY = "";
\t\t\t\tCODE_SIGN_STYLE = Automatic;
\t\t\t\tDEAD_CODE_STRIPPING = YES;
\t\t\t\tDEBUG_INFORMATION_FORMAT = "dwarf-with-dsym";
\t\t\t\tDEFINES_MODULE = YES;
\t\t\t\t// Packaging copies a plain Release build (no archive),
\t\t\t\t// which never strips: the shipped binary carried its
\t\t\t\t// whole symbol table (~16 MB of __LINKEDIT). Deployment
\t\t\t\t// postprocessing makes the plain build strip in place;
\t\t\t\t// non-global keeps exported symbols, and the entry
\t\t\t\t// class is found via ObjC metadata, not the symtab.
\t\t\t\tDEPLOYMENT_POSTPROCESSING = YES;
\t\t\t\tENABLE_TESTABILITY = NO;
\t\t\t\tDYLIB_COMPATIBILITY_VERSION = 1;
\t\t\t\tDYLIB_CURRENT_VERSION = 1;
\t\t\t\tDYLIB_INSTALL_NAME_BASE = "@rpath";
\t\t\t\t// Kingfisher is a GnoixPluginKit dependency; Xcode 26
\t\t\t\t// puts its framework in a Kingfisher/ subfolder of the
\t\t\t\t// products dir, and Swift 6.2's dependency scanner
\t\t\t\t// refuses to build without it on the search path
\t\t\t\t// ("unable to resolve module dependency:
\t\t\t\t// 'Kingfisher'"). A missing dir is ignored, so this
\t\t\t\t// stays harmless on older Xcodes.
\t\t\t\tFRAMEWORK_SEARCH_PATHS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"$(GNOIX_PATH)",
\t\t\t\t\t"$(GNOIX_PATH)/Kingfisher",
\t\t\t\t);
\t\t\t\tHEADER_SEARCH_PATHS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"$(SRCROOT)/Sources/AlohaSoundC/include",
\t\t\t\t);
\t\t\t\tGCC_OPTIMIZATION_LEVEL = s;
\t\t\t\tINFOPLIST_FILE = "GnoixPlugin-Info.plist";
\t\t\t\tINFOPLIST_KEY_NSHumanReadableCopyright = "";
\t\t\t\tINSTALL_PATH = "$(LOCAL_LIBRARY_DIR)/Frameworks";
\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 17.0;
\t\t\t\tLD_RUNPATH_SEARCH_PATHS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"@executable_path/Frameworks",
\t\t\t\t\t"@loader_path/Frameworks",
\t\t\t\t);
\t\t\t\tMACH_O_TYPE = mh_dylib;
\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = com.gnoix.plugin.aloha;
\t\t\t\tPRODUCT_NAME = "$(TARGET_NAME)";
\t\t\t\tSDKROOT = iphoneos;
\t\t\t\tSWIFT_INCLUDE_PATHS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"$(SRCROOT)/Sources/AlohaSoundC/include",
\t\t\t\t);
\t\t\t\tSKIP_INSTALL = YES;
\t\t\t\tSTRIP_INSTALLED_PRODUCT = YES;
\t\t\t\tSTRIP_STYLE = "non-global";
\t\t\t\tSTRIP_SWIFT_SYMBOLS = YES;
\t\t\t\tSUPPORTS_MACCATALYST = NO;
\t\t\t\tSWIFT_COMPILATION_MODE = wholemodule;
\t\t\t\tSWIFT_OPTIMIZATION_LEVEL = "-Osize";\n\t\t\t\t// Slim: no Mirror/reflection use in the codebase;\n\t\t\t\t// dropping reflection metadata saves ~0.8-1 MB.\n\t\t\t\tSWIFT_REFLECTION_METADATA_LEVEL = none;
\t\t\t\tTARGETED_DEVICE_FAMILY = "1,2";
\t\t\t};
\t\t\tname = Release;
\t\t};
\t\t100000000000000000000114 /* Debug */ = {
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {
\t\t\t\tASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES = \"AppIcon-A AppIcon-B AppIcon-C AppIcon-D AppIcon-E AppIcon-F AppIcon-G AppIcon-H\";
\t\t\t\tASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
\t\t\t\tCODE_SIGN_ENTITLEMENTS = "App/Aloha.entitlements";
\t\t\t\tCODE_SIGNING_ALLOWED = NO;
\t\t\t\tCODE_SIGNING_REQUIRED = NO;
\t\t\t\tCURRENT_PROJECT_VERSION = 1;
\t\t\t\tDEBUG_INFORMATION_FORMAT = dwarf;
\t\t\t\tGENERATE_INFOPLIST_FILE = NO;
\t\t\t\tHEADER_SEARCH_PATHS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"$(SRCROOT)/Sources/AlohaSoundC/include",
\t\t\t\t);
\t\t\t\tINFOPLIST_FILE = "App/Info.plist";
\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 17.0;
\t\t\t\tLD_RUNPATH_SEARCH_PATHS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"@executable_path/Frameworks",
\t\t\t\t);
\t\t\t\tMARKETING_VERSION = 1.0.144;
\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = com.aloha.music;
\t\t\t\tPRODUCT_NAME = "$(TARGET_NAME)";
\t\t\t\tSDKROOT = iphoneos;
\t\t\t\tSWIFT_ACTIVE_COMPILATION_CONDITIONS = "ALOHA_APP $(inherited)";
\t\t\t\tSWIFT_INCLUDE_PATHS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"$(SRCROOT)/Sources/AlohaSoundC/include",
\t\t\t\t);
\t\t\t\tSWIFT_OPTIMIZATION_LEVEL = "-Onone";
\t\t\t\tSWIFT_VERSION = 5.0;
\t\t\t\tTARGETED_DEVICE_FAMILY = "1,2";
\t\t\t};
\t\t\tname = Debug;
\t\t};
\t\t100000000000000000000115 /* Release */ = {
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {
\t\t\t\tASSETCATALOG_COMPILER_OPTIMIZATION = space;
\t\t\t\tASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES = \"AppIcon-A AppIcon-B AppIcon-C AppIcon-D AppIcon-E AppIcon-F AppIcon-G AppIcon-H\";
\t\t\t\tASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
\t\t\t\tCODE_SIGN_ENTITLEMENTS = "App/Aloha.entitlements";
\t\t\t\tCODE_SIGNING_ALLOWED = NO;
\t\t\t\tCODE_SIGNING_REQUIRED = NO;
\t\t\t\tCURRENT_PROJECT_VERSION = 1;
\t\t\t\tDEAD_CODE_STRIPPING = YES;
\t\t\t\tDEBUG_INFORMATION_FORMAT = "dwarf-with-dsym";
\t\t\t\t// See the plugin Release config: packaging copies a
\t\t\t\t// plain build, so strip via deployment postprocessing.
\t\t\t\tDEPLOYMENT_POSTPROCESSING = YES;
\t\t\t\tENABLE_TESTABILITY = NO;
\t\t\t\tGCC_OPTIMIZATION_LEVEL = s;
\t\t\t\tGENERATE_INFOPLIST_FILE = NO;
\t\t\t\tHEADER_SEARCH_PATHS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"$(SRCROOT)/Sources/AlohaSoundC/include",
\t\t\t\t);
\t\t\t\tINFOPLIST_FILE = "App/Info.plist";
\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 17.0;
\t\t\t\tLD_RUNPATH_SEARCH_PATHS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"@executable_path/Frameworks",
\t\t\t\t);
\t\t\t\tMARKETING_VERSION = 1.0.144;
\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = com.aloha.music;
\t\t\t\tPRODUCT_NAME = "$(TARGET_NAME)";
\t\t\t\tSDKROOT = iphoneos;
\t\t\t\tSWIFT_ACTIVE_COMPILATION_CONDITIONS = "ALOHA_APP $(inherited)";
\t\t\t\tSWIFT_INCLUDE_PATHS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"$(SRCROOT)/Sources/AlohaSoundC/include",
\t\t\t\t);
\t\t\t\tSTRIP_INSTALLED_PRODUCT = YES;
\t\t\t\tSTRIP_STYLE = all;
\t\t\t\tSTRIP_SWIFT_SYMBOLS = YES;
\t\t\t\tSWIFT_COMPILATION_MODE = wholemodule;
\t\t\t\tSWIFT_OPTIMIZATION_LEVEL = "-Osize";\n\t\t\t\t// Slim: no Mirror/reflection use in the codebase;\n\t\t\t\t// dropping reflection metadata saves ~0.8-1 MB.\n\t\t\t\tSWIFT_REFLECTION_METADATA_LEVEL = none;
\t\t\t\tSWIFT_VERSION = 5.0;
\t\t\t\tTARGETED_DEVICE_FAMILY = "1,2";
\t\t\t};
\t\t\tname = Release;
\t\t};
\t\t100000000000000000000214 /* Debug */ = {
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {
\t\t\t\tAPPLICATION_EXTENSION_API_ONLY = YES;
\t\t\t\tCODE_SIGN_ENTITLEMENTS = "Widgets/Extension/AlohaWidgets.entitlements";
\t\t\t\tCODE_SIGNING_ALLOWED = NO;
\t\t\t\tCODE_SIGNING_REQUIRED = NO;
\t\t\t\tCURRENT_PROJECT_VERSION = 1;
\t\t\t\tDEBUG_INFORMATION_FORMAT = dwarf;
\t\t\t\tGENERATE_INFOPLIST_FILE = NO;
\t\t\t\tINFOPLIST_FILE = "Widgets/Extension/Info.plist";
\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 17.0;
\t\t\t\tLD_RUNPATH_SEARCH_PATHS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"@executable_path/Frameworks",
\t\t\t\t\t"@executable_path/../../Frameworks",
\t\t\t\t);
\t\t\t\tMARKETING_VERSION = 1.0.144;
\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = com.aloha.music.widgets;
\t\t\t\tPRODUCT_NAME = AlohaWidgets;
\t\t\t\tSDKROOT = iphoneos;
\t\t\t\tSKIP_INSTALL = YES;
\t\t\t\tSWIFT_OPTIMIZATION_LEVEL = "-Onone";
\t\t\t\tSWIFT_VERSION = 5.0;
\t\t\t\tTARGETED_DEVICE_FAMILY = "1,2";
\t\t\t};
\t\t\tname = Debug;
\t\t};
\t\t100000000000000000000215 /* Release */ = {
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {
\t\t\t\tAPPLICATION_EXTENSION_API_ONLY = YES;
\t\t\t\tCODE_SIGN_ENTITLEMENTS = "Widgets/Extension/AlohaWidgets.entitlements";
\t\t\t\tCODE_SIGNING_ALLOWED = NO;
\t\t\t\tCODE_SIGNING_REQUIRED = NO;
\t\t\t\tCURRENT_PROJECT_VERSION = 1;
\t\t\t\tDEAD_CODE_STRIPPING = YES;
\t\t\t\tDEBUG_INFORMATION_FORMAT = "dwarf-with-dsym";
\t\t\t\tDEPLOYMENT_POSTPROCESSING = YES;
\t\t\t\tGENERATE_INFOPLIST_FILE = NO;
\t\t\t\tINFOPLIST_FILE = "Widgets/Extension/Info.plist";
\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 17.0;
\t\t\t\tLD_RUNPATH_SEARCH_PATHS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"@executable_path/Frameworks",
\t\t\t\t\t"@executable_path/../../Frameworks",
\t\t\t\t);
\t\t\t\tMARKETING_VERSION = 1.0.144;
\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = com.aloha.music.widgets;
\t\t\t\tPRODUCT_NAME = AlohaWidgets;
\t\t\t\tSDKROOT = iphoneos;
\t\t\t\tSKIP_INSTALL = YES;
\t\t\t\tSTRIP_INSTALLED_PRODUCT = YES;
\t\t\t\tSTRIP_STYLE = all;
\t\t\t\tSTRIP_SWIFT_SYMBOLS = YES;
\t\t\t\tSWIFT_COMPILATION_MODE = wholemodule;
\t\t\t\tSWIFT_OPTIMIZATION_LEVEL = "-Osize";\n\t\t\t\t// Slim: no Mirror/reflection use in the codebase;\n\t\t\t\t// dropping reflection metadata saves ~0.8-1 MB.\n\t\t\t\tSWIFT_REFLECTION_METADATA_LEVEL = none;
\t\t\t\tSWIFT_VERSION = 5.0;
\t\t\t\tTARGETED_DEVICE_FAMILY = "1,2";
\t\t\t};
\t\t\tname = Release;
\t\t};
/* End XCBuildConfiguration section */

/* Begin XCConfigurationList section */
\t\t100000000000000000000010 /* Build configuration list for PBXProject "AlohaPlugin" */ = {
\t\t\tisa = XCConfigurationList;
\t\t\tbuildConfigurations = (
\t\t\t\t100000000000000000000012 /* Debug */,
\t\t\t\t100000000000000000000013 /* Release */,
\t\t\t);
\t\t\tdefaultConfigurationIsVisible = 0;
\t\t\tdefaultConfigurationName = Release;
\t\t};
\t\t100000000000000000000011 /* Build configuration list for PBXNativeTarget "AlohaPlugin" */ = {
\t\t\tisa = XCConfigurationList;
\t\t\tbuildConfigurations = (
\t\t\t\t100000000000000000000014 /* Debug */,
\t\t\t\t100000000000000000000015 /* Release */,
\t\t\t);
\t\t\tdefaultConfigurationIsVisible = 0;
\t\t\tdefaultConfigurationName = Release;
\t\t};
\t\t100000000000000000000110 /* Build configuration list for PBXNativeTarget "Aloha" */ = {
\t\t\tisa = XCConfigurationList;
\t\t\tbuildConfigurations = (
\t\t\t\t100000000000000000000114 /* Debug */,
\t\t\t\t100000000000000000000115 /* Release */,
\t\t\t);
\t\t\tdefaultConfigurationIsVisible = 0;
\t\t\tdefaultConfigurationName = Release;
\t\t};
\t\t100000000000000000000210 /* Build configuration list for PBXNativeTarget "AlohaWidgets" */ = {
\t\t\tisa = XCConfigurationList;
\t\t\tbuildConfigurations = (
\t\t\t\t100000000000000000000214 /* Debug */,
\t\t\t\t100000000000000000000215 /* Release */,
\t\t\t);
\t\t\tdefaultConfigurationIsVisible = 0;
\t\t\tdefaultConfigurationName = Release;
\t\t};
/* End XCConfigurationList section */
\t};
\trootObject = 100000000000000000000001 /* Project object */;
}
""" % (
    # Argument order MUST match the template placeholders top to
    # bottom: build files, framework product, file refs, kit build,
    # plist, then group children (AlohaCore, AlohaUI, AlohaSoundC,
    # App, Resources), variant/kit/product refs, plugin Resources
    # phase, app Resources phase, plugin Sources phase, app Sources
    # phase, then the strings variant groups. A rotated order here
    # put core files under Sources/AlohaUI/, UI files under
    # Sources/AlohaSoundC/ and swapped the two targets' phases
    # (CI run 48871346100: "Build input files cannot be found").
    # check-project.py now resolves every group path + file ref
    # against disk, so a repeat fails locally, not in CI.
    build_files,
    FRAMEWORK_PRODUCT,
    file_refs,
    KIT_BUILD,
    PLIST_REF,
    core_children,
    plugin_children,
    c_children,
    app_children,
    resources_group_children,
    INFOPLIST_VARIANT,
    KIT_REF,
    FRAMEWORK_PRODUCT,
    FRAMEWORK_PRODUCT,
    resources_phase_files,
    app_resources_files,
    sources_files,
    app_sources_files,
    STRINGS_VARIANT,
    STRINGS_ZH,
    STRINGS_EN,
    STRINGS_HANT,
    STRINGS_JA,
    STRINGS_KO,
    INFOPLIST_VARIANT,
    INFOPLIST_ZH,
    INFOPLIST_EN,
    INFOPLIST_HANT,
    INFOPLIST_JA,
    INFOPLIST_KO,
)

out = os.path.join(ROOT, "Aloha.xcodeproj", "project.pbxproj")
with open(out, "w") as f:
    f.write(pbxproj)
print("wrote", out, len(pbxproj), "bytes")
