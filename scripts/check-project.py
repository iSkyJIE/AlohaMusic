#!/usr/bin/env python3
"""Verify the plugin tree is internally consistent (no Xcode needed).

Checks:
  0. project.pbxproj parses as a strict OpenStep (old-style ASCII)
     plist — the format xcodebuild reads. A generator bug once emitted
     `,,` between list items (CI run 47773729733: "project is corrupt"),
     which regex checks cannot see, so the syntax is validated here.
  1. Every .swift file referenced in project.pbxproj exists on disk, and
     every .swift file on disk is referenced (Sources/ only). Every
     file reference's group chain resolves to a path that exists, and
     target membership is right (app excludes the plugin layer,
     plugin excludes App/*) — a rotated generator template once
     resolved core files under Sources/AlohaUI/ (CI 48871346100).
  2. Every L.string("...") key used in Sources/AlohaUI exists
     in BOTH Localizable.strings files (zh-Hans + en).
  3. manifest.json parses; id / entryClass / binaryPath agree with
     GnoixPlugin-Info.plist and with the @objc entry class in source.
  4. Forbidden content: no googlevideo URLs, no Innertube API key
     literals, no hardcoded playlist/video ids in any .swift file.
     (Real playlist ids appear ONLY in README.md / VERIFICATION.md as
     documented test cases, never in code.)
  5. All Swift files have balanced braces/parens (coarse syntax sanity;
     the real compile check is `swift build` for the core).
"""
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
failures = []


def check(condition, message):
    print(("PASS " if condition else "FAIL ") + message)
    if not condition:
        failures.append(message)


# 0. Strict OpenStep plist parser (stdlib only; no Xcode, no pip package).
# The `pbxproj` pip package was tried and rejects even proven,
# Xcode-generated project files (YTDLP/MagicDD), so it cannot tell a good
# pbxproj from a corrupt one. This small parser is validated against
# those same known-good files: it accepts them and rejects `,,`.
class OpenStepError(Exception):
    pass


class _Tokenizer:
    def __init__(self, text):
        self.text = text
        self.i = 0
        self.n = len(text)

    def line(self, pos):
        return self.text.count("\n", 0, pos) + 1

    def skip_ws_comments(self):
        while self.i < self.n:
            c = self.text[self.i]
            if c in " \t\r\n":
                self.i += 1
            elif c == "/" and self.i + 1 < self.n and self.text[self.i + 1] == "/":
                j = self.text.find("\n", self.i)
                self.i = self.n if j == -1 else j + 1
            elif c == "/" and self.i + 1 < self.n and self.text[self.i + 1] == "*":
                j = self.text.find("*/", self.i + 2)
                if j == -1:
                    raise OpenStepError(f"line {self.line(self.i)}: unterminated /* comment")
                self.i = j + 2
            else:
                break

    def next_token(self):
        """(kind, value, pos); kind in { } ( ) = ; , string data EOF."""
        self.skip_ws_comments()
        if self.i >= self.n:
            return ("EOF", None, self.i)
        pos = self.i
        c = self.text[self.i]
        if c in "{}()=;,":
            self.i += 1
            return (c, c, pos)
        if c == '"':
            return ("string", self._quoted(), pos)
        if c == "<":
            j = self.text.find(">", self.i)
            if j == -1:
                raise OpenStepError(f"line {self.line(pos)}: unterminated <data>")
            val = self.text[self.i + 1:j]
            if not re.fullmatch(r"[0-9A-Fa-f \t\r\n]*", val):
                raise OpenStepError(f"line {self.line(pos)}: bad <data> contents")
            self.i = j + 1
            return ("data", val, pos)
        j = self.i
        while j < self.n:
            ch = self.text[j]
            if ch in " \t\r\n{}()=;,\"":
                break
            if ch == "/" and j + 1 < self.n and self.text[j + 1] in "/*":
                break
            j += 1
        if j == self.i:
            raise OpenStepError(f"line {self.line(pos)}: unexpected character {c!r}")
        val = self.text[self.i:j]
        self.i = j
        return ("string", val, pos)

    def _quoted(self):
        out = []
        i = self.i + 1
        while i < self.n:
            c = self.text[i]
            if c == '"':
                self.i = i + 1
                return "".join(out)
            if c == "\\" and i + 1 < self.n:
                nxt = self.text[i + 1]
                mapping = {"n": "\n", "t": "\t", "r": "\r", '"': '"', "\\": "\\"}
                if nxt in mapping:
                    out.append(mapping[nxt])
                    i += 2
                    continue
                if nxt in "Uu":
                    digits = 8 if nxt == "U" else 4
                    hexpart = self.text[i + 2:i + 2 + digits]
                    if len(hexpart) == digits and re.fullmatch(r"[0-9A-Fa-f]+", hexpart):
                        out.append(chr(int(hexpart, 16)))
                        i += 2 + digits
                        continue
                out.append(nxt)
                i += 2
                continue
            if c == "\n":
                raise OpenStepError(f"line {self.line(i)}: newline inside quoted string")
            out.append(c)
            i += 1
        raise OpenStepError(f"line {self.line(self.i)}: unterminated quoted string")


class _OpenStepParser:
    def __init__(self, text):
        self.tok = _Tokenizer(text)
        self.cur = self.tok.next_token()

    def error(self, msg):
        raise OpenStepError(f"line {self.tok.line(self.cur[2])}: {msg} (got {self.cur[0]} {self.cur[1]!r})")

    def eat(self, kind):
        if self.cur[0] != kind:
            self.error(f"expected {kind!r}")
        val = self.cur[1]
        self.cur = self.tok.next_token()
        return val

    def parse(self):
        value = self.parse_value()
        if self.cur[0] != "EOF":
            self.error("trailing data after top-level value")
        return value

    def parse_value(self):
        if self.cur[0] == "{":
            return self.parse_dict()
        if self.cur[0] == "(":
            return self.parse_array()
        if self.cur[0] in ("string", "data"):
            val = self.cur[1]
            self.cur = self.tok.next_token()
            return val
        self.error("expected a value")

    def parse_dict(self):
        self.eat("{")
        result = {}
        while self.cur[0] != "}":
            if self.cur[0] == "EOF":
                self.error("unterminated dict")
            if self.cur[0] != "string":
                self.error("expected a dict key")
            key = self.cur[1]
            self.cur = self.tok.next_token()
            self.eat("=")
            result[key] = self.parse_value()
            self.eat(";")
        self.eat("}")
        return result

    def parse_array(self):
        self.eat("(")
        result = []
        while self.cur[0] != ")":
            if self.cur[0] == "EOF":
                self.error("unterminated array")
            result.append(self.parse_value())
            if self.cur[0] == ",":
                self.cur = self.tok.next_token()
                continue
            if self.cur[0] == ")":
                break
            self.error("expected ',' or ')' in array")
        self.eat(")")
        return result


def parse_openstep(text):
    return _OpenStepParser(text).parse()


# 0. pbxproj is strict OpenStep plist (what xcodebuild reads).
try:
    _pbx = parse_openstep(open(os.path.join(ROOT, "Aloha.xcodeproj", "project.pbxproj")).read())
    _pbx_ok = True
    _pbx_err = ""
except OpenStepError as _e:
    _pbx = None
    _pbx_ok = False
    _pbx_err = str(_e)
check(_pbx_ok, "project.pbxproj parses as strict OpenStep plist" + ("" if _pbx_ok else f" ({_pbx_err})"))
if _pbx is not None:
    _objects = _pbx.get("objects", {})
    _root = _objects.get(_pbx.get("rootObject", ""), {})
    check(_root.get("isa") == "PBXProject", "pbxproj rootObject is the PBXProject")
    _missing = set()
    def _walk(v):
        if isinstance(v, str) and len(v) == 24 and all(c in "0123456789ABCDEF" for c in v):
            if v not in _objects:
                _missing.add(v)
        elif isinstance(v, dict):
            for _x in v.values():
                _walk(_x)
        elif isinstance(v, list):
            for _x in v:
                _walk(_x)
    _walk(_pbx)
    check(not _missing, "all pbxproj object references resolve")


# 1. pbxproj <-> disk
pbxproj = open(os.path.join(ROOT, "Aloha.xcodeproj", "project.pbxproj")).read()
disk_swift = set()
for sub in ("Sources/AlohaCore", "Sources/AlohaUI", "App", "Widgets/Extension", "Widgets/Shared"):
    for name in os.listdir(os.path.join(ROOT, sub)):
        if name.endswith(".swift"):
            disk_swift.add(name)
referenced = set(re.findall(r"(\S+\.swift) \*/ = \{isa = PBXFileReference; lastKnownFileType = sourcecode\.swift", pbxproj))
check(referenced == disk_swift, f"pbxproj references match disk ({len(referenced)} files)")
if referenced != disk_swift:
    print("  only in pbxproj:", sorted(referenced - disk_swift))
    print("  only on disk:", sorted(disk_swift - referenced))
sources_phase = set(re.findall(r"(\S+\.swift) in Sources", pbxproj))
check(sources_phase == disk_swift, "all Swift files are in the Sources build phase")

# 1b. The sound engine's C kernel (1.0.106): the .c must be in
# Sources and the header + module map referenced, or the plugin
# links without the DSP / Swift cannot import AlohaSoundC — both
# silent in the Swift-only checks above.
for c_name in ("MusicSound.c", "MusicSound.h", "module.modulemap"):
    check(os.path.exists(os.path.join(ROOT, "Sources/AlohaSoundC", c_name if c_name.endswith(".c") else "include/" + c_name)),
          f"{c_name} exists on disk")
    check(c_name in pbxproj, f"{c_name} is referenced in project.pbxproj")
check("MusicSound.c in Sources" in pbxproj, "MusicSound.c is in the Sources build phase")
check("Sources/AlohaSoundC/include" in pbxproj, "AlohaSoundC include path is on the header/swift search paths")

# 1c. Dual product (1.0.139+): the standalone Aloha app target sits
# beside the plugin framework in the same project — same sources,
# plugin layer excluded, ALOHA_APP defined, own bundle id/plist/icon.
check("Aloha.app" in pbxproj, "app product Aloha.app is in project.pbxproj")
check("com.aloha.music" in pbxproj, "app bundle id com.aloha.music is in project.pbxproj")
# Legacy Sources/AlohaApp (pre-dual-product shell) must never be
# compiled: explicit file lists only, no synchronized groups that
# would glob it in (app-ios CI errors MiniPlayerBar not in scope).
check("PBXFileSystemSynchronized" not in pbxproj,
      "no synchronized groups globbing legacy dirs into targets")
check("Sources/AlohaApp" not in pbxproj and "AlohaApp/" not in pbxproj,
      "legacy Sources/AlohaApp excluded from project")
check("ALOHA_APP" in pbxproj, "app target defines ALOHA_APP")
check("App/Info.plist" in pbxproj, "app Info.plist is the app target's INFOPLIST_FILE")
check(os.path.exists(os.path.join(ROOT, "App", "Assets.xcassets", "AppIcon.appiconset", "Icon-1024.png")),
      "app icon exists")
check("com.gnoix.plugin.aloha" in pbxproj, "plugin bundle id unchanged")

# 1d. Resolved paths: every file reference's group chain + path must
# exist on disk. Name-only checks above cannot see a group mix-up —
# CI run 48871346100 failed "Build input files cannot be found"
# because the generator's template arguments were rotated (core
# files resolved under Sources/AlohaUI/, UI files under
# Sources/AlohaSoundC/) while every basename still matched disk.
# Resolve like Xcode: sourceTree "<group>" = parent group's
# resolved path + own path (name-only groups contribute nothing);
# BUILT_PRODUCTS_DIR / SOURCE_ROOT refs (products, GnoixPluginKit)
# are build outputs / external, skipped.
if _pbx is not None:
    _parent = {}
    for _oid, _obj in _objects.items():
        if isinstance(_obj, dict) and _obj.get("isa") in ("PBXGroup", "PBXVariantGroup"):
            for _child in _obj.get("children", []):
                _parent[_child] = _oid

    def _resolved(oid, seen=()):
        obj = _objects.get(oid, {})
        if obj.get("sourceTree") not in (None, "<group>"):
            return None  # BUILT_PRODUCTS_DIR / SOURCE_ROOT: external
        own = obj.get("path", "")
        pid = _parent.get(oid)
        if pid is None or pid in seen:
            return own
        base = _resolved(pid, seen + (oid,))
        if base is None:
            return None
        return os.path.join(base, own) if own else base

    _bad_paths = []
    _resolved_by_id = {}
    for _oid, _obj in _objects.items():
        if isinstance(_obj, dict) and _obj.get("isa") == "PBXFileReference":
            _rel = _resolved(_oid)
            _resolved_by_id[_oid] = _rel
            if _rel is not None and not os.path.exists(os.path.join(ROOT, _rel)):
                _bad_paths.append(_rel)
    check(not _bad_paths,
          f"every pbxproj file reference resolves to an existing path "
          f"({sum(1 for v in _resolved_by_id.values() if v is not None)} checked)")
    for _rel in sorted(_bad_paths):
        print("  missing on disk:", _rel)

    # Target membership by resolved path: app target must not compile
    # the plugin layer; plugin target must not compile App/*.
    def _target_sources(name):
        for _obj in _objects.values():
            if isinstance(_obj, dict) and _obj.get("isa") == "PBXNativeTarget" \
                    and _obj.get("name") == name:
                paths = set()
                for _phase_id in _obj.get("buildPhases", []):
                    _phase = _objects.get(_phase_id, {})
                    if _phase.get("isa") != "PBXSourcesBuildPhase":
                        continue
                    for _bf_id in _phase.get("files", []):
                        _ref = _objects.get(_bf_id, {}).get("fileRef")
                        _rel = _resolved_by_id.get(_ref)
                        if _rel:
                            paths.add(_rel)
                return paths
        return set()

    _app_src = _target_sources("Aloha")
    _plugin_src = _target_sources("AlohaPlugin")
    check(bool(_app_src) and bool(_plugin_src), "both targets have a Sources phase")
    check(not {p for p in _app_src if os.path.basename(p) in
               ("AlohaPluginEntry.swift", "AlohaModule.swift")},
          "app target excludes AlohaPluginEntry/AlohaModule")
    check({p for p in _app_src if p.startswith("App/")} ==
          {os.path.join("App", n) for n in os.listdir(os.path.join(ROOT, "App"))
           if n.endswith(".swift")},
          "app target compiles exactly the App/*.swift files")
    # Widgets (Yingxia project.yml:80-102 shape): the app compiles
    # Widgets/Shared (publisher channel) and embeds the appex;
    # the extension compiles Extension + Shared; the plugin
    # compiles neither.
    _widget_src = _target_sources("AlohaWidgets")
    check(_widget_src == {"Widgets/Extension/AlohaWidgets.swift",
                          "Widgets/Shared/AlohaWidgetShared.swift"},
          "widget target compiles Extension + Shared")
    check("Widgets/Shared/AlohaWidgetShared.swift" in _app_src,
          "app target compiles Widgets/Shared")
    check(not {p for p in _plugin_src if p.startswith("Widgets/")},
          "plugin target excludes Widgets/*")
    check("com.aloha.music.widgets" in pbxproj, "widget bundle id com.aloha.music.widgets")
    check("com.apple.product-type.app-extension" in pbxproj, "widget is an app-extension")
    check("Embed App Extensions" in pbxproj and "AlohaWidgets.appex" in pbxproj,
          "app embeds AlohaWidgets.appex")
    check("APPLICATION_EXTENSION_API_ONLY = YES" in pbxproj,
          "widget is APPLICATION_EXTENSION_API_ONLY")
    for _rel in ("Widgets/Extension/Info.plist", "Widgets/Extension/AlohaWidgets.entitlements",
                 "App/WidgetPublisher.swift"):
        check(os.path.exists(os.path.join(ROOT, _rel)), f"{_rel} exists on disk")
    _winfo = open(os.path.join(ROOT, "Widgets/Extension/Info.plist")).read()
    check("com.apple.widgetkit-extension" in _winfo, "widget Info.plist NSExtensionPointIdentifier")
    for _ent in ("App/Aloha.entitlements", "Widgets/Extension/AlohaWidgets.entitlements"):
        check("group.com.aloha.music" in open(os.path.join(ROOT, _ent)).read(),
              f"{_ent} carries the App Group")
    # Widget 无效果 (Jack 2026-12-18): the unsigned IPA carried
    # no entitlements blob, so AltStore/SideStore never
    # provisioned the App Group and TrollStore preserved
    # nothing; and the granted group is
    # group.com.aloha.music.<TEAMID>, published as ALTAppGroups.
    # package-ipa.sh must ad-hoc sign app + appex with the App
    # Group and assert it, and the shared code must resolve
    # ALTAppGroups before the literal.
    _shared = open(os.path.join(ROOT, "Widgets/Shared/AlohaWidgetShared.swift")).read()
    check("ALTAppGroups" in _shared and "declaredAppGroup" in _shared,
          "widget shared code resolves ALTAppGroups before the literal group")
    _pkg = open(os.path.join(ROOT, "scripts/package-ipa.sh")).read()
    # ID signing (Jack 2026-12-18): non-AltStore Apple-ID
    # signers rename the group without writing ALTAppGroups,
    # and suite UserDefaults can stay cached-empty in the
    # widget process. Resolution must probe candidate groups
    # by container existence and state must ride a container
    # file, with a no-container diagnostic on the tile.
    check("candidateAppGroups" in _shared and "hasSharedContainer" in _shared
          and "widget-state.json" in _shared and "noSharedContainer" in _shared,
          "widget probes candidate app groups, file state, no-container diagnostic")
    check("codesign --force --sign -" in _pkg
          and "group.com.aloha.music" in _pkg
          and 'codesign -d --entitlements -' in _pkg,
          "package-ipa ad-hoc signs app+appex with App Group and asserts it")
    # Hide-signed-out switch (Jack 2026-12-18): on must hide
    # signed-out drives even with zero connected — no
    # connected>0 gate may come back.
    _drives = open(os.path.join(ROOT, "Sources/AlohaUI/AlohaDrivePages.swift")).read()
    check("hidesSignedOut && connected" not in _drives
          and "let shownDrives = hidesSignedOut" in _drives,
          "hide-signed-out hides with zero connected (no connected>0 gate)")
    _wkeys = None
    for _lang in ("en", "zh-Hans", "zh-Hant", "ja", "ko"):
        _path = os.path.join(ROOT, "Widgets/Resources", f"{_lang}.lproj", "Localizable.strings")
        _defined = set(re.findall(r'^"([^"]+)" =', open(_path).read(), re.M))
        if _wkeys is None:
            _wkeys = _defined
        check(_defined == _wkeys, f"widget strings parity ({_lang}: {len(_defined)} keys)")
    check(not {p for p in _plugin_src if p.startswith("App/")},
          "plugin target excludes App/*")
    check({"Sources/AlohaUI/AlohaPluginEntry.swift",
           "Sources/AlohaUI/AlohaModule.swift"} <= _plugin_src,
          "plugin target compiles the plugin layer")
    check(all(os.path.exists(os.path.join(ROOT, p)) for p in _app_src | _plugin_src),
          "every Sources-phase input exists on disk")

# 1e. BeatNet model (AutoMix): the compiled model folder
# must ship in BOTH products' Resources with its notice,
# or smart analysis silently degrades to the onset
# fallback everywhere.
for _rel in ("Resources/BeatNet/BeatNetBDA.mlmodelc/weights/weight.bin",
             "Resources/BeatNet/BeatNetBDA.mlmodelc/model.mil",
             "Resources/BeatNet/BeatNetBDA.mlmodelc/metadata.json",
             "Resources/BeatNet/BeatNet.md"):
    check(os.path.exists(os.path.join(ROOT, _rel)), f"{_rel} exists on disk")
check(pbxproj.count("BeatNet in Resources") >= 4,
      "BeatNet folder is in both targets' Resources phases")

# 2. localization keys
# `L.string` keys are found by scanning to the call's matching
# close paren, so a key chosen by a ternary
# (`L.string(liked ? "favorites.unlike" : "favorites.like")`)
# is found like a plain literal (the old `L\.string\("..."\)`
# regex missed those four `music.import.*` keys). A variable
# argument (`L.string(errorKey)`) contributes no literal.
def lstring_keys(text):
    keys = set()
    for m in re.finditer(r"L\.string\(", text):
        i = m.end()
        depth = 1
        while i < len(text) and depth > 0:
            c = text[i]
            if c == '"':
                i += 1
                while i < len(text):
                    if text[i] == "\\":
                        i += 2
                        continue
                    if text[i] == '"':
                        i += 1
                        break
                    i += 1
                continue
            if c == "(":
                depth += 1
            elif c == ")":
                depth -= 1
            i += 1
        keys |= set(re.findall(r'"([^"]+)"', text[m.end():i - 1]))
    return keys


used_keys = set()
for sub in ("Sources/AlohaUI",):
    for name in os.listdir(os.path.join(ROOT, sub)):
        if name.endswith(".swift"):
            used_keys |= lstring_keys(open(os.path.join(ROOT, sub, name)).read())
for lang in ("en", "zh-Hans", "zh-Hant", "ja", "ko"):
    path = os.path.join(ROOT, "Resources", f"{lang}.lproj", "Localizable.strings")
    text = open(path).read()
    defined = set(re.findall(r'^"([^"]+)" =', text, re.M))
    missing = used_keys - defined
    check(not missing, f"all L.string keys defined in {lang} ({len(used_keys)} keys)")
    if missing:
        print("  missing:", sorted(missing))

# 3. manifest <-> plist <-> source agreement
manifest = json.load(open(os.path.join(ROOT, "manifest.json")))
plist = open(os.path.join(ROOT, "GnoixPlugin-Info.plist")).read()
check(manifest["apiVersion"] == 1, "manifest apiVersion is 1")
check(re.search(r"<key>GnoixPluginID</key>\s*<string>%s</string>" % re.escape(manifest["id"]), plist) is not None,
      "plist GnoixPluginID matches manifest id")
check(re.search(r"<key>GnoixPluginEntryClass</key>\s*<string>%s</string>" % re.escape(manifest["entryClass"]), plist) is not None,
      "plist GnoixPluginEntryClass matches manifest entryClass")
entry_src = open(os.path.join(ROOT, "Sources/AlohaUI/AlohaPluginEntry.swift")).read()
check('@objc(%s)' % manifest["entryClass"] in entry_src, "@objc entry class matches manifest entryClass")
check(manifest["binaryPath"] == "AlohaPlugin.framework/AlohaPlugin", "manifest binaryPath is the framework binary")
check(re.search(r"<key>CFBundleIdentifier</key>\s*<string>com\.gnoix\.plugin\.aloha</string>", plist) is not None,
      "plist bundle id is com.gnoix.plugin.aloha")
# Version identity must agree across both products (Jack
# 2026-12-24: the Gnoix plugin lagged the IPA by many builds).
# The formal version bump landed on main only, so dev kept
# shipping manifest/plist 1.0.144 while the installed formal
# plugin was 1.26.1222 — an older-version package the host
# would not take over the installed one, so every dev fix
# reached the IPA and never the plugin. One version string,
# everywhere, or the build fails here.
_version = manifest["version"]
check(re.search(r"<key>CFBundleShortVersionString</key>\s*<string>%s</string>" % re.escape(_version), plist) is not None,
      "plist CFBundleShortVersionString matches manifest version")
_module_src = open(os.path.join(ROOT, "Sources/AlohaUI/AlohaModule.swift")).read()
check('version: "%s"' % _version in _module_src,
      "AlohaModule descriptor version matches manifest version")
_settings_src = open(os.path.join(ROOT, "Sources/AlohaUI/SettingsView.swift")).read()
check('"%s"' % _version in _settings_src,
      "Settings About version matches manifest version")
_marketing = set(re.findall(r"MARKETING_VERSION = ([^;]+);", pbxproj)) - {"1.0.0"}
check(_marketing == {_version},
      "pbxproj MARKETING_VERSION matches manifest version (%s)" % sorted(_marketing))

# 4. forbidden content in Swift sources (and everywhere except docs)
swift_files = []
for dirpath, _, filenames in os.walk(os.path.join(ROOT, "Sources")):
    swift_files += [os.path.join(dirpath, f) for f in filenames if f.endswith(".swift")]
swift_files += [os.path.join(ROOT, "Package.swift")]
for path in swift_files:
    text = open(path).read()
    rel = os.path.relpath(path, ROOT)
    check("googlevideo" not in text, f"no googlevideo URL in {rel}")
    check("AIzaSy" not in text, f"no API key literal in {rel}")
# no real playlist ids in Swift: only synthetic TEST ids are allowed.
# (The pattern needs a long id after a known prefix; the short "PL" /
# "UU" prefix literals in PlaylistURLParser do not match it.)
id_pattern = re.compile(r"\b(PL|UU|OLAK|RD)[A-Za-z0-9_-]{8,}\b")
for path in swift_files:
    text = open(path).read()
    rel = os.path.relpath(path, ROOT)
    hits = [m for m in id_pattern.finditer(text) if "TEST" not in m.group(0)]
    check(not hits, f"no real playlist id in {rel}")
    if hits:
        print("  hits:", [h.group(0) for h in hits][:5])

# 5. brace balance
# String literals (and comments, so a quote in a comment cannot
# start a phantom string) are stripped first: a verbatim Yingxia
# regex such as "[()]" carries a literal `)` that is not a code
# paren — MusicLocalLibrary.swift counted 489 `(` / 490 `)` until
# strings were stripped. Interpolation contents ARE code, so the
# parens inside `\(` ... `)` are kept and counted; the real syntax
# check is still `swift build` / `swiftc -parse`. Raw strings
# (`#"..."#`, `#"""..."""#`) and multiline strings are handled.
def strip_swift_strings_and_comments(text):
    out = []
    i, n = 0, len(text)
    # Stack frames: ("string", hashes, multiline) or ("interp", depth).
    stack = []
    while i < n:
        if not stack:
            c = text[i]
            if c == "/" and i + 1 < n and text[i + 1] == "/":
                j = text.find("\n", i)
                i = n if j == -1 else j
                continue
            if c == "/" and i + 1 < n and text[i + 1] == "*":
                depth = 1
                i += 2
                while i < n and depth:
                    if text.startswith("/*", i):
                        depth += 1
                        i += 2
                    elif text.startswith("*/", i):
                        depth -= 1
                        i += 2
                    else:
                        i += 1
                continue
            if c == '"':
                if text.startswith('"""', i):
                    stack.append(("string", 0, True))
                    i += 3
                else:
                    stack.append(("string", 0, False))
                    i += 1
                continue
            if c == "#":
                j = i
                while j < n and text[j] == "#":
                    j += 1
                if j < n and text[j] == '"':
                    hashes = j - i
                    if text.startswith('"""', j):
                        stack.append(("string", hashes, True))
                        i = j + 3
                    else:
                        stack.append(("string", hashes, False))
                        i = j + 1
                    continue
                out.append(c)
                i += 1
                continue
            out.append(c)
            i += 1
            continue
        if stack[-1][0] == "string":
            _, hashes, multiline = stack[-1]
            if text[i] == "\\":
                # Interpolation opener: \( (plain) or \#( (raw, hashes match).
                j = i + 1
                k = 0
                while j < n and text[j] == "#":
                    j += 1
                    k += 1
                if k == hashes and j < n and text[j] == "(":
                    out.append("(")
                    stack.append(("interp", 1))
                    i = j + 1
                    continue
                i += 2
                continue
            if multiline:
                if text.startswith('"""', i):
                    if hashes == 0 or text.startswith("#" * hashes, i + 3):
                        stack.pop()
                        i += 3 + hashes
                        continue
                i += 1
                continue
            if text[i] == '"':
                if hashes == 0 or text.startswith("#" * hashes, i + 1):
                    stack.pop()
                    i += 1 + hashes
                    continue
                i += 1
                continue
            if text[i] == "\n":
                stack.pop()
                out.append("\n")
                i += 1
                continue
            i += 1
            continue
        # Interpolation: code — copy it, tracking parens and nested strings.
        _, depth = stack[-1]
        c = text[i]
        if c == '"':
            if text.startswith('"""', i):
                stack.append(("string", 0, True))
                i += 3
            else:
                stack.append(("string", 0, False))
                i += 1
            continue
        if c == "#":
            j = i
            while j < n and text[j] == "#":
                j += 1
            if j < n and text[j] == '"':
                hashes = j - i
                if text.startswith('"""', j):
                    stack.append(("string", hashes, True))
                    i = j + 3
                else:
                    stack.append(("string", hashes, False))
                    i = j + 1
                continue
            out.append(c)
            i += 1
            continue
        if c == "(":
            stack[-1] = ("interp", depth + 1)
            out.append(c)
            i += 1
            continue
        if c == ")":
            if depth == 1:
                stack.pop()
            else:
                stack[-1] = ("interp", depth - 1)
            out.append(c)
            i += 1
            continue
        out.append(c)
        i += 1
    return "".join(out)


for path in swift_files:
    text = open(path).read()
    rel = os.path.relpath(path, ROOT)
    stripped = strip_swift_strings_and_comments(text)
    check(stripped.count("{") == stripped.count("}"), f"braces balanced in {rel}")
    check(stripped.count("(") == stripped.count(")"), f"parens balanced in {rel}")

# 6. Single-module rule for the Xcode target: core + plugin sources
# compile into ONE module, so plugin files must NOT import AlohaCore
# (core symbols are visible without an import — importing it is the exact
# bug that broke the template's run #35). Plugin files that use host
# types must import GnoixPluginKit instead.
for name in os.listdir(os.path.join(ROOT, "Sources/AlohaUI")):
    if not name.endswith(".swift"):
        continue
    text = open(os.path.join(ROOT, "Sources/AlohaUI", name)).read()
    check("import AlohaCore" not in text, f"no import AlohaCore in plugin file {name}")
home = open(os.path.join(ROOT, "Sources/AlohaUI/AlohaHomeView.swift")).read()
check("import GnoixPluginKit" not in home and "any AlohaContext" in home,
      "AlohaHomeView consumes AlohaContext, not the host context (dual product)")

# 7. local playback mounts with start detection (1.0.89) — a
# STRUCTURAL pin, not a runtime test: the plugin target and
# AVFoundation cannot run on Linux, so these checks only prove
# the wiring is present in the source. The local tails arm the
# same status KVO + 10 s start watchdog the network tails have
# (1.0.86); the old code mounted local items bare, so a dead
# cached file faked "playing" forever. The download source is
# sniffed by content, never by the URL string. Two 1.0.88
# approaches are explicitly forbidden here: the shared
# `mountItem` across all three tails (it touched every
# playback path and is a prime suspect for the reverted
# version's breakage), the startup `pruneDeadFiles` sweep
# (it deleted files from `DownloadsStore.init`), and ANY
# dead-file deletion at all — the first 1.0.89 draft's lazy
# tap-time `removeDeadSavedFile` was invented, with no
# Yingxia source, and is gone. Yingxia never deletes a
# present-but-dead file: `localSelection` only refuses to
# select it, and `forgetMissing` only forgets entries whose
# file is gone. A dead file stays listed; the tap just plays
# it over the network instead.
pvm = open(os.path.join(ROOT, "Sources/AlohaUI/PlayerViewModel.swift")).read()
check("func startLocalFile(selection: (url: URL, candidate: DownloadCandidate, probe: DownloadProbe), track: PlaylistTrack, resumePosition: Double? = nil, run: Int)" in pvm,
      "startLocalFile takes the run")
check(pvm.count("observeItemStatus(item, run: run)") >= 3,
      "observeItemStatus armed in startLocalFile + both network tails")
check(pvm.count("armStartWatch(run: run)") >= 3,
      "start watchdog armed in startLocalFile + both network tails")
check("observeItemStatus(item, run: playGeneration)" in pvm,
      "observeItemStatus armed in playLocalFile")
check("armStartWatch(run: playGeneration)" in pvm,
      "start watchdog armed in playLocalFile")
check("sniffDownloadSource(url: stream.url, headers: stream.headers)" in pvm,
      "downloadSource sniffs non-YouTube addresses by content")
check("stream.url.pathExtension.lowercased() == \"m3u8\"" not in pvm,
      "URL-string .m3u8 classification is gone from downloadSource")
check("stream.url.absoluteString.contains(\".m3u8\")" not in pvm,
      "URL-string .m3u8 substring check is gone from downloadSource")
check("mountItem(" not in pvm,
      "no shared mountItem across playback tails")
check("pruneDeadFiles" not in pvm,
      "no startup dead-file sweep in the player")
store = open(os.path.join(ROOT, "Sources/AlohaCore/DownloadsStore.swift")).read()
check("removeDeadSavedFile" not in store,
      "no invented tap-time dead-file deletion in DownloadsStore")
check("pruneDeadFiles" not in store,
      "no startup dead-file sweep in DownloadsStore")
check("removeDeadSavedFile" not in pvm,
      "no invented tap-time dead-file deletion in the player")


# 8. Slim packaging (Jack 2026-12-18, 包越来越大): the shipped
# plugin must not carry its compile-time interface again
# (Modules/*.swiftmodule was 3.46 MB compressed), both packages
# zip at -9, and Kubai motion strips stay at the 4278x138
# palette form the other 62 strips already use (11 strips had
# crept in at 5208x168 RGBA, 1.74 MB).
_plugin_pkg = open(os.path.join(ROOT, "scripts/package-plugin.sh")).read()
check('rm -rf "$PLUGIN_DIR/AlohaPlugin.framework/Modules"' in _plugin_pkg
      and '"$PLUGIN_DIR/AlohaPlugin.framework/Headers"' in _plugin_pkg,
      "package-plugin.sh strips Modules/Headers from the shipped plugin")
check("zip -q -9 -r" in _plugin_pkg, "plugin zip uses -9")
_ipa_pkg = open(os.path.join(ROOT, "scripts/package-ipa.sh")).read()
check("zip -q -9 -ry" in _ipa_pkg, "ipa zip uses -9")
import glob as _glob
import struct as _struct
for _png in _glob.glob(os.path.join(ROOT, "Resources/Kubai.xcassets/k-*.imageset/*.png")):
    with open(_png, "rb") as _f:
        _head = _f.read(24)
    _w, _h = _struct.unpack(">II", _head[16:24])
    check(_w <= 4278 and _h <= 138,
          f"Kubai artwork within 4278x138: {os.path.relpath(_png, ROOT)} is {_w}x{_h}")

print()
if failures:
    print(f"{len(failures)} FAILURES")
    sys.exit(1)
print("all project checks passed")
