# Terminus backend (draft, default off)

DarkSword cannot run on A19 / iOS 27 (bugs patched in iOS 26.1, MIE).
This draft adds a [Terminus](https://github.com/Revealer-team/Terminus)
ANE kernel R/W backend behind lara's existing `ds_*` interface, for
**exact profiles only**: iPhone18,1 / iPhone18,2 on iOS 27.0.1 (24A446).
No blanket iOS 27 or A19 support is claimed.

## Status

- iPhone18,2/24A446 Terminus profile: hardware-validated 2026-12-26
  (KRW PROOF PASS, KRW_API PROBE PASS, SpringBoard overlay).
  18,1/18,2 share a byte-identical 24A446 kernelcache.
- This lara integration: **untested on device, not compiled** by the
  contributor (no Xcode in that environment). Draft PR for review.
- Default off: `LARA_ENABLE_TERMINUS_BACKEND=0`. With it off, behaviour
  is unchanged (stubs only, DarkSword path untouched).

## Enable (for testing)

1. Vendor Terminus `sources/krw`, `sources/kaslr`, `resources/*.hwx`
   into the lara target (GPL-3.0; lara is AGPL-3.0 — combined work
   under AGPL-3.0, retain Terminus notices; maintainer to decide
   vendoring vs submodule).
2. Set `LARA_ENABLE_TERMINUS_BACKEND=1` in C/ObjC flags and add
   `LARA_ENABLE_TERMINUS_BACKEND` to `SWIFT_ACTIVE_COMPILATION_CONDITIONS`.
3. Build with Xcode 27 / iOS 27 SDK, sideload, run on 18,1/18,2 24A446.

## What works / what's stubbed

- `ds_run/kread/kwrite/kreadbuf/kwritebuf/kernel_base/slide` route to
  Terminus `krw_*` when backend active; socket getters return 0.
- `isunsupported()` relaxes only for 18,1/18,2 + 27.0.1 (build re-checked
  natively via `kern.osversion == 24A446`).
- Feature-gated off on Terminus (SPTM/code-signing limited, no bypass
  on A19): app decrypt, vnode folder/file redirect, APFS own/mod.
  Each logs the reason and fails closed.
- TODO(24A446): proc/task/ucred/sandbox/vnode struct offsets are not
  yet derived/validated for this kernelcache. `terminus_our_proc/task`
  return 0 and post-exploit stays fail-closed; iOS ≤26 offset values
  must not be substituted. xpf symbol resolution from the exact
  kernelcache is allowed to attempt (allproc static `0xfffffe000b79c840`).
