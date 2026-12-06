# Vendored Upstream Odin WebGL2 Runtime Patches

While the upstream Odin PR (`fix-webgl2-pbo`) is still open, this directory preserves the exact `odin.js` WebGL2 runtime fixes required by `oregl` without modifying your local Odin compiler checkout (`$(odin root)`), so `git pull` on Odin always stays clean and conflict-free.

## Contents

- `webgl2_pbo_odin_js.patch` — Minimal unified diff (`-p1`) against upstream `$(odin root)/core/sys/wasm/js/odin.js` fixing:
  - `GetError`: clears `this.lastError = 0` directly instead of calling `this.recordError(0)`.
  - `BindBuffer`: tracks `currentPixelPackBufferBinding` / `currentPixelUnpackBufferBinding` on WebGL2 and always calls `this.ctx.bindBuffer`.
  - PBO byte-offset overloads for `ReadnPixels`, `TexImage2D`, `TexSubImage2D`, `TexImage3D`, `TexSubImage3D`, `CompressedTexImage2D`, `CompressedTexSubImage2D`, `CompressedTexImage3D`, and `CompressedTexSubImage3D`.
  - `DeleteProgram`: clears `this.programInfos[id] = null`.
  - `GetQueryParameter` and `GetSyncParameter` WebGL2 bindings.
  - `DeleteSync`: calls `this.ctx.deleteSync(obj)` (instead of `deleteSampler`).
  - `ClientWaitSync` / `WaitSync`: converts `BigInt` timeout via `Number(timeout)`.
  - `GetActiveUniforms`: stores returned `res` array instead of writing back input `indices`.
  - Null guards (`id ? arr[id] : null`) on `BindSampler`, `BindTransformFeedback`, and `BindVertexArray`.
- `odin.js` — Known-good pre-patched fallback copy (used only if `git apply` fails after a major upstream refactor of `core/sys/wasm/js/odin.js`).

## How `build.ps1` Uses This Directory

Every WASM build (`.\build.ps1 wasm`, `serve`, `run-wasm`, `release`) runs `scripts/stage_odin_js.ps1`:

1. Reads the current upstream `$(odin root)/core/sys/wasm/js/odin.js` (so you automatically inherit new upstream Odin runtime changes after `git pull`).
2. Checks if upstream already includes the PR (`GetSyncParameter`, `GetQueryParameter`, and PBO `ReadnPixels`).
   - **If merged upstream**: copies upstream `odin.js` directly into `build/web*/odin.js` and notifies you that `vendor/odin_patches/` can be removed.
   - **If not yet merged**: applies `vendor/odin_patches/webgl2_pbo_odin_js.patch` onto a build-local copy in `build/web*/odin.js` (leaving `$(odin root)` untouched).
   - **If the patch fails to apply cleanly**: warns with the `git apply` error and falls back to `vendor/odin_patches/odin.js`.

## After Updating Odin (`git pull`)

Run:

```powershell
.\build.ps1 sync-odin-js
```

This verifies that `webgl2_pbo_odin_js.patch` still applies cleanly to your newly pulled upstream `$(odin root)/core/sys/wasm/js/odin.js` and refreshes the fallback `vendor/odin_patches/odin.js` copy.

## Cleanup Once Upstream PR Merges

1. Delete `vendor/odin_patches/` and `scripts/stage_odin_js.ps1` (update `Ensure-WebDir` in `build.ps1` to copy `$(odin root)/core/sys/wasm/js/odin.js` directly).
2. Remove the temporary `foreign webgl2_raw` block in `oregl/backend_webgl2.odin` and switch to `webgl.GetSyncParameter`, `webgl.GetQueryParameter`, and `webgl.CompressedTexSubImage3D`.
