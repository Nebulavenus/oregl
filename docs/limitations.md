# Limitations, Platform Constraints & Resolution Log

This document tracks every upstream SDK bug, WebGL2 / OpenGL 3.3 Core platform constraint, and intentional `regl` difference encountered while building and auditing `oregl`, along with whether it has been fixed, mitigated, or remains open.

For a dedicated reference of **hard platform, browser spec, OpenGL 3.3 Core, and upstream SDK limits** that cannot be eliminated inside `oregl`, see [`docs/platform_limits.md`](./platform_limits.md).

---

## 1. Upstream Odin SDK (`js_wasm32` / `odin.js` / `vendor:wasm/WebGL`)

| Issue | Status | Details |
|---|---|---|
| Missing PBO support in `odin.js` (`BindBuffer(PIXEL_PACK_BUFFER)`, `ReadnPixels`, `Tex*Image{2,3}D`, `CompressedTex*Image{2,3}D`) | **Fixed (PR open)** | Maintained as a clean unified patch in `vendor/odin_patches/webgl2_pbo_odin_js.patch` (auto-applied onto upstream `odin.js` at WASM build time via `scripts/stage_odin_js.ps1`, keeping `$(odin root)` clean for `git pull`) and submitted in `odin-fork` (`fix-webgl2-pbo`). |
| `odin.js` bugs: `DeleteSync` calling `deleteSampler`, `ClientWaitSync`/`WaitSync` `BigInt` timeout, `GetActiveUniforms` return, `GetError` not clearing `lastError`, `UseProgram(0)`, `DeleteProgram`, zero-handle binds | **Fixed (PR open)** | Maintained in `vendor/odin_patches/webgl2_pbo_odin_js.patch` and submitted in `odin-fork`. |
| `vendor:wasm/WebGL` bugs: `CompressedTex{Sub}Image2DSlice` recursion, `GetQuery`/`ClientWaitSync` return types | **Fixed (PR open)** | Fixed in `odin-fork`; `oregl` avoids the recursive slice helpers. |
| Missing `GetQueryParameter` and `GetSyncParameter` in `odin.js` & `vendor:wasm/WebGL` | **Fixed (PR open) + Bridged** | Added in `vendor/odin_patches/webgl2_pbo_odin_js.patch` and `odin-fork`. Temporarily declared via `foreign webgl2_raw` in `oregl/backend_webgl2.odin` until the PR merges and the local Odin SDK is updated. |
| `CompressedTexSubImage3D` missing `zoffset` in installed `vendor:wasm/WebGL/webgl2.odin` | **Partially Open (Blocked on SDK update)** | Fixed in `vendor/odin_patches/webgl2_pbo_odin_js.patch` and `odin-fork`, but Odin rejects redeclaring a foreign proc with a different signature against the installed SDK. On `js_wasm32`, `oregl` supports full compressed 3D/2D-Array uploads (`x == 0 && y == 0 && z == 0`) via `webgl.CompressedTexImage3D`; partial sub-region updates (`x/y/z > 0`) on WebGL2 await the SDK update. |
| `BindBufferBase` / `BindBufferRange` missing `buffer == 0` null guard in `odin.js` | **Open (Minor, Upstream)** | `this.buffers[buffer]` passes `undefined` instead of `null` only if unbinding `0` before any buffer has been created in the context. Left unpatched in `odin.js` (low impact). |
| `Uniform{1,2,3,4}uiv`, `UniformMatrix{2,3,4}fv` only accept single elements in `vendor:wasm/WebGL` | **Mitigated in `oregl`** | `oregl/backend_webgl2.odin` loops over `odin.js`'s contiguous `loc + i` entries, and `oregl/shader.odin` + `oregl/command.odin` validate slice lengths via link-time active uniform introspection (falling back to cached `program_uniform_array_len` clamping) so excess elements cannot overwrite adjacent uniforms. |

### Post-PR Cleanup Checklist
Once `odin-fork` (`fix-webgl2-pbo`) merges upstream and the local Odin toolchain is updated:
1. Delete the `foreign webgl2_raw` block in `oregl/backend_webgl2.odin` and switch to `webgl.GetSyncParameter`, `webgl.GetQueryParameter`, and `webgl.CompressedTexSubImage3D` (enabling partial-offset compressed 3D/2D-Array subimages on WebGL2).
2. Delete `vendor/odin_patches/` and `scripts/stage_odin_js.ps1` so `build.ps1` copies Odin's built-in `odin.js` directly.

---

## 2. WebGL2 Browser Specification Constraints

| Constraint | Status | How `oregl` Handles It |
|---|---|---|
| `MAX_CLIENT_WAIT_TIMEOUT_WEBGL == 0` (browsers forbid blocking waits in `clientWaitSync`, raising `GL_INVALID_OPERATION`) | **Handled** | `oregl/backend_webgl2.odin` always calls `ClientWaitSync(sync, 0, 0)` and polls `GetSyncParameter(sync, SYNC_STATUS) == SIGNALED`. **Limitation:** `oregl.fence_wait` is non-blocking on WebGL2 (ignores `timeout_ns`). |
| Same-event-loop-turn deferral for `SYNC_STATUS` and `QUERY_RESULT_AVAILABLE` (anti-timing-attack rule) | **Handled** | Fences and queries never report ready within the same JS callback, even after `gl.finish()`. Poll on subsequent `requestAnimationFrame` ticks via `begin_frame`, `poll`, `poll_timers`, `query_is_pending`/`query_result_available`, or `async_readback_poll`. |
| `GetQueryParameter` returns `u32` in WebGL2 | **Open (Minor)** | `GL_TIME_ELAPSED` nanosecond values wrap at `2^32 - 1` ns (~4.29 seconds per single draw/pass on WebGL2). Desktop GL 3.3 uses full 64-bit `glGetQueryObjectui64v`. |
| `EXT_disjoint_timer_query_webgl2` availability & `GPU_DISJOINT_EXT` | **Handled** | Probed into `Limits.timer_query`; disjoint intervals discard invalid GPU samples cleanly. If a browser/driver disables the extension for privacy, `oregl` falls back to CPU-only command profiling with zero errors. |
| `glReadPixels` restricted format/type pairs on WebGL2 | **Fixed / Handled** | Both `oregl.read_pixels` and PBO-backed `oregl.Async_Readback` automatically read via WebGL2's guaranteed 4-channel pairs (`RGBA+UNSIGNED_BYTE`, `RGBA+FLOAT`, `RGBA_INTEGER+INT/UNSIGNED_INT`) and repack 1/2/3-channel, compact integer, and half-float formats (`R8`, `RG8`, `RGB8`, `R16F`, `RG16F`, `RGBA16F`, `R32F`, `RG32F`, `R32I`, `RG32I`, `R32UI`, `RG32UI`, `RGBA8UI`, `RGBA16UI`) with zero per-frame allocations in `Async_Readback` (`.R11F_G11F_B10F` is explicitly rejected on WebGL2). See [`docs/gpgpu_readback.md`](./gpgpu_readback.md). |
| `ELEMENT_ARRAY_BUFFER` cannot be bound to `COPY_READ_BUFFER` / `COPY_WRITE_BUFFER` on WebGL2 | **Fixed / Handled** | `buffer_read` binds element buffers to `GL_ELEMENT_ARRAY_BUFFER` (under `empty_vao`); `buffer_copy` transparently falls back to a CPU `buffer_read` + `buffer_subdata` transfer whenever either source or destination is `.Element_Array` on WebGL2 (supporting `.Element_Array` ↔ `.Element_Array` and `.Element_Array` ↔ non-`.Element_Array` copies alike). |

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

### Resolved in Post-Audit Feature Pass (Fixed)
All 8 remaining fixable `oregl` limitations have been implemented and verified across Mock, Desktop OpenGL 3.3 Core, and WebGL2:
- **3D / 2D-Array framebuffer copy**: `texture_copy_from_framebuffer` now accepts `dst_z: i32 = 0` and wraps `glCopyTexSubImage3D` / `webgl.CopyTexSubImage3D` for `.Tex_3D` and `.Tex_2D_Array` targets (with `dst_z` bounds validation).
- **WebGL2 cross-target `.Element_Array` `buffer_copy`**: `buffer_copy` now supports copying between `.Element_Array` and non-`.Element_Array` buffers on WebGL2 via a temporary CPU `buffer_read` + `buffer_subdata` fallback.
- **Per-command profiling opt-out**: `Command_Desc.profile` is now `Maybe(bool)` so `profile = false` explicitly opts a command out of CPU/GPU profiling even when `ctx.profiling_enabled` is `true` (`nil` inherits global setting, `true` explicitly opts in).
- **Context-loss persistent texture pixel recovery**: `Texture_Desc.persistent = true` retains an opt-in CPU shadow copy (`cpu_data` / `cpu_cube_faces`) updated on `texture_create`, `texture_update`, and full-size level-0 `texture_subimage`, automatically re-uploaded inside `notify_context_restored` (freed on `texture_resize`, PBO subimage, and destroy with 0 leaks).
- **Matrix vertex attributes & explicit attribute locations**: `Attribute_Desc.matrix_cols` (`2..4`) automatically expands across consecutive attribute locations (advancing offset by `size * data_type_size(type)` per column) in both hardware VAOs and `scratch_vao`; `Command_Desc.attrib_locations` binds explicit `glBindAttribLocation` mappings before program link (included in program cache deduplication and context-loss restoration).
- **Extended `Uniform_Value` types**: Added `[2]bool`, `[3]bool`, `[4]bool`, `[]bool`, `[][2]u32`, `[][3]u32`, `[][4]u32`, and `[]matrix[2, 2]f32` (with WebGL2 `program_uniform_array_len` clamping and static deep-clone/free).
- **In-place resource updates**: Added `vao_update`, `renderbuffer_update`, `framebuffer_update`, `framebuffer_size`, and `framebuffer_cube_update` preserving handles and cleaning up replaced attachments cleanly.
- **Extended `Limits` & extension queries**: Added `Limits.{max_viewport_dims, max_varying_vectors, vendor, renderer, version, glsl_version}` and `oregl.has_extension(ctx, name)`. (On `js_wasm32`, `vendor`/`renderer` remain `""` because upstream `odin.js` has no string `GetParameter`; see [`docs/platform_limits.md`](./platform_limits.md).)

### Resolved in Hardening, GPGPU Extensions & Game-Dev QoL Passes (Fixed)
- **Strict Validation & Introspection**: Added `Validation_Mode` (`.Default` → `.Assert` in `-debug`, `.Strict` in release), `Debug_Callback`, `KHR_debug` driver wiring, `push_debug_group`/`pop_debug_group`, `*_is_valid` handle queries, and link-time active uniform & UBO block-size validation.
- **GPGPU & Capability Extensions**: Added `Scatter_Pass`, `Prefix_Scan`, zero-stall `reduction_run_gpu`/`reduction_result_*`, `query_is_pending`, `Async_Readback` automatic context-loss fence recovery, compact integer formats (`.RGBA8UI`/`.RGBA16UI`), shared depth renderbuffers (`framebuffer_depth_renderbuffer`), and capability probing/gating for `EXT_color_buffer_half_float`, `EXT_float_blend`, and `WEBGL_compressed_texture_s3tc`/`etc`/`astc`.
- **Game-Dev Ergonomics**: Added virtual GLSL `#include` registry (`shader_register_include`/`unregister`/`clear`, block-comment-aware with O(1) composed-shader `include_gen` caching), `transient_alloc_ubo`/`transient_alloc_ubo_bytes`, declarative `pass_begin`/`pass_end` (`Pass_Desc` with float + `clear_color_i32`/`clear_color_u32`, MSAA `resolve_fbo`, `framebuffer_invalidate`, and mid-pass destroyed-FBO guards), and atomic live shader hot-reload (`command_reload_shader`, `shader_reload_all_using_includes`, `tf_ping_pong_reload_shader`).

### Remaining Intentional Omissions
- **JS/DOM-only `regl` APIs (intentionally omitted)**: Runtime JS codegen (`regl.prop`, `regl.context`, `regl.this` dynamic callbacks), `regl.frame` `requestAnimationFrame` loop ownership, and HTML `<img>`/`<video>`/`<canvas>` texture uploads.
- **Hard platform & upstream SDK limits**: See [`docs/platform_limits.md`](./platform_limits.md) for non-blocking WebGL2 syncs, same-turn query/fence deferral, `u32` WebGL2 timer wrap, `odin.js` string `GetParameter`, and installed-SDK `CompressedTexSubImage3D` `zoffset`.
