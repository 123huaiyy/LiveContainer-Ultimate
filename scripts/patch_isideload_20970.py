#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
patch_isideload_20970.py

Port the three client-identity changes that fix Apple GSA login error -20970
from iloader v2.4.9 (isideload 1.0.4, commit be83b0a "Change serial number
from all zeros") onto the Swift binary embedded in LiveContainer-Ultimate:

  Payload/LiveContainer.app/Frameworks/SideStoreApp.framework/SideStore

  X-Apple-Client-App-Name     : "Xcode"              -> "isideload"
  X-Apple-I-Client-Bundle-Id  : "com.apple.dt.Xcode" -> "me.nabdev.isideload"
  X-Apple-I-SRL-NO            : "C02000000000"       -> "C02000010000"

Only Swift string constants in __TEXT/__DATA_CONST, the constant-loading
instructions of single-instruction getters, and the default-value fallbacks
of the config reader are rewritten. No new unsigned code segment is added and
every other zip entry stays byte-for-byte identical. The IPA only needs to be
re-signed on install (AltStore / SideStore / Sideloadly, etc.).

Usage:
    # Called automatically by scripts/package_host.py via
    # apply_patches() / verify_patched_binary()
    python patch_isideload_20970.py <original IPA> <output IPA>
    python patch_isideload_20970.py --self-test <original IPA>
"""

from __future__ import annotations

import hashlib
import io
import os
import struct
import sys
import zipfile

TARGET_MEMBER = "Payload/LiveContainer.app/Frameworks/SideStoreApp.framework/SideStore"
BINARY_RELATIVE_PATH = "Frameworks/SideStoreApp.framework/SideStore"
IMAGE_BASE = 0x100000000  # __TEXT vmaddr; SideStore is arm64-only, so fileoff == vaddr - IMAGE_BASE


# ---------------------------------------------------------------------------
# Minimal ARM64 encoder (only the instructions this patch needs)
# ---------------------------------------------------------------------------
def _adrp(rd: int, pc: int, target: int) -> int:
    imm = ((target & ~0xFFF) - (pc & ~0xFFF)) >> 12
    if not -(1 << 20) <= imm < (1 << 20):
        raise ValueError("adrp out of range")
    immlo = imm & 0x3
    immhi = (imm >> 2) & 0x7FFFF
    return 0x90000000 | (immlo << 29) | (immhi << 5) | rd


def _add_imm(rd: int, rn: int, imm: int) -> int:
    assert 0 <= imm <= 0xFFF
    return 0x91000000 | (imm << 10) | (rn << 5) | rd


def _sub_imm(rd: int, rn: int, imm: int) -> int:
    assert 0 <= imm <= 0xFFF
    return 0xD1000000 | (imm << 10) | (rn << 5) | rd


def _movz(rd: int, imm16: int, shift: int = 0) -> int:
    assert shift in (0, 16, 32, 48)
    return 0xD2800000 | ((shift // 16) << 21) | ((imm16 & 0xFFFF) << 5) | rd


def _ldp(rt: int, rt2: int, rn: int, imm: int) -> int:
    assert imm % 8 == 0 and -64 <= imm // 8 <= 63
    return 0xA9400000 | (((imm >> 3) & 0x7F) << 15) | (rt2 << 10) | (rn << 5) | rt


def _stp(rt: int, rt2: int, rn: int, imm: int) -> int:
    assert imm % 8 == 0 and -64 <= imm // 8 <= 63
    return 0xA9000000 | (((imm >> 3) & 0x7F) << 15) | (rt2 << 10) | (rn << 5) | rt


def _csel(rd: int, rn: int, rm: int, cond: int = 0) -> int:
    return 0x9A800000 | (rm << 16) | (cond << 12) | (rn << 5) | rd


_CSEL_EQ = 0
_CMP_X1_0 = 0xF100003F  # cmp x1, #0
_NOP = 0xD503201F
_RET = 0xD65F03C0

# Key data addresses (vaddr)
XCODE_SMALL_STR = 0x100E317D0      # 16-byte Swift small string: "Xcode" (getter 0x10063bb64)
SERIAL_SMALL_STR = 0x100E317E0     # 16-byte Swift small string: "C02000000000" (getter 0x10063bbac)
BUNDLE_ID_CSTR = 0x100F4F560       # "com.apple.dt.Xcode\0" (referenced by the descriptor / large string literal)
BUNDLE_ID_DESCRIPTOR = 0x1011AD4D8  # {0xD000000000000012, tagged ptr(content-0x20)}

# New/old small strings and C strings
NEW_CLIENT_APP_NAME = b"isideload"          # 9 bytes
NEW_SERIAL = b"C02000010000"                # 12 bytes
NEW_BUNDLE_ID = b"me.nabdev.isideload"      # 19 bytes


def _swift_small_string(text: bytes) -> bytes:
    """Encode a <=15-byte Swift small string into its 16-byte memory layout."""
    assert len(text) <= 15
    return text.ljust(15, b"\x00") + bytes([0xE0 | len(text)])


def _words(*ins: int) -> bytes:
    return b"".join(struct.pack("<I", w) for w in ins)


# ---------------------------------------------------------------------------
# Patch table: each entry is (name, file offset, expected old bytes, new bytes)
# ---------------------------------------------------------------------------
def build_patches() -> list[tuple[str, int, bytes, bytes]]:
    patches: list[tuple[str, int, bytes, bytes]] = []
    add = lambda name, addr, old, new: patches.append((name, addr - IMAGE_BASE, old, new))

    # --- 1. Swift string constants -----------------------------------------
    # "Xcode" -> "isideload" (small string: word0 = first 8 bytes,
    # word1 = next 7 bytes + length tag)
    add(
        "const.small_string.client_app_name",
        XCODE_SMALL_STR,
        _swift_small_string(b"Xcode"),
        _swift_small_string(NEW_CLIENT_APP_NAME),
    )
    # "C02000000000" -> "C02000010000" (8th character '0' -> '1', length unchanged)
    add(
        "const.small_string.serial_number",
        SERIAL_SMALL_STR,
        _swift_small_string(b"C02000000000"),
        _swift_small_string(NEW_SERIAL),
    )
    # "com.apple.dt.Xcode" -> "me.nabdev.isideload" (18 -> 19 bytes; enough zero padding follows)
    add(
        "const.cstring.client_bundle_id",
        BUNDLE_ID_CSTR,
        b"com.apple.dt.Xcode\x00",
        NEW_BUNDLE_ID + b"\x00",
    )
    # Large-string descriptor count/flags word: 0xD000000000000012 -> ...13
    add(
        "const.descriptor.client_bundle_id.count",
        BUNDLE_ID_DESCRIPTOR,
        struct.pack("<Q", 0xD000000000000012),
        struct.pack("<Q", 0xD000000000000013),
    )

    # --- 2. Inline getters (the original functions encode constants in the
    #        instruction stream) --------------------------------------------
    # 0x10063bb70: getter inlines "Xcode" (x0=word0, x1=word1)
    #   rewrite it to load the patched 16 bytes from 0x100e317d0.
    add(
        "getter.inline.client_app_name",
        0x10063BB70,
        _words(
            0xD28C6B00,  # mov x0, #0x6358
            0xF2AC8DE0,  # movk x0, #0x646f, lsl #16
            0xF2C00CA0,  # movk x0, #0x65, lsl #32
            0xD2FCA001,  # mov x1, #-0x1b00000000000000
            0xD65F03C0,  # ret
        ),
        _words(
            _adrp(9, 0x10063BB70, XCODE_SMALL_STR),
            _add_imm(9, 9, XCODE_SMALL_STR & 0xFFF),
            _ldp(0, 1, 9, 0),
            _RET,
            _NOP,
        ),
    )
    # 0x10063bbb8: getter inlines "C02000000000"
    #   rewrite it to load the patched 16 bytes from 0x100e317e0.
    add(
        "getter.inline.serial_number",
        0x10063BBB8,
        _words(
            0xB204C7E0,  # mov x0, #0x3030303030303030
            0xF2860860,  # movk x0, #0x3043
            0xF2A60640,  # movk x0, #0x3032, lsl #16
            0xD2860601,  # mov x1, #0x3030
            0xF2A60601,  # movk x1, #0x3030, lsl #16
            0xF2FD8001,  # movk x1, #0xec00, lsl #48
            0xD65F03C0,  # ret
        ),
        _words(
            _adrp(9, 0x10063BBB8, SERIAL_SMALL_STR),
            _add_imm(9, 9, SERIAL_SMALL_STR & 0xFFF),
            _ldp(0, 1, 9, 0),
            _RET,
            _NOP,
            _NOP,
            _NOP,
        ),
    )
    # 0x10063bb90: getter inlines "com.apple.dt.Xcode"; only the length 0x12
    # needs to become 0x13 (the content pointer still targets
    # 0x100f4f520 = 0xf4f560 - 0x20 and shares the rewritten C string).
    add(
        "getter.inline.client_bundle_id.length",
        0x10063BBA0,
        _words(0xD2800240),  # mov x0, #0x12
        _words(_movz(0, 0x13)),
    )

    # --- 3. Static default config singleton initializer (0x100682954) ------
    # x11 also serves as the base for several length computations (add/orr
    # derive lengths 23/19/58/64/32). Only the base 0x12 -> 0x13 changes, and
    # the addends for UA58/appIDKey64/UA32 are adjusted so the other string
    # lengths stay unchanged.
    add(
        "static_init.base_flag_count",
        0x100682AF8,
        _words(0xD280024B),  # mov x11, #0x12
        _words(_movz(11, 0x13)),
    )
    # Default "Xcode" at [x19+0x48] -> load 16 bytes from 0x100e317d0
    # (preserve x8/x10 for the later DeveloperServices UserAgent "Xcode" at [x19+0xc8])
    add(
        "static_init.client_app_name",
        0x100682B08,
        _words(0xD28C6B08, 0xF2AC8DE8, 0xF2C00CA8, 0xA904AA68),
        _words(
            _adrp(12, 0x100682B08, XCODE_SMALL_STR),
            _add_imm(12, 12, XCODE_SMALL_STR & 0xFFF),
            _ldp(12, 13, 12, 0),
            _stp(12, 13, 19, 0x48),
        ),
    )
    # UA length: original mov w12,#0x28; orr x12,x11,x12 -> 0x13 | 0x28 = 0x3B (wrong)
    # change to add x12, x11, #0x27 -> 0x3A (58) OK
    add(
        "static_init.ua_length",
        0x100682B1C,
        _words(0x5280050C, 0xAA0C016C),  # mov w12,#0x28 ; orr x12,x11,x12
        _words(_add_imm(12, 11, 0x27), _NOP),
    )
    # appIDKey length: add x12,x11,#0x2e -> 0x2d (0x13+0x2d=0x40=64)
    add(
        "static_init.appidkey_length",
        0x100682B28,
        _words(0x9100B96C),
        _words(_add_imm(12, 11, 0x2D)),
    )
    # AppleAuth UA length: add x11,x11,#0xe -> 0xd (0x13+0xd=0x20=32)
    add(
        "static_init.authkit_ua_length",
        0x100682B30,
        _words(0x9100396B),
        _words(_add_imm(11, 11, 0xD)),
    )

    # --- 4. SideSign config reader / defaults fallback function (0x1006ff14c) --
    # 0x1006ff3fc: default "Xcode" (fallback when the config is empty, for clientAppName)
    add(
        "config_reader.default_client_app_name.site1",
        0x1006FF3FC,
        _words(0xD28C6B08, 0xF2AC8DE8, 0xF2C00CA8, 0xF100003F, 0x9A800108, 0xD2FCA009, 0x9A810136),
        _words(
            _adrp(8, 0x1006FF3FC, XCODE_SMALL_STR),
            _add_imm(8, 8, XCODE_SMALL_STR & 0xFFF),
            _ldp(9, 22, 8, 0),
            _CMP_X1_0,
            _csel(8, 9, 0, _CSEL_EQ),
            _csel(22, 22, 1, _CSEL_EQ),
            _NOP,
        ),
    )
    # 0x1006ff47c: default "com.apple.dt.Xcode" length 0x17-5=0x12 -> 0x17-4=0x13
    add(
        "config_reader.default_client_bundle_id.length",
        0x1006FF47C,
        _words(_sub_imm(28, 8, 5)),  # sub x28, x8, #5
        _words(_sub_imm(28, 8, 4)),
    )
    # 0x1006ff6fc and 0x1006ff848: the other two inline default "Xcode" sites
    _default_xcode_5 = _words(0xD2FCA008, 0xD28C6B09, 0xF2AC8DE9, 0xF2C00CA9, 0xA937A3A9)
    _load_new_name_5 = _words(
        _adrp(9, 0x1006FF6FC, XCODE_SMALL_STR),
        _add_imm(9, 9, XCODE_SMALL_STR & 0xFFF),
        _ldp(8, 10, 9, 0),
        _stp(8, 10, 29, -0x88),
        _NOP,
    )
    add("config_reader.default_client_app_name.site2", 0x1006FF6FC, _default_xcode_5, _load_new_name_5)
    add(
        "config_reader.default_client_app_name.site3",
        0x1006FF848,
        _default_xcode_5,
        _words(
            _adrp(9, 0x1006FF848, XCODE_SMALL_STR),
            _add_imm(9, 9, XCODE_SMALL_STR & 0xFFF),
            _ldp(8, 10, 9, 0),
            _stp(8, 10, 29, -0x88),
            _NOP,
        ),
    )

    return patches


def apply_patches(blob: bytes) -> bytes:
    data = bytearray(blob)
    for name, off, old, new in build_patches():
        cur = bytes(data[off:off + len(old)])
        if cur != old:
            raise AssertionError(
                f"[{name}] raw bytes mismatch at offset 0x{off:x}:\n"
                f"  expected {old.hex()}\n  actual   {cur.hex()}"
            )
        data[off:off + len(new)] = new
    return bytes(data)


def verify_patched_binary(blob: bytes) -> None:
    # New values must be present as data constants
    assert b"isideload" in blob, "missing isideload"
    assert NEW_BUNDLE_ID in blob, "missing me.nabdev.isideload"
    assert NEW_SERIAL in blob, "missing C02000010000"
    # Old serial must no longer exist as a data constant
    assert b"C02000000000" not in blob, "old serial C02000000000 is still present"
    # Standalone old bundle id must be gone (the "(com.apple.dt.Xcode/26.0)"
    # version tag inside the UA stays untouched)
    assert b"(com.apple.dt.Xcode/26.0)" in blob, "the Xcode version tag inside the UA was modified unexpectedly"

    # Exact check of key constant data
    def read16(vaddr: int) -> bytes:
        o = vaddr - IMAGE_BASE
        return blob[o:o + 16]

    assert read16(XCODE_SMALL_STR) == _swift_small_string(NEW_CLIENT_APP_NAME)
    assert read16(SERIAL_SMALL_STR) == _swift_small_string(NEW_SERIAL)
    o = BUNDLE_ID_CSTR - IMAGE_BASE
    assert blob[o:o + len(NEW_BUNDLE_ID)] == NEW_BUNDLE_ID
    # descriptor count
    o = BUNDLE_ID_DESCRIPTOR - IMAGE_BASE
    assert struct.unpack_from("<Q", blob, o)[0] == 0xD000000000000013
    # Old login constants must no longer exist at the exact locations
    assert read16(XCODE_SMALL_STR) != _swift_small_string(b"Xcode")
    assert read16(SERIAL_SMALL_STR) != _swift_small_string(b"C02000000000")


def patch_ipa(in_ipa: str, out_ipa: str) -> None:
    with zipfile.ZipFile(in_ipa, "r") as zin:
        infos = zin.infolist()
        target_info = next((i for i in infos if i.filename == TARGET_MEMBER), None)
        if target_info is None:
            raise SystemExit(f"Embedded SideStore binary not found: {TARGET_MEMBER}")
        src_blob = zin.read(TARGET_MEMBER)
        patched_blob = apply_patches(src_blob)
        verify_patched_binary(patched_blob)

        os.makedirs(os.path.dirname(os.path.abspath(out_ipa)), exist_ok=True)
        tmp = out_ipa + ".tmp"
        with zipfile.ZipFile(tmp, "w", compression=zipfile.ZIP_DEFLATED) as zout:
            for info in infos:
                if info.filename == TARGET_MEMBER:
                    zi = zipfile.ZipInfo(info.filename, date_time=info.date_time)
                    zi.compress_type = info.compress_type
                    zi.external_attr = info.external_attr
                    zi.internal_attr = info.internal_attr
                    zi.create_system = info.create_system
                    zi.flag_bits = info.flag_bits
                    zout.writestr(zi, patched_blob)
                else:
                    zi = zipfile.ZipInfo(info.filename, date_time=info.date_time)
                    zi.compress_type = info.compress_type
                    zi.external_attr = info.external_attr
                    zi.internal_attr = info.internal_attr
                    zi.create_system = info.create_system
                    zi.flag_bits = info.flag_bits
                    zout.writestr(zi, zin.read(info.filename))
        os.replace(tmp, out_ipa)

    # Re-verify the output IPA
    with zipfile.ZipFile(out_ipa, "r") as z:
        assert z.testzip() is None, "output IPA archive is corrupt"
        v = z.read(TARGET_MEMBER)
        verify_patched_binary(v)
        with zipfile.ZipFile(in_ipa, "r") as z0:
            for info in z0.infolist():
                if info.filename == TARGET_MEMBER:
                    assert z.read(info.filename) == patched_blob
                else:
                    assert z.read(info.filename) == z0.read(info.filename), f"entry changed unexpectedly: {info.filename}"
    print(f"[OK] wrote patched IPA: {out_ipa}")
    print(f"     size: {os.path.getsize(out_ipa):,} bytes")
    print(f"     SHA256: {hashlib.sha256(open(out_ipa, 'rb').read()).hexdigest()}")
    print(f"     SideStore binary SHA256: {hashlib.sha256(patched_blob).hexdigest()}")


def main() -> int:
    if len(sys.argv) != 3:
        print(__doc__, file=sys.stderr)
        return 2
    if sys.argv[1] == "--self-test":
        with zipfile.ZipFile(sys.argv[2], "r") as z:
            src = z.read(TARGET_MEMBER)
        out = apply_patches(src)
        verify_patched_binary(out)
        diffs = [i for i in range(len(src)) if src[i] != out[i]]
        print(f"[self-test] {len(diffs)} bytes changed:")
        for i in diffs:
            print(f"  file 0x{i:08x} (vaddr 0x{i + IMAGE_BASE:09x}): {src[i]:02x} -> {out[i]:02x}")
        return 0
    patch_ipa(sys.argv[1], sys.argv[2])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
