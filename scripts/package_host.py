"""Build both channels with the compiled host and pinned companion apps."""
import hashlib
from pathlib import Path
import plistlib
import subprocess
import tempfile
from zipfile import ZipFile, ZIP_DEFLATED
import shutil
from companions import install_ddi, install_stikdebug

DIST = Path("dist")
BASE = DIST / "3.8.18.3-ThemeMod.ipa"
BASE_SHA = "59fe075eb3f4a8a349620fd7fcde558060947de17d40d9bc101f1b930ba50732"
HOST = Path("build/archive-ultimate.xcarchive/Products/Applications/LiveContainer.app")
OUTPUT = DIST / "releases"
PREFIX = "Payload/LiveContainer.app/"
# These components and the associated app-intent metadata are identical in
# both published 3.8.18.3 channels. Do not rebuild or reconfigure them here.
SHARED = (
    "Frameworks/SideStoreApp.framework/",
    "PlugIns/LiveWidgetExtension.appex/", "Metadata.appintents/",
)
RESOURCES = {"Intents.intentdefinition", "ViewApp.intentdefinition", "Settings.bundle/Root.plist",
             "iRAM-Plus-LICENSE.txt"}
MODS = {"Frameworks/LCModHub.dylib", "Frameworks/LCQuickSwitcher.dylib"}


def package():
    if hashlib.sha256(BASE.read_bytes()).hexdigest() != BASE_SHA:
        raise ValueError("Published companion package checksum mismatch")
    revision = Path(__file__).with_name("revision.txt").read_text().strip()
    commit = subprocess.check_output(["git", "rev-parse", "--short", "HEAD"], text=True).strip()
    info = plistlib.loads((HOST / "Info.plist").read_bytes())
    if info["CFBundleIdentifier"] != "com.kdt.livecontainermax" or info["CFBundleShortVersionString"] != "3.8.19":
        raise ValueError("Unexpected archive")
    OUTPUT.mkdir(exist_ok=True, parents=True)
    with ZipFile(BASE) as source, tempfile.TemporaryDirectory() as folder:
        base_info = plistlib.loads(source.read(PREFIX + "Info.plist"))
        if base_info["CFBundleVersion"] != "3818.3":
            raise ValueError("Unexpected companion version")
        for key in ("ALTAppGroups", "CFBundleURLTypes", "INIntentsSupported", "NSUserActivityTypes"):
            info[key] = base_info[key]
        info["CFBundleVersion"] = "3819." + revision
        target = Path(folder) / PREFIX
        shutil.copytree(HOST, target)
        for entry in source.infolist():
            if entry.is_dir() or not entry.filename.startswith(PREFIX):
                continue
            name = entry.filename[len(PREFIX):]
            if name.startswith(SHARED) or name in RESOURCES:
                if Path(name).is_absolute() or ".." in Path(name).parts:
                    raise ValueError(name)
                dst = target / name
                dst.parent.mkdir(parents=True, exist_ok=True)
                dst.write_bytes(source.read(entry))
                dst.chmod((entry.external_attr >> 16) & 0o777)
        install_ddi(target, source, PREFIX)
        install_stikdebug(target, Path(folder))
        shutil.copytree("build/TunnelProv.appex", target/"PlugIns/TunnelProv.appex")
        for filename in ("LICENSE", "LICENSE-old"):
            shutil.copy2(Path("Max/LocalDevVPN")/filename, target/("LocalDevVPN-"+filename+".txt"))
        shutil.copy2("Max/README.md", target/"Max-Notices.txt")
        widget=target/"PlugIns/LiveWidgetExtension.appex/Info.plist"
        data=plistlib.loads(widget.read_bytes())
        data["CFBundleIdentifier"]="com.kdt.livecontainermax.LiveWidget"
        widget.write_bytes(plistlib.dumps(data))
        info["CFBundleDisplayName"]="LC Max Lab"
        info["CFBundleName"]="LC Max Lab"
        for edition in ("Ultimate",):
            if edition == "Ultimate-ThemeMod":
                for name in MODS:
                    (target / name).write_bytes(source.read(PREFIX + name))
                    (target / name).chmod(0o755)
                theme = DIST / "theme-src/dist"
                shutil.copy2(theme / "LCAnimeTheme.dylib", target / "Frameworks")
                shutil.copy2(theme / "KanameRana_Default.lctheme", target)
            info["LCUpdateEdition"] = edition.lower()
            info["LCVersionInfo"] = f"Max 3.8.19.{revision} Lab ({edition}/9e6197d+{commit})"
            (target / "Info.plist").write_bytes(plistlib.dumps(info, fmt=plistlib.FMT_BINARY))
            destination = OUTPUT / f"LiveContainer-Max-3.8.19-Lab-Unsigned.ipa"
            with ZipFile(destination, "w", ZIP_DEFLATED, compresslevel=6) as result:
                for path in sorted(target.rglob("*")):
                    if path.is_file() and not path.name.startswith("._") and path.name != ".DS_Store":
                        result.write(path, path.relative_to(folder).as_posix())
            print(destination, destination.stat().st_size)


if __name__ == "__main__":
    package()
