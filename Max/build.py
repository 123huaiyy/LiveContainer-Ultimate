"""Build the actual LocalDevVPN provider with the selected Xcode SDK."""
from pathlib import Path
import plistlib, subprocess, shutil
src = Path("Max/LocalDevVPN")
out = Path("build/TunnelProv.appex")
out.mkdir(parents=True, exist_ok=True)
info = plistlib.loads((src/"TunnelProv/Info.plist").read_bytes())
info.update(CFBundleIdentifier="com.kdt.livecontainermax.TunnelProv",
            CFBundlePackageType="XPC!", CFBundleExecutable="TunnelProv",
            CFBundleName="TunnelProv", CFBundleDevelopmentRegion="en",
            CFBundleShortVersionString="3.8.19",
            CFBundleVersion="3819."+Path("scripts/revision.txt").read_text().strip(),
            MinimumOSVersion="16.0", CFBundleSupportedPlatforms=["iPhoneOS"],
            UIDeviceFamily=[1,2])
info["NSExtension"]["NSExtensionPrincipalClass"]="TunnelProv.PacketTunnelProvider"
assert "$(" not in str(info)
(out/"Info.plist").write_bytes(plistlib.dumps(info))
ent = plistlib.loads((src/"TunnelProv/TunnelProv.entitlements").read_bytes())
ent["com.apple.security.application-groups"]=["group.com.kdt.livecontainermax.tunnel"]
entpath=out.parent/"MaxTunnel.entitlements"
entpath.write_bytes(plistlib.dumps(ent))
sdk=subprocess.check_output(["xcrun","--sdk","iphoneos","--show-sdk-path"],text=True).strip()
args=["xcrun","swiftc","-sdk",sdk,"-target","arm64-apple-ios16.0","-O","-swift-version","5",
      "-application-extension","-parse-as-library","-module-name","TunnelProv","-emit-executable",
      "-framework","NetworkExtension","-framework","Foundation"]
for option in ["-e","_NSExtensionMain","-rpath","@executable_path/../../Frameworks",
               "-sectcreate","__TEXT","__entitlements",str(entpath)]:
    args.extend(["-Xlinker",option])
subprocess.run(args+[str(src/"LocalDevVPN/Constants.swift"),str(src/"TunnelProv/CIDRValidator.swift"),
                     str(src/"TunnelProv/PacketTunnelProvider.swift"),"-o",str(out/"TunnelProv")],check=True)
subprocess.run(["codesign","--force","--sign","-","--entitlements",str(entpath),str(out)],check=True)
subprocess.run(["codesign","--verify","--strict",str(out)],check=True)
subprocess.run(["otool","-L",str(out/"TunnelProv")],check=True)
