# Fix embedded SideStore login -20970 (align with iloader 2.4.9 / isideload 1.0.4)

## Background

The Apple GSA login endpoint returns `-20970` ("incorrect account information")
when the client fingerprint is not accepted. iloader fixed this in version 2.4.9
through isideload 1.0.4, while the SideStore `0.7.0-ultimate+6c257acf` embedded
in LiveContainer-Ultimate still sent the old fingerprint:

| Header | Old value | New value (iloader 2.4.9) |
| --- | --- | --- |
| `X-Apple-Client-App-Name` | `Xcode` | `isideload` |
| `X-Apple-I-Client-Bundle-Id` | `com.apple.dt.Xcode` | `me.nabdev.isideload` |
| `X-Apple-I-SRL-NO` | `C02000000000` | `C02000010000` |

Upstream reference: `nab138/isideload` commit `be83b0a` ("Change serial number
from all zeros"), shipped in `nab138/iloader` commit `6d88f5b` (Bump version and
isideload version to fix -20970) as version 2.4.9.

## Implementation

The `LiveContainer-Ultimate` packaging flow (`scripts/package_host.py`) reuses
the `SideStoreApp.framework` from the published 3.8.18.3 companion IPA and does
not rebuild SideStore inside this repository. The fix is therefore applied as a
**deterministic binary patch**:

- New `scripts/patch_isideload_20970.py`: rewrites only constants, single-line
  getters, and config fallbacks inside the embedded
  `Frameworks/SideStoreApp.framework/SideStore`; no new code segment is added.
  16 sites, 163 bytes in total. The patch covers:
  - Swift small string constants (`Xcode`, `C02000000000`)
  - C string `com.apple.dt.Xcode` and its descriptor length (`0x12` -> `0x13`)
  - Inline getter instructions (app name getter, bundle id length, serial getter)
  - The static default config singleton and the `sidesign-config.json` reader
    fallback branches (including derived length adjustments)
- `scripts/package_host.py` applies the patch right after copying the shared
  component and asserts the result before writing the IPA.
- `scripts/verify_ipas.py` asserts the three new header values and that the old
  serial number is gone.

The following items are intentionally left unchanged (matching iloader 2.4.9):

- `Constants.DeveloperServices.userAgent = "Xcode"`
- `(com.apple.dt.Xcode/26.0)` inside the GrandSlam UA
- `com.apple.gs.xcode.auth`, `X-Xcode-Version`, and the akd client fingerprint
- LoginRecovery rotation and the "apply login config" flow

## Verification

```bash
python3 scripts/verify_ipas.py \
  dist/releases/LiveContainer-SideStore-3.8.18-Ultimate.ipa \
  dist/releases/LiveContainer-SideStore-3.8.18-Ultimate-ThemeMod.ipa
```

Check a single IPA independently:

```bash
python3 scripts/patch_isideload_20970.py --self-test path/to/original.ipa
```

## Install notes

- Re-sign the patched IPA before installing it.
- If the device already has a `sidesign-config.json` caching the old
  fingerprint, run "Reset to default SideSign configuration" or re-run the
  one-tap login configuration after installing so the patched defaults take
  effect.

## Follow-up

If the companion SideStore is later rebuilt inside this repository, change these
three values directly in the SideSign / SideStore defaults instead and drop this
binary patch script.
