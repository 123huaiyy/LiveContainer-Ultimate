"""Create SideStore feeds from the final IPA bytes, including extension permissions."""
import datetime
import hashlib
import json
import plistlib
import re
import sys
import zipfile
from pathlib import Path

REPO = "https://github.com/123huaiyy/LiveContainer-Ultimate"
BUNDLE = "com.kdt.livecontainer"
CHANNELS = {"ultimate": "Ultimate", "ultimate-thememod": "Ultimate-ThemeMod"}
BASE = "Payload/LiveContainer.app/"


def permissions(ipa):
    entitlements = set()
    privacy = {}
    for path in sorted(ipa.namelist()):
        if not re.fullmatch(re.escape(BASE) + r"(PlugIns/[^/]+\.appex/)?Info\.plist", path):
            continue
        info = plistlib.loads(ipa.read(path))
        binary = ipa.read(path[:-len("Info.plist")] + info["CFBundleExecutable"])
        blocks = re.findall(rb"<\?xml.*?</plist>", binary, re.S)
        if not blocks:
            raise ValueError(f"No entitlements for {path}")
        entitlements.update(plistlib.loads(blocks[-1]))
        for key, value in info.items():
            if "UsageDescription" in key and isinstance(value, str):
                privacy.setdefault(key, value)
    return {"entitlements": sorted(entitlements), "privacy": privacy}


def generate(directory, tag, notes):
    revision = Path(__file__).with_name("revision.txt").read_text().strip()
    date = datetime.datetime.now(datetime.timezone.utc).date().isoformat()
    for channel, edition in CHANNELS.items():
        path, = directory.glob(f"LiveContainer-SideStore-*-{edition}.ipa")
        with zipfile.ZipFile(path) as ipa:
            info = plistlib.loads(ipa.read(BASE + "Info.plist"))
            version = info["CFBundleShortVersionString"]
            build = info["CFBundleVersion"]
            if tag != f"v{version}.{revision}-ultimate" or build != f"3819.{revision}":
                raise ValueError(f"Tag or revision mismatch: {tag}, {version}, {build}")
            if (info["CFBundleIdentifier"] != BUNDLE or info["LCUpdateEdition"] != channel
                    or path.name != f"LiveContainer-SideStore-{version}-{edition}.ipa"
                    or (BASE + "Frameworks/LCAnimeTheme.dylib" in ipa.namelist()) != (channel == "ultimate-thememod")):
                raise ValueError(f"Wrong app or edition: {path}")
            perms = permissions(ipa)
        name = "LiveContainer " + edition
        icon = REPO + "/raw/" + tag + "/LiveContainer/screenshots/AppIcon1024.png"
        item = dict(version=version, buildVersion=build, date=date,
                    localizedDescription=f"{edition} · {version}.{revision}\n{notes.strip()}", minOSVersion=info["MinimumOSVersion"],
                    downloadURL=f"{REPO}/releases/download/{tag}/{path.name}",
                    size=path.stat().st_size, sha256=hashlib.sha256(path.read_bytes()).hexdigest())
        app = dict(name=name, bundleIdentifier=BUNDLE, developerName="123huaiyy",
                   localizedDescription=f"{edition} · LiveContainer + SideStore + StikDebug",
                   iconURL=icon, versions=[item], appPermissions=perms)
        source = dict(name=name, identifier=BUNDLE, iconURL=icon,
                      sourceURL=f"{REPO}/releases/latest/download/{channel}.json",
                      apps=[app], news=[])
        (directory / (channel + ".json")).write_text(
            json.dumps(source, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        print(channel, version, build, item["sha256"])


if __name__ == "__main__":
    folder = Path(sys.argv[1])
    generate(folder, sys.argv[2], (folder / "release_notes.md").read_text(encoding="utf-8"))
