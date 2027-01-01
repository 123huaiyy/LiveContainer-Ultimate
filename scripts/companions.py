"""Pinned StikDebug and the two iOS DDI suites used by its 3.4.0 downloader."""
import hashlib
import json
from pathlib import Path
import plistlib
import shutil
import subprocess
from zipfile import ZipFile

DDI = json.loads(Path(__file__).with_name("ddi.json").read_text())
SD_SHA = "15267b067ee7c7db6d43208fbb644402ee022bc27d1b26ef16247306e88a00aa"
TOOL_SHA = "6d23f6a2fc4d8442f87caa1161aebe6ecaafd0e8c41ce205da007efb04fc82c7"


def fetch(url, path, expected):
    subprocess.run(["curl", "-fsSL", "--retry", "4", "--retry-all-errors", url, "-o", path], check=True)
    if hashlib.sha256(path.read_bytes()).hexdigest() != expected:
        raise ValueError(f"Checksum mismatch: {path}")


def install_ddi(target, source, prefix):
    for name, expected in DDI["files"].items():
        dst = target / "BundledDDI" / name
        dst.parent.mkdir(parents=True, exist_ok=True)
        old = prefix + "BundledDDI/" + name
        data = source.read(old) if old in source.namelist() else b""
        # Reuse only exact matches to the pinned upstream files.
        if hashlib.sha256(data).hexdigest() == expected:
            dst.write_bytes(data)
        else:
            fetch(DDI["source"] + name, dst, expected)


def strings(path):
    return plistlib.loads(subprocess.check_output(["plutil", "-convert", "binary1", "-o", "-", path]))


def install_stikdebug(target, work):
    ipa = work / "StikDebug.ipa"
    tool = work / "dylibify"
    fetch("https://github.com/StikDebug/StikDebug/releases/download/3.4.0/StikDebug-3.4.0.ipa", ipa, SD_SHA)
    fetch("https://github.com/LiveContainer/dylibify/releases/download/1.0/dylibify", tool, TOOL_SHA)
    tool.chmod(0o755)
    app = target / "Frameworks/StikDebugApp.framework"
    with ZipFile(ipa) as z:
        root = "Payload/StikDebug.app/"
        for item in z.infolist():
            if not item.filename.startswith(root) or item.is_dir():
                continue
            name = item.filename[len(root):]
            if name.startswith(("PlugIns/", "_CodeSignature/", "Watch/")) or name == "embedded.mobileprovision":
                continue
            if Path(name).is_absolute() or ".." in Path(name).parts:
                raise ValueError(name)
            dst = app / name
            dst.parent.mkdir(parents=True, exist_ok=True)
            dst.write_bytes(z.read(item))
            dst.chmod((item.external_attr >> 16) & 0o777 or 0o644)
    info = plistlib.loads((app / "Info.plist").read_bytes())
    if info["CFBundleShortVersionString"] != "3.4.0" or info["CFBundleExecutable"] != "StikDebug":
        raise ValueError("Unexpected StikDebug release")
    binary = app / "StikDebug"
    converted = work / "StikDebug.dylib"
    subprocess.run([tool, binary, converted], check=True)
    converted.replace(binary)
    binary.chmod(0o755)
    subprocess.run(["codesign", "--force", "--sign", "-", "--timestamp=none", binary], check=True)
    subprocess.run(["codesign", "--verify", binary], check=True)
    shutil.copy2("LiveContainer/.github/stikdebug/LCAppInfo.plist", app)
    for patch in Path("StikDebugPatches").glob("*/Localizable.strings"):
        dst = app / (patch.parent.name + ".lproj") / patch.name
        dst.parent.mkdir(exist_ok=True)
        table = strings(dst) if dst.exists() else {}
        table.update(strings(patch))
        dst.write_bytes(plistlib.dumps(table, fmt=plistlib.FMT_BINARY))
    print("Embedded StikDebug", info["CFBundleShortVersionString"], info["CFBundleVersion"])
