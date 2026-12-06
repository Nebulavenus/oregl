# Troubleshooting & "Why Is My Screen Black?" FAQ

A quick diagnostic checklist for the most common rendering issues in `oregl`.

---

## Step 0: Always Check Diagnostics First

1. **Configure strict validation & debug hooks**: By default (`Validation_Mode.Default`), `oregl` asserts immediately on API misuse in `-debug` builds (`ODIN_DEBUG`, where Desktop `KHR_debug` output is also auto-enabled when `validation != .Off`) and returns `false` + `ctx.last_error` in release builds (`.Strict`). Attach a `Debug_Callback` or enable `warn_missing_uniforms` / `check_gl_errors` in `Init_Options`:
   ```odin
   ctx, ok := oregl.init(oregl.Init_Options{
       validation            = .Default, // .Assert in -debug, .Strict in release
       warn_missing_uniforms = true,     // warn once per (program, name) on unused uniforms
       check_gl_errors       = true,     // drain GL error queue each begin_frame
       gl_debug_output       = true,     // force Desktop GL KHR_debug callback in release builds too
   })
   ```
2. **Inspect `ctx.last_error` and `oregl.check_gl_errors(ctx, "pass")`**: Every `*_create`, `*_update`, `draw`, `draw_batch`, `scope_begin`, `pass_begin`, `command_reload_shader`, and `tf_ping_pong_reload_shader` returns `bool`. `check_gl_errors` drains the full GL error queue and formats human-readable names via `gl_error_string`.
3. **Use GPU debug markers**: Wrap passes in `oregl.pass_begin(ctx, oregl.Pass_Desc{..., debug_label = "ShadowPass"})` / `oregl.pass_end(ctx)` or `oregl.push_debug_group(ctx, "ShadowPass")` / `oregl.pop_debug_group(ctx)` so RenderDoc, Nsight, and apitrace label draw calls clearly on Desktop OpenGL.

---

## Top 8 Reasons a Screen Is Black

### 1. Zero-Initialized State Structs (`Depth_State`, `Blend_State`, `Stencil_State`)
**Symptom**: Everything vanishes or blends to pure white/black after overriding `state.depth` or `state.blend`.
- **Cause**: Writing `depth = oregl.Depth_State{enable = true}` leaves `mask = false` and `range_far = 0.0` (flattening the entire depth range to `[0, 0]`). Writing `blend = oregl.Blend_State{enable = true}` leaves blend factors at `.One`/`.One`.
- **Fix**: Always use the safe builders: `oregl.depth_state(...)`, `oregl.blend_alpha()`, `oregl.blend_additive()`, `oregl.blend_disabled()`, `oregl.cull_state(...)`, `oregl.stencil_state(...)`, `oregl.scissor_state(...)`.

### 2. Fullscreen / 2D Pass Rejected by Default Depth Test
**Symptom**: A 2D quad or fullscreen post-process triangle renders nothing over a 3D pass.
- **Cause**: `default_pipeline_state` has `depth.enable = true, func = .Less`. Drawing a fullscreen triangle at `z = 0.0` fails against a depth buffer that already holds closer geometry (or wasn't cleared).
- **Fix**: Explicitly set `depth = oregl.depth_state(enable = false, mask = false)` and `cull = oregl.cull_state(enable = false)` on 2D and fullscreen commands.

### 3. Mipmap Incompleteness
**Symptom**: A textured mesh renders solid black (`(0, 0, 0, 1)`).
- **Cause**: Setting `min_filter = .Linear_Mipmap_Linear` (or any `*_Mipmap_*` filter) without generating mipmaps (`mipmap = true` in `Texture_Desc` or calling `oregl.texture_generate_mipmaps(ctx, tex)`).
- **Fix**: Either set `mipmap = true` on `Texture_Desc`, call `texture_generate_mipmaps`, or use `.Linear` / `.Nearest` for `min_filter`.

### 4. Backface Culling & Triangle Winding
**Symptom**: Your mesh is invisible from the front (or appears inside-out).
- **Cause**: `default_pipeline_state` sets `front_face = .CCW`. Enabling `cull = oregl.cull_state(enable = true, face = .Back)` discards clockwise triangles.
- **Fix**: Ensure front faces use counter-clockwise winding, set `front_face = .CW`, or disable culling while debugging (`cull = oregl.cull_state(enable = false)`).

### 5. `std140` UBO Alignment Mismatches
**Symptom**: Camera matrices, colors, or light arrays look scrambled or zeroed when passed via UBO.
- **Cause**: In GLSL `std140`, `vec3` is aligned to **16 bytes** (just like `vec4`), and array elements are padded to 16-byte boundaries. Odin's `[3]f32` is only 12 bytes!
- **Fix**: Always pad `vec3` UBO fields to `[4]f32` in Odin structs (putting a scalar like `roughness` or `0.0` in `.w`) and keep UBO struct sizes a multiple of 16 bytes.

### 6. Sampling Integer Textures with `sampler2D` or `.Linear`
**Symptom**: Integer data textures (`.RGBA32UI`, `.R32UI`, `.RGBA8UI`, `.RGBA16UI`) sample as `0` or raise `GL_INVALID_OPERATION`.
- **Cause**: Integer textures cannot use `sampler2D` or `texture()` with linear filtering.
- **Fix**: Declare `usampler2D` / `usampler3D` (or `isampler*` for signed formats), sample with `texelFetch(...)`, and keep `.Nearest` filtering (passing `.Linear` or mipmap filters on integer textures is rejected by validation). On WebGL2 with an explicit `#version 300 es` header, include `precision highp usampler2D;` (or `usampler3D;`). When clearing integer FBOs, use `Pass_Desc.clear_color_u32` / `clear_color_i32` (or `clear_color_attachment_u32` / `_i32`) — float `clear` / `Pass_Desc.clear_color` alone is rejected on integer attachments.

### 7. HiDPI / Retina Quarter-Screen Rendering
**Symptom**: The scene renders into only the bottom-left corner of the window or canvas.
- **Cause**: Passing logical window points instead of physical pixels to `oregl.init` / `oregl.resize`.
- **Fix**:
  - **Desktop (SDL3)**: Always query `sdl.GetWindowSizeInPixels(win, &w, &h)` and handle `.WINDOW_PIXEL_SIZE_CHANGED`.
  - **WebGL2**: Size the canvas backing store by `Math.floor(window.innerWidth * dpr)` and pass `canvas.width, canvas.height` to `oregl.resize`.

### 8. Feedback Loop (Sampling the Active FBO Attachment)
**Symptom**: Flickering, black output, or driver warnings when doing temporal accumulation or ping-pong passes.
- **Cause**: Reading a texture in a shader while writing to the same texture attached to `state.framebuffer`.
- **Fix**: Use two alternating targets (`oregl.Ping_Pong` / `oregl.Ping_Pong_3D`) and call `ping_pong_swap` after each pass. Run with `-debug` so `oregl` flags feedback loops immediately in `ctx.last_error`.

---

## Common WebGL2 / WASM Gotchas

| Symptom | Cause & Fix |
| --- | --- |
| Browser refuses to load `.wasm` | Never open `index.html` over `file://`. Serve locally via `python -m http.server 8080` or `.\build.ps1 serve`. |
| Float FBO creation fails on mobile/old GPU | Probe `ctx.limits.color_buffer_float` for `.R32F`/`.RG32F`/`.RGBA32F`/`.R16F`/`.RG16F`/`.R11F_G11F_B10F`; fall back to `.RGBA16F` only if `ctx.limits.color_buffer_half_float` is true, else `.RGBA8`. |
| Blending into 32-bit float FBO rejected on WebGL2 | WebGL2 requires `EXT_float_blend` for `.R32F`/`.RG32F`/`.RGBA32F` blending. Check `ctx.limits.float_blend` or use `.RGBA16F`. (Hardware blending on integer FBOs is always forbidden.) |
| Compressed texture creation fails (`BC1`/`BC3`/`ETC2`/`ASTC`) | Probe `ctx.limits.compressed_texture_s3tc`, `compressed_texture_etc`, or `compressed_texture_astc` before uploading compressed mip data. |
| Occlusion `query_begin` fails on subsequent frames | Guard reads with `oregl.query_is_pending(ctx, q) && oregl.query_result_available(ctx, q)`, and only start a new query when `!oregl.query_is_pending(ctx, q)`. |
| `Async_Readback`, `Fence_Sync`, or `Query_Handle` never ready in same frame | WebGL2 forbids same-turn signaling for security. Poll on subsequent `requestAnimationFrame` frames (see [`docs/platform_limits.md`](platform_limits.md)). |
| `WebGL warning: Tex image ... is incurring lazy initialization` | Pass initial pixel data (`data = slice.to_bytes(...)`) into `oregl.texture_create` (or clear the FBO) before first sampling the texture. |
| GPU timer shows `0 ms` in Firefox | Firefox withholds `EXT_disjoint_timer_query_webgl2` by default for anti-fingerprinting (`ctx.limits.timer_query == false`). Fall back to CPU timings (`oregl.command_stats(ctx, cmd).cpu_time_ns`). |
