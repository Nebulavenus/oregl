# Browser & Backend Compatibility Matrix

This document tracks tested browsers, WebGL2 / ANGLE / GPU backends, browser-specific quirks or driver bugs encountered with `oregl`, and how `oregl` mitigates them. Update the matrix below as additional browsers (Firefox, Safari, Edge, mobile) are verified.

For hard WebGL2 / OpenGL 3.3 Core / Odin SDK specification limits, see [`docs/platform_limits.md`](./platform_limits.md).

---

## 1. Tested Browser & Backend Matrix

| Browser / Runtime | Engine / Backend | OS | Showcase (11 Scenes) | Key WebGL2 Caps | WebGL Console Warnings | Date / Notes |
| --- | --- | --- | --- | --- | --- | --- |
| **Chromium `156.0.8078.4`** *(Playwright r1248)* | Blink + ANGLE (Hardware GPU) | Windows x64 | Verified (Boot + Scenes 5, 9 & 10) | `float_fbo=true`, `half_fbo=true`, `float_blend=true`, `aniso=16.0` | **0** *(checked via CDP `Log.entryAdded`)* | Reproduced & verified fix for `ReadbackBufferShadowTracker` warning (`0` warnings on PBO readback & unpack). |
| **Chromium `156.0.8078.4`** *(Playwright r1248)* | Blink + ANGLE (SwiftShader) | Windows x64 | **11/11 Pass** + Hot-Reload + `R32UI` VisBuf + `WEBGL_lose_context` | `float_fbo=true`, `half_fbo=true`, `float_blend=true`, `aniso=16.0` | **0** WebGL errors / `0` PBO shadow warnings *(SwiftShader logs benign `GL Driver Message` for PBO unpack)* | Automated verification via headless CDP (`glError=0`, `0` exceptions). |
| **Native Desktop GL 3.3 Core** *(SDL3)* | `vendor:OpenGL` + `vendor:sdl3` | Windows x64 | `18/18` unit+GPU tests, `demo_shared` & `gothic_rt` smoke pass | Full GL 3.3 Core + `TIME_ELAPSED` + `KHR_debug` | **0** (`GL_NO_ERROR`) | 0 leaks / 0 bad frees under Odin tracking allocator. |
| **Firefox** | Gecko + ANGLE / WebGL2 | Windows / Linux / macOS | *Pending* | Verify `timer_query` fallback (`false`), `float_fbo`, `float_blend`, PBO `Async_Readback` | *Pending* | Firefox withholds `EXT_disjoint_timer_query_webgl2` by default; `oregl` falls back to CPU profiling. |
| **Microsoft Edge** | Blink + ANGLE (D3D11) | Windows x64 | *Pending* | Verify 11/11 scenes + `Async_Readback` + `WEBGL_lose_context` | *Pending* | Shares Chromium ANGLE stack (`ReadbackBufferShadowTracker` fix applies directly). |
| **Safari** | WebKit + ANGLE (Metal) | macOS / iOS | *Pending* | Verify `EXT_color_buffer_half_float` (`.RGBA16F`), `EXT_float_blend`, `ASTC_4x4`, `Async_Readback` | *Pending* | Check `.RGBA16F` fallback on devices without `EXT_color_buffer_float`. |

---

## 2. Browser-Specific Bugs, Quirks & `oregl` Mitigations

### 2.1 Chromium / ANGLE: `ReadbackBufferShadowTracker` False-Positive Warning on `*_READ` PBOs

- **Affected Browsers:** Chromium / Chrome / Edge (Blink + ANGLE WebGL2).
- **Symptom:** Calling `gl.fenceSync` after `gl.readPixels` into a `PIXEL_PACK_BUFFER` created with `GL_STREAM_READ`, `GL_DYNAMIC_READ`, or `GL_STATIC_READ` logs on every frame:
  ```text
  performance warning: READ-usage buffer was written, then fenced, but written again before being read back. This discarded the shadow copy that was created to accelerate readback.
  ```
  After 256 warnings, Chromium prints:
  ```text
  WebGL: too many errors, no more errors will be reported to the console for this context.
  ```
  which suppresses subsequent genuine WebGL errors for the rest of the session.
- **Root Cause:** Chromium's `ReadbackBufferShadowTracker` schedules an internal GPU→shared-memory shadow copy on `gl.fenceSync()` for any `*_READ`-usage buffer. However, Chromium's `GetBufferSubDataCHROMIUM` readback path does not clear the tracker's shadow-copy state, so even a strictly alternating single-slot `readPixels → fenceSync → wait → getBufferSubData → readPixels` loop triggers the warning every frame (and wastes GPU→SHM copy work that is never consumed).
- **Controlled Chromium Verification (10-frame A/B on Chromium `156.0.8078.4` hardware ANGLE):**

  | PBO Usage + Read Target | Completed Reads | `gl.getError()` | Chrome Warnings |
  | --- | :---: | :---: | :---: |
  | `STREAM_READ` + `COPY_READ_BUFFER` (2 slots) | 5 | `0` | 6 |
  | `STREAM_READ` + `PIXEL_PACK_BUFFER` (2 slots) | 8 | `0` | 9 |
  | `STREAM_READ` + `PIXEL_PACK_BUFFER` (1 slot, strict alternate) | 5 | `0` | 5 |
  | `DYNAMIC_READ` + `PIXEL_PACK_BUFFER` (2 slots) | 5 | `0` | 6 |
  | `STREAM_READ` + orphan `bufferData` before `readPixels` | 6 | `0` | 0 |
  | **`STREAM_COPY` + `PIXEL_PACK_BUFFER` (2 slots)** | **9** | **`0`** | **0** |

- **`oregl` Mitigation:**
  - `async_readback_create` ([`oregl/gpgpu.odin`](../oregl/gpgpu.odin)) creates PBOs with `Buffer_Usage.Stream_Copy` when `ctx.limits.is_webgl2` is `true` (retaining optimal `Buffer_Usage.Stream_Read` on Desktop OpenGL 3.3 Core).
  - `buffer_read` ([`oregl/buffer.odin`](../oregl/buffer.odin)) reads `.Pixel_Pack` buffers via their native `GL_PIXEL_PACK_BUFFER` target instead of rebinding to `GL_COPY_READ_BUFFER`.

### 2.2 Firefox (Gecko): `EXT_disjoint_timer_query_webgl2` Privacy Gating

- **Affected Browsers:** Firefox (default fingerprinting protection).
- **Behavior:** Firefox withholds `EXT_disjoint_timer_query_webgl2` (`ctx.limits.timer_query == false`).
- **`oregl` Mitigation:** `oregl` probes `timer_query` at initialization and seamlessly records CPU command timings (`oregl.command_stats(ctx, cmd).cpu_time_ns`) without issuing WebGL timer query calls or emitting GL errors.

### 2.3 Safari / WebKit (macOS & iOS): Half-Float FBOs & Float Blending

- **Affected Browsers:** Safari / iOS WebKit and older mobile GPUs.
- **Behavior:** Some devices expose `EXT_color_buffer_half_float` without `EXT_color_buffer_float`, or omit `EXT_float_blend` (forbidding hardware blending on 32-bit float FBOs).
- **`oregl` Mitigation:** `oregl` probes and enables `EXT_color_buffer_half_float` (`ctx.limits.color_buffer_half_float`) and `EXT_float_blend` (`ctx.limits.float_blend`), allows `.RGBA16F` FBOs/renderbuffers when `color_buffer_half_float` is true, and validates blending against active FBO attachment formats.

---

## 3. Cross-Browser Verification Checklist

When testing a new browser or driver version against `oregl`:

1. Build and serve the 11-scene showcase:
   ```powershell
   .\build.ps1 serve -Demo showcase -Port 8080
   ```
2. Open `http://localhost:8080` with DevTools Console open (enable **Warnings** and **Errors**).
3. Verify boot log reports `self_test=true gl_err=0` and inspect `float_fbo`, `half_fbo`, `float_blend`, `aniso`.
4. Step through all 11 scenes and verify:
   - **Scene 0**: Toggle **Hot-Reload Shader (Live)** → shader updates with `glError=0`.
   - **Scene 3**: Occlusion query status updates without `query_begin` errors.
   - **Scene 4**: Switch to Mode 3 (`R32UI` Visibility Buffer) → clean integer `pass_begin` clear + render.
   - **Scenes 5 & 9**: Stay for 5+ seconds → `Async_Readback` values update continuously with **0** WebGL performance warnings or errors.
   - **Scene 10**: Click **Simulate Context Loss** → all resources recover and Scenes 3, 5, 9, 10 continue rendering with `glError=0`.
5. Record the browser version, GPU/ANGLE renderer, extension flags, and any new console warnings in Section 1 & Section 2 above.
