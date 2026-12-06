# Hard Platform & Specification Limits

This document catalogs the **hard platform, browser specification, OpenGL 3.3 Core, and upstream SDK limits** that cannot be eliminated inside `oregl` itself, along with how `oregl` behaves under each limit and the recommended application patterns.

For the tracking log of fixed vs. open issues, see [`docs/limitations.md`](./limitations.md). For GPGPU readback and PBO repacking details, see [`docs/gpgpu_readback.md`](./gpgpu_readback.md). For tested browser versions and browser-specific quirks (such as Chromium's `ReadbackBufferShadowTracker` PBO warning), see [`docs/browser_compatibility.md`](./browser_compatibility.md).

---

## 1. WebGL2 Browser Specification Limits (`js_wasm32`)

These constraints are mandated by the Khronos WebGL 2.0 specification and browser security models across Chromium, Firefox, and Safari.

### 1.1 Non-Blocking Sync Waits (`MAX_CLIENT_WAIT_TIMEOUT_WEBGL == 0`)
- **Spec Limit:** Browsers cap `MAX_CLIENT_WAIT_TIMEOUT_WEBGL` to `0` nanoseconds. Passing any non-zero timeout to `gl.clientWaitSync` raises `GL_INVALID_OPERATION`.
- **`oregl` Behavior:** `backend_webgl2.odin` always invokes `ClientWaitSync(sync, 0, 0)` and checks `GetSyncParameter(sync, SYNC_STATUS) == SIGNALED`.
- **Impact:** `oregl.fence_wait(ctx, fence, timeout_ns)` is strictly non-blocking on WebGL2 (`timeout_ns` is ignored). Always treat fences as asynchronous polls.

### 1.2 Same-Event-Loop-Turn Query & Fence Deferral
- **Spec Limit:** To prevent GPU timing side-channel attacks, WebGL2 requires `SYNC_STATUS` (`gl.getSyncParameter`) and `QUERY_RESULT_AVAILABLE` (`gl.getQueryParameter`) to **never** report ready during the same JavaScript event-loop turn in which the sync/query was issued — even after calling `gl.flush()` or `gl.finish()`.
- **`oregl` Behavior:** `oregl.begin_frame`, `oregl.poll`, `oregl.poll_timers`, `oregl.fence_is_signaled`, `oregl.query_is_pending`, `oregl.query_result_available`, and `oregl.async_readback_poll` remain safe when polled every frame and resolve on the next `requestAnimationFrame` callback.
- **Impact:** Never spin-loop on a fence, query, or `Async_Readback` inside a single WASM frame; poll across frames.

### 1.3 32-Bit `GetQueryParameter` Timer Wrap (~4.29 Seconds)
- **Spec Limit:** WebGL2's `EXT_disjoint_timer_query_webgl2` returns `TIME_ELAPSED_EXT` via `getQueryParameter`, whose numeric return is cast to `u32` across the WASM FFI boundary.
- **`oregl` Behavior:** `oregl.query_result_u64` returns the `u32` value widened to `u64` on WebGL2, and true 64-bit `glGetQueryObjectui64v` on Desktop GL 3.3 Core.
- **Impact:** Any single profiled GPU pass lasting longer than `2^32 - 1` ns (~4.29 seconds) wraps on WebGL2. Normal frame/draw timings (microseconds to milliseconds) are unaffected.

### 1.4 `EXT_disjoint_timer_query_webgl2` Privacy Gating & Disjoint Events
- **Spec Limit:** Browsers (e.g., Firefox with fingerprinting protection, Safari, or certain mobile GPUs) may withhold `EXT_disjoint_timer_query_webgl2` entirely, or assert `GPU_DISJOINT_EXT` when GPU clocks throttle or power states change.
- **`oregl` Behavior:** `oregl` probes `ctx.limits.timer_query` at init. When unavailable, `oregl` falls back seamlessly to CPU-only command profiling with zero GL errors. When `GPU_DISJOINT_EXT` triggers, in-flight GPU timer samples are discarded rather than reporting corrupted durations.

### 1.5 `glReadPixels` Guaranteed 4-Channel Format/Type Pairs
- **Spec Limit:** WebGL2 only guarantees `readPixels` for `RGBA + UNSIGNED_BYTE`, `RGBA + FLOAT`, `RGBA_INTEGER + INT`, `RGBA_INTEGER + UNSIGNED_INT` (plus the implementation-defined pair). Single/dual-channel, compact integer (`.RGBA8UI`/`.RGBA16UI`), and half-float formats (`.R32F`, `.RG32F`, `.R8`, `.RG8`, `.RGBA16F`, etc.) are rejected directly by `glReadPixels`, and `.R11F_G11F_B10F` is not readable via `read_pixels`/`Async_Readback` on WebGL2.
- **`oregl` Behavior:** Both `oregl.read_pixels` and PBO-backed `oregl.Async_Readback` transparently transfer through the matching 4-channel WebGL2 pair and repack into the requested `Texture_Format` (explicitly rejecting `.R11F_G11F_B10F` and compressed formats on WebGL2).
- **Impact:** Under WebGL2, internal PBO staging buffers for narrow formats (e.g., `.R32F`) allocate 4× the element width in VRAM (matching RGBA transfer size), and `Async_Readback` unpacks into caller memory on `async_readback_poll` / `async_readback_read`.

### 1.6 `ELEMENT_ARRAY_BUFFER` Cross-Target Copy Rule
- **Spec Limit:** WebGL2 forbids binding a buffer created/bound as `ELEMENT_ARRAY_BUFFER` to any other target (including `COPY_READ_BUFFER` or `COPY_WRITE_BUFFER`).
- **`oregl` Behavior:** `oregl.buffer_copy` automatically falls back to a CPU `buffer_read` + `buffer_subdata` staging copy whenever either source or destination is `.Element_Array` on WebGL2.
- **Impact:** Cross-target copies involving `.Element_Array` on WebGL2 incur a synchronous CPU roundtrip (`getBufferSubData` + `bufferSubData`), whereas `.Array` ↔ `.Array` / `.Uniform` / `.Transform_Feedback` copies stay 100% GPU-side via `copyBufferSubData`.

### 1.7 No Compute Shaders or SSBOs
- **Spec Limit:** WebGL2 is based on OpenGL ES 3.0 and does not provide compute shaders (`GL_COMPUTE_SHADER`) or Shader Storage Buffer Objects (`GL_SHADER_STORAGE_BUFFER`).
- **`oregl` Behavior:** General-purpose GPU compute is implemented via fragment-shader ping-pong (`Ping_Pong`, `Ping_Pong_3D`, `Compute_Pass`, `Reduction_Pyramid`, `Prefix_Scan`), `GL_POINTS` scatter (`Scatter_Pass`), vertex-shader Transform Feedback (`TF_Ping_Pong`), and PBO readbacks (`Async_Readback`).

### 1.8 Floating-Point & Integer FBO Blending (`EXT_float_blend`)
- **Spec Limit:** WebGL 2 forbids hardware blending on 32-bit floating-point render targets (`R32F`, `RG32F`, `RGBA32F`) unless `EXT_float_blend` is enabled, and both WebGL 2 and OpenGL 3.3 Core forbid hardware blending on integer attachments (`R32UI`, `RGBA32I`, etc.).
- **`oregl` Behavior:** `oregl` probes and enables `EXT_float_blend` at init (`ctx.limits.float_blend`; always `true` on Desktop GL 3.3 Core) and validates `blend.enable` against active FBO attachment formats at draw time (and in `scatter_pass_dispatch`). Use `.RGBA16F` when `ctx.limits.float_blend == false`.

### 1.9 Half-Float FBO Fallback (`EXT_color_buffer_half_float`) & Compressed Texture Extensions
- **Spec Limit:** On some mobile/Safari WebGL2 devices, `EXT_color_buffer_float` is absent while `EXT_color_buffer_half_float` allows `.RGBA16F` color attachments and renderbuffers (`.R16F`, `.RG16F`, `.R32F`, `.RG32F`, `.RGBA32F`, and `.R11F_G11F_B10F` still require `EXT_color_buffer_float`). Similarly, WebGL2 rejects compressed formats (`BC1_*`/`BC3_RGBA`, `ETC2_*`, `ASTC_4x4`) with `GL_INVALID_ENUM` unless their corresponding extension is enabled, and Desktop OpenGL 3.3 Core exposes them via `GL_EXT_texture_compression_s3tc`, `GL_ARB_ES3_compatibility` (or GL 4.3+), and `GL_KHR_texture_compression_astc_ldr`.
- **`oregl` Behavior:** `oregl` automatically probes and enables `EXT_color_buffer_half_float`, `WEBGL_compressed_texture_s3tc`, `WEBGL_compressed_texture_etc`, and `WEBGL_compressed_texture_astc` at init, exposes them as `Limits.{color_buffer_half_float, compressed_texture_s3tc, compressed_texture_etc, compressed_texture_astc}`, and validates FBO/renderbuffer/texture creation against those flags.

---

## 2. Desktop OpenGL 3.3 Core Limits (Windows Native)

### 2.1 Optional GL 4.2 / 4.3 Entry Points (`glTexStorage*`, `glInvalidateFramebuffer`)
- **Spec Limit:** `glTexStorage2D`/`glTexStorage3D` (OpenGL 4.2 / `ARB_texture_storage`) and `glInvalidateFramebuffer` (OpenGL 4.3 / `ARB_invalidate_subdata`) are not mandatory in strict OpenGL 3.3 Core.
- **`oregl` Behavior:** `backend_gl.odin` guards these function pointers against `nil`. If `glTexStorage*` is unavailable, `oregl` falls back to mutable `glTexImage*` mip-chain allocation with `GL_TEXTURE_MAX_LEVEL = levels - 1`. If `glInvalidateFramebuffer` is unavailable, `framebuffer_invalidate` is a safe no-op.
- **Impact:** Immutable **compressed** textures (`immutable = true` with `.ETC2_*` / `.BC*` / `.ASTC_*`) require `ARB_texture_storage` / GL 4.2+ on Desktop GL.

### 2.2 Conservative Occlusion Queries (`GL_ANY_SAMPLES_PASSED_CONSERVATIVE`)
- **Spec Limit:** `GL_ANY_SAMPLES_PASSED_CONSERVATIVE` is OpenGL 4.3 / WebGL2 core, not GL 3.3 Core.
- **`oregl` Behavior:** `backend_gl.odin` automatically maps `.Any_Samples_Passed_Conservative` to `GL_ANY_SAMPLES_PASSED` on Desktop GL 3.3 Core.

### 2.3 Anisotropic Filtering Extension
- **Spec Limit:** Anisotropic filtering became core in OpenGL 4.6; on GL 3.3 Core it is exposed via `GL_EXT_texture_filter_anisotropic` or `GL_ARB_texture_filter_anisotropic`.
- **`oregl` Behavior:** `backend_gl.odin` explicitly checks `GL_NUM_EXTENSIONS` / `glGetStringi` before querying `GL_MAX_TEXTURE_MAX_ANISOTROPY_EXT`; otherwise `ctx.limits.max_anisotropy` reports `1.0` with zero GL errors.

### 2.4 `GL_UNPACK_FLIP_Y_WEBGL`
- **Spec Limit:** `UNPACK_FLIP_Y_WEBGL` exists only in WebGL.
- **`oregl` Behavior:** Desktop GL performs an aligned-stride CPU row flip when `Texture_Desc.flip_y == true` (uncompressed textures only; compressed block formats cannot be row-flipped on CPU and ignore `flip_y`).

### 2.5 Mandatory Non-Zero VAO & Core GLSL Adaptation
- **Spec Limit:** OpenGL 3.3 Core forbids drawing with VAO `0` bound and rejects `#version 300 es` / ES `precision` qualifiers.
- **`oregl` Behavior:** `oregl` maintains a persistent internal `empty_vao` for attribute-less (`gl_VertexID`) draws and automatically rewrites `#version 300 es` shaders to `#version 330 core` with precision qualifiers stripped.

---

## 3. Upstream Odin SDK (`js_wasm32` / `odin.js`) Limits

These limits come from Odin's `vendor:wasm/WebGL` and `odin.js` runtime bridge rather than WebGL2 itself:

| Limit | Current `oregl` Behavior | Upstream Resolution Path |
|---|---|---|
| `GetParameter` in `odin.js` only returns `i32` (no string `GetParameter` export) | `ctx.limits.vendor` and `ctx.limits.renderer` are `""` on `js_wasm32`; `version` returns `"WebGL 2.0"` and `glsl_version` returns `"WebGL GLSL ES 3.00"`. Desktop GL populates all four strings via `glGetString`. | Requires adding a string `GetParameter` / `WEBGL_debug_renderer_info` export in upstream `odin.js`. |
| `CompressedTexSubImage3D` in installed `vendor:wasm/WebGL/webgl2.odin` lacks `zoffset` | Full compressed 3D / 2D-Array uploads (`x == 0 && y == 0 && z == 0`) work via `webgl.CompressedTexImage3D`; partial sub-region updates (`x/y/z > 0`) on `js_wasm32` return without uploading until the SDK updates. | Fixed in `odin-fork` (`fix-webgl2-pbo` PR); once merged and SDK updated, switch `backend_webgl2.odin` directly to `webgl.CompressedTexSubImage3D`. |
| `Uniform{1,2,3,4}uiv` / `UniformMatrix{2,3,4}fv` in `vendor:wasm/WebGL` are single-element bindings | `backend_webgl2.odin` iterates contiguous `loc + i` entries; link-time active uniform introspection validates slice bounds (and falls back to cached `program_uniform_array_len` clamping when introspection info is absent) so oversized slices cannot overwrite neighboring uniforms. | Safe and transparent inside `oregl`. |
| `BindBufferBase` / `BindBufferRange` null guard for `buffer == 0` in `odin.js` | `oregl` avoids unbinding `0` before buffers exist. | Minor upstream cleanup in `odin.js`. |

---

## 4. Intentional `regl` Architectural Boundaries

Unlike JavaScript `regl`, `oregl` is a static, zero-codegen, manual-memory Odin library:
- **No JS runtime codegen** (`regl.prop`, `regl.context`, `regl.this` closure compilation): replaced by explicit `Draw_Args`, `State_Overrides`, `pass_begin`/`pass_end`, and `scope_begin`/`scope_end`/`scope_call`.
- **No event-loop ownership** (`regl.frame`): the application owns its `requestAnimationFrame` or SDL3 main loop and calls `oregl.begin_frame` / `oregl.poll`.
- **No DOM media uploads** (`HTMLImageElement`, `HTMLVideoElement`, `HTMLCanvasElement`): `oregl` accepts raw `[]byte` pixel buffers and PBO `Buffer_Handle`s across all targets.
- **Texture persistence is opt-in** (`Texture_Desc.persistent = true`): to avoid doubling VRAM usage in CPU RAM by default, only textures created with `persistent = true` keep a CPU shadow copy for automatic WebGL2 context-loss pixel recovery (full level-0 uploads via `texture_create`, `texture_update`, or full-size level-0 `texture_subimage`). Render-target and PBO-populated textures should still be re-rendered in `on_context_restored`; `Async_Readback` automatically discards aborted in-flight fences on context loss/restore so rings never deadlock.
