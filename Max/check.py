import sys, plistlib, re, zipfile
from verify_ipas import verify_ipa
path = sys.argv[1]
verify_ipa(path,"ultimate")
with zipfile.ZipFile(path) as z:
    root="Payload/LiveContainer.app/"
    ext=root+"PlugIns/TunnelProv.appex/"
    host=plistlib.loads(z.read(root+"Info.plist"))
    info=plistlib.loads(z.read(ext+"Info.plist"))
    assert info["CFBundleIdentifier"]==host["CFBundleIdentifier"]+".TunnelProv"
    assert info["CFBundleVersion"]==host["CFBundleVersion"]
    assert info["NSExtension"]["NSExtensionPointIdentifier"]=="com.apple.networkextension.packet-tunnel"
    assert info["NSExtension"]["NSExtensionPrincipalClass"]=="TunnelProv.PacketTunnelProvider"
    assert z.getinfo(ext+"TunnelProv").external_attr >> 16 & 0o111
    binary=z.read(ext+"TunnelProv")
    assert binary.startswith(bytes.fromhex("cffaedfe0c000001"))
    for key in (b"NetworkExtension.framework",b"PacketTunnelProvider",b"readPacketsWithCompletionHandler:",b"writePackets:withProtocols:"):
        assert key in binary,key
    for name in z.namelist():
        if name.startswith(root+"PlugIns/") and name.endswith(".appex/Info.plist"):
            assert plistlib.loads(z.read(name))["CFBundleIdentifier"].startswith(host["CFBundleIdentifier"]+".")
    for name in (root+"LiveContainer",ext+"TunnelProv"):
        data=z.read(name)
        for key in (b"packet-tunnel-provider",b"group.com.kdt.livecontainermax.tunnel"):
            assert key in data,(name,key)
    assert b"allow-vpn" in z.read(root+"LiveContainer")
    assert b"NETunnelProviderManager" in z.read(root+"Frameworks/LiveContainerSwiftUI.framework/LiveContainerSwiftUI")
    assert b"SideStore Team" in z.read(root+"LocalDevVPN-LICENSE.txt")
    assert z.testzip() is None
    print("Max structure validated. No device provisioning or runtime claim.")
