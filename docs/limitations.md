# Limitations, Platform Constraints & Resolution Log

This document tracks every upstream SDK bug, WebGL2 / OpenGL 3.3 Core platform constraint, and intentional `regl` difference encountered while building and auditing `oregl`, along with whether it has been fixed, mitigated, or remains open.

---

## 1. Upstream Odin SDK (`js_wasm32` / `odin.js` / `vendor:wasm/WebGL`)

| Issue | Status | Details |
|---|---|---|
| Missing PBO support in `odin.js` (`BindBuffer(PIXEL_PACK_BUFFER)`, `ReadnPixels`, `Tex*Image{2,3}D`, `CompressedTex*Image{2,3}D`) | **Fixed (PR open)** | Patched in `examples/wasm/odin.js` and submitted in `odin-fork` (`fix-webgl2-pbo`). |
| `odin.js` bugs: `DeleteSync` calling `deleteSampler`, `ClientWaitSync`/`WaitSync` `BigInt` timeout, `GetActiveUniforms` return, `GetError` not clearing `lastError`, `UseProgram(0)`, `DeleteProgram`, zero-handle binds | **Fixed (PR open)** | Patched in `examples/wasm/odin.js` and submitted in `odin-fork`. |
| `vendor:wasm/WebGL` bugs: `CompressedTex{Sub}Image2DSlice` recursion, `GetQuery`/`ClientWaitSync` return types | **Fixed (PR open)** | Fixed in `odin-fork`; `oregl` avoids the recursive slice helpers. |
| Missing `GetQueryParameter` and `GetSyncParameter` in `odin.js` & `vendor:wasm/WebGL` | **Fixed (PR open) + Bridged** | Added in `examples/wasm/odin.js` and `odin-fork`. Temporarily declared via `foreign webgl2_raw` in `oregl/backend_webgl2.odin` until the PR merges and the local Odin SDK is updated. |
| `CompressedTexSubImage3D` missing `zoffset` in installed `vendor:wasm/WebGL/webgl2.odin` | **Partially Open (Blocked on SDK update)** | Fixed in `examples/wasm/odin.js` and `odin-fork`, but Odin rejects redeclaring a foreign proc with a different signature against the installed SDK. On `js_wasm32`, `oregl` supports full compressed 3D/2D-Array uploads (`x == 0 && y == 0 && z == 0`) via `webgl.CompressedTexImage3D`; partial sub-region updates (`x/y/z > 0`) on WebGL2 await the SDK update. |
| `BindBufferBase` / `BindBufferRange` missing `buffer == 0` null guard in `odin.js` | **Open (Minor, Upstream)** | `this.buffers[buffer]` passes `undefined` instead of `null` only if unbinding `0` before any buffer has been created in the context. Left unpatched in `odin.js` (low impact). |
| `Uniform1uiv`, `UniformMatrix3fv`, `UniformMatrix4fv` only accept single elements in `vendor:wasm/WebGL` | **Mitigated in `oregl`** | `oregl/backend_webgl2.odin` loops over `odin.js`'s contiguous `loc + i` entries, and `oregl/shader.odin` + `oregl/command.odin` probe and cache `program_uniform_array_len` to clamp slices so excess elements cannot overwrite adjacent uniforms. |

### Post-PR Cleanup Checklist
Once `odin-fork` (`fix-webgl2-pbo`) merges upstream and the local Odin toolchain is updated:
1. Delete the `foreign webgl2_raw` block in `oregl/backend_webgl2.odin` and switch to `webgl.GetSyncParameter`, `webgl.GetQueryParameter`, and `webgl.CompressedTexSubImage3D` (enabling partial-offset compressed 3D/2D-Array subimages on WebGL2).
2. Delete the local `examples/wasm/odin.js` override so `build.ps1` copies Odin's built-in `odin.js`.

---

## 2. WebGL2 Browser Specification Constraints

| Constraint | Status | How `oregl` Handles It |
|---|---|---|
| `MAX_CLIENT_WAIT_TIMEOUT_WEBGL == 0` (browsers forbid blocking waits in `clientWaitSync`, raising `GL_INVALID_OPERATION`) | **Handled** | `oregl/backend_webgl2.odin` always calls `ClientWaitSync(sync, 0, 0)` and polls `GetSyncParameter(sync, SYNC_STATUS) == SIGNALED`. **Limitation:** `oregl.fence_wait` is non-blocking on WebGL2 (ignores `timeout_ns`). |
| Same-event-loop-turn deferral for `SYNC_STATUS` and `QUERY_RESULT_AVAILABLE` (anti-timing-attack rule) | **Handled** | Fences and queries never report ready within the same JS callback, even after `gl.finish()`. Poll on subsequent `requestAnimationFrame` ticks via `begin_frame`, `poll`, `poll_timers`, or `async_readback_poll`. |
| `GetQueryParameter` returns `u32` in WebGL2 | **Open (Minor)** | `GL_TIME_ELAPSED` nanosecond values wrap at `2^32 - 1` ns (~4.29 seconds per single draw/pass on WebGL2). Desktop GL 3.3 uses full 64-bit `glGetQueryObjectui64v`. |
| `EXT_disjoint_timer_query_webgl2` availability & `GPU_DISJOINT_EXT` | **Handled** | Probed into `Limits.timer_query`; disjoint intervals discard invalid GPU samples cleanly. If a browser/driver disables the extension for privacy, `oregl` falls back to CPU-only command profiling with zero errors. |
| `glReadPixels` restricted format/type pairs on WebGL2 | **Fixed / Partial Limitation** | `oregl.read_pixels` reads via WebGL2's guaranteed 4-channel pairs (`RGBA+UNSIGNED_BYTE`, `RGBA+FLOAT`, `RGBA_INTEGER+INT/UNSIGNED_INT`) and repacks non-RGBA/half-float formats (`R8`, `RG8`, `RGB8`, `R32F`, `RG32F`, `RGBA16F`, `R32I`, `RG32I`, `R32UI`, `RG32UI`). **Limitation:** `Async_Readback` PBOs transfer directly without repacking, so on WebGL2 they require a WebGL2-native 4-channel readback format (`.RGBA8`, `.RGBA32F`, `.RGBA32I`, `.RGBA32UI`). |
| `ELEMENT_ARRAY_BUFFER` cannot be bound to `COPY_READ_BUFFER` / `COPY_WRITE_BUFFER` on WebGL2 | **Handled** | `buffer_read` binds element buffers to `GL_ELEMENT_ARRAY_BUFFER` (under `empty_vao`); `buffer_copy` between two element buffers uses a temporary CPU read+subdata path on WebGL2. **Limitation:** Copying between an `.Element_Array` buffer and a non-`.Element_Array` buffer returns an error on WebGL2. |

---

## 3. Desktop OpenGL 3.3 Core Constraints

| Constraint | Status | How `oregl` Handles It |
|---|---|---|
| `glTexStorage2D/3D` (GL 4.2) and `glInvalidateFramebuffer` (GL 4.3) may be `nil` on strict GL 3.3 | **Fixed / Handled** | Guarded against `nil` function pointers. `TexStorage` fallback allocates mip levels via `glTexImage*` and sets `GL_TEXTURE_MAX_LEVEL = levels - 1`. **Limitation:** Immutable compressed textures require `ARB_texture_storage` / GL 4.2+ on Desktop GL. |
| `GL_ANY_SAMPLES_PASSED_CONSERVATIVE` not in GL 3.3 Core | **Handled** | Automatically mapped to `GL_ANY_SAMPLES_PASSED` in `oregl/backend_gl.odin`. |
| `EXT_texture_filter_anisotropic` not core until GL 4.6 | **Fixed** | `backend_gl.odin` queries `GL_NUM_EXTENSIONS` / `glGetStringi` for `GL_EXT_texture_filter_anisotropic` / `GL_ARB_texture_filter_anisotropic` instead of assuming support. |
| `GL_UNPACK_FLIP_Y_WEBGL` is WebGL-only | **Fixed** | Desktop GL performs an aligned-stride (`alignment`) CPU row flip across 2D, Cube, 2D-Array, and 3D uploads (skipped for compressed textures). |
| Core profile forbids attribute-less draws with VAO `0` | **Handled** | Persistent `empty_vao` is bound automatically for `gl_VertexID` / fullscreen-triangle draws. |

---

## 4. `oregl` Architecture & `regl` Parity Notes

### Resolved in Deep Audit (Fixed)
All 31 bugs identified during the `regl` parity and implementation audit were fixed and covered by regression tests:
- VAO/EBO clobbering on `.Element_Array` / `elements_*` uploads, per-draw `elements` override EBO tracking, constant-attribute (`glVertexAttrib4f`) re-application, dynamic attribute merging with VAO/command attributes, `scratch_vao` pre-validation & constant mask clearing, `instances == 0` no-op, `draw_batch` per-item uniform/UBO/texture restoration, texture-unit `pinned_mask` bitmask, deep-cloned `Uniform_Value` slices, UBO slot deduplication & `offset`-without-`size`, scoped single-stage shader inheritance, `draw_scoped` GPU timers, mid-scope `poll_timers` remapping, `poll()` timer draining, active `query_destroy` `end_query`, `refresh()` sampler unbinding, auto-viewport & auto-scissor on FBO bind/resize, `Init_Options` `Maybe(bool)` defaults, `Read_Options` `Maybe` FBO/format inheritance, `.R11F_G11F_B10F` packed pixel type, `.Stencil8` `GL_STENCIL_INDEX`, stencil-only `Framebuffer_Cube`, `blit_framebuffer` scissor/read-buffer/int-filter safety, GLSL ES 3.00 / 330 core adapter edge cases, compressed textures across targets, aligned `flip_y`, `TF_Ping_Pong` Separate validation & zero-init destroy safety, and `reduction_run` dimension/format handling.

### Remaining Limitations & Intentional Omissions
- **Context-loss texture pixel data**: `notify_context_restored` automatically recreates all GPU objects (programs, VAOs, framebuffers, renderbuffers, samplers, queries, texture storage/parameters, and `persistent` buffers/elements data), but **does not shadow-copy texture pixel bytes** — applications must re-upload dynamic/loaded texture contents inside `on_context_restored`.
- **3D / 2D-Array framebuffer copy**: `texture_copy_from_framebuffer` supports `.Tex_2D` and `.Tex_Cube` only (`copyTexSubImage3D` is not yet wrapped).
- **JS/DOM-only `regl` APIs (intentionally omitted)**: Runtime JS codegen (`regl.prop`, `regl.context`, `regl.this` dynamic callbacks), `regl.frame` `requestAnimationFrame` loop ownership, and HTML `<img>`/`<video>`/`<canvas>` texture uploads.
- **Unimplemented optional P2 parity helpers**:
  - Matrix vertex attribute helper (`mat2`/`mat3`/`mat4` auto-expanding across 2–4 attribute slots) and explicit `glBindAttribLocation` overrides.
  - Extra `Uniform_Value` array types (`[]matrix[2,2]f32`, `[][2..4]u32`, `[2..4]bool`, `[]bool`, non-square matrix arrays).
  - In-place `vao_update`, `renderbuffer_update`, `framebuffer_update`, `framebuffer_cube_update`.
  - Extended `Limits` string fields (`vendor`, `renderer`, `version`, `glsl`) and `has_extension(ctx, name)`.
  - Per-command `profile: Maybe(bool)` opt-out when global `ctx.profiling_enabled` is `true` (currently `Command_Desc.profile` is `bool` opt-in).
