# Browser & Backend Compatibility Matrix

This document tracks tested browsers, WebGL2 / ANGLE / GPU backends, browser-specific quirks or driver bugs encountered with `oregl`, and how `oregl` mitigates them. Update the matrix below as additional browsers (Firefox, Safari, Edge, mobile) are verified.

For hard WebGL2 / OpenGL 3.3 Core / Odin SDK specification limits, see [`docs/platform_limits.md`](./platform_limits.md).

---

## 1. Tested Browser & Backend Matrix

| Browser / Runtime | Engine / Backend | OS | Showcase (11 Scenes) | Key WebGL2 Caps | WebGL Console Warnings | Date / Notes |
| --- | --- | --- | --- | --- | --- | --- |
| **Chromium `156.0.8078.4`** *(Playwright r1248)* | Blink + ANGLE (Hardware GPU) | Windows x64 | Verified (`default`, `showcase` incl. Scenes 5, 7, 10 partial-offset compressed `.Tex_2D_Array`, `render2d`, `render3d_rt`) | `float_fbo=true`, `half_fbo=true`, `float_blend=true`, `aniso=16.0` | **0** *(checked via CDP `Log.entryAdded`)* | Reproduced & verified fix for `ReadbackBufferShadowTracker` warning (`0` warnings on PBO readback & unpack). |
| **Chromium `156.0.8078.4`** *(Playwright r1248)* | Blink + ANGLE (SwiftShader) | Windows x64 | **11/11 Pass** + Hot-Reload + `R32UI` VisBuf + `WEBGL_lose_context` | `float_fbo=true`, `half_fbo=true`, `float_blend=true`, `aniso=16.0` | **0** WebGL errors / `0` PBO shadow warnings *(SwiftShader logs benign `GL Driver Message` for PBO unpack)* | Automated verification via headless CDP (`glError=0`, `0` exceptions). |
| **Native Desktop GL 3.3 Core** *(SDL3)* | `vendor:OpenGL` + `vendor:sdl3` | Windows x64 | `26/26` `tests` + `4/4` `tools/shdc` tests; all 5 native demos (`minimal`, `default`, `showcase`, `render3d_rt`, `render2d`) smoke pass | Full GL 3.3 Core + `TIME_ELAPSED` + `KHR_debug` | **0** (`GL_NO_ERROR`) | 0 leaks / 0 bad frees under Odin tracking allocator. |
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

### 2.4 Chrome & Firefox: `requestAnimationFrame` Timestamps, Mixed Refresh Rates & `preserveDrawingBuffer`

- **Affected Browsers:** Chrome / Edge / Firefox across 60 Hz, 120 Hz, and 144 Hz displays (and dual-GPU Windows laptops where browsers default to the integrated GPU under ANGLE D3D11).
- **Root Causes of Web Speed-Up / Slow-Down & FPS Drops:**
  1. **`odin.js` `exports.step` double-`requestAnimationFrame` trap**: `odin.runWasm(...)` automatically starts an internal `requestAnimationFrame` loop calling `exports.step(dt, odin_ctx)` whenever a WASM module exports `step` (and calls `exports._end()`, tearing down Odin's runtime, if `step` is omitted). Combining `odin.runWasm` + `@(export) step` with a manual JS `requestAnimationFrame` loop invokes simulation and rendering **twice per vsync** — running gameplay at **2.00× speed** and cutting GPU frame rate in half. Always export a non-`step` entrypoint (e.g., `frame_step`) and instantiate via `odin.setupDefaultImports` + `WebAssembly.instantiate` + `ex._start()` when driving `requestAnimationFrame` from JS.
  2. **Mixing `performance.now()` and `rAF(now)`**: Initializing `lastTime = performance.now()` before `requestAnimationFrame(frame)` can produce a negative or skewed frame-0 delta in Chrome/Firefox because `rAF`'s `now` is the vsync paint timestamp. Always initialize `lastTime = null`, compute `wallDt` strictly from `now - lastTime`, and reset `lastTime = null` on `visibilitychange` when hidden.
  3. **Over-tight `dt` clamp & HUD FPS distortion**: Clamping `dt` to `0.04–0.05s` (20–25 FPS) slows games into slow-motion whenever a frame exceeds 40–50 ms and makes FPS counters lie if they accumulate the clamped `dt`. Keep unclamped `wallDt` for FPS/ms telemetry and clamp simulation `simDt` to `0.10s` (10 FPS spiral-of-death cap) feeding a fixed 60 Hz accumulator.
  4. **Per-frame GPU/CPU passes**: Stepping fluid, Gray-Scott, or Euler physics once per rendered frame runs 2.4× faster on a 144 Hz Chrome tab than on a 60 Hz Firefox/native window. Step gameplay and iterative GPGPU passes on a fixed-timestep accumulator (`1/60s`).
  5. **`preserveDrawingBuffer: true` on ANGLE D3D11**: Forces extra backbuffer copies and compositor synchronization stalls; keep `preserve_drawing = false` unless post-frame `toDataURL()` outside `rAF` is explicitly required.
  6. **Dual-GPU Laptops & Nested Raymarch Loops under ANGLE D3D11**: Browsers frequently run WebGL2 on the integrated GPU (e.g. AMD Radeon iGPU) while native OpenGL runs on the discrete GPU (e.g. GTX 1660 Ti), amplifying heavy nested raymarching shaders (such as 16-ray bilinear-fix Radiance Cascades). `examples/render2d/shaders/rc_cascade.frag` exposes both modes via `u_rc_quality` (`rc_bilinear_fix`): **2-Level Fast (4-ray)** as the high-FPS default and **4-Level Bilinear (16-ray)** selectable at runtime (`Q` / Inspector dropdown / `--set rc_bilinear_fix=1`).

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
