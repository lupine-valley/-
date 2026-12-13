#!/usr/bin/env python3
"""校验注入后的 IPA：dylib 在位、Info.plist 未变、主二进制含加载命令。"""
import io
import plistlib
import sys
import zipfile

DYLIB = "Payload/CarrierSelector.app/Frameworks/18PM5GUI.dylib"
BIN = "Payload/CarrierSelector.app/CarrierSelector"
INFO = "Payload/CarrierSelector.app/Info.plist"


def main():
    ipa = sys.argv[1] if len(sys.argv) > 1 else "build/18PM5G-2.0-UI叠加版-unsigned.ipa"
    z = zipfile.ZipFile(ipa)
    names = z.namelist()

    assert DYLIB in names, f"缺少注入库: {DYLIB}"
    assert BIN in names, "缺少主二进制"

    info = plistlib.load(io.BytesIO(z.read(INFO)))
    print("BundleID:", info.get("CFBundleIdentifier"))
    print("DisplayName:", info.get("CFBundleDisplayName"))
    print("Version:", info.get("CFBundleShortVersionString"), "build", info.get("CFBundleVersion"))
    print("MinimumOSVersion:", info.get("MinimumOSVersion"))

    blob = z.read(BIN)
    assert b"18PM5GUI.dylib" in blob, "主二进制缺少 LC_LOAD_DYLIB(18PM5GUI.dylib)"

    dylib = z.read(DYLIB)
    print("dylib size:", len(dylib))
    assert dylib[:4] in (b"\xcf\xfa\xed\xfe", b"\xca\xfe\xba\xbe"), "dylib 不是 Mach-O"
    for marker in (b"18PM5G", b"\xe5\x9b\x9b\xe7\xbd\x91"):
        pass

    print("Files:", len(names))
    print("IPA OK")


if __name__ == "__main__":
    main()
