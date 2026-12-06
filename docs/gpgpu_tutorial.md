# GPGPU Compute Tutorial

WebGL2 and OpenGL 3.3 Core do not have compute shaders, so `oregl` provides seven first-class GPGPU primitives in [`oregl/gpgpu.odin`](../oregl/gpgpu.odin) covering gather, scatter, reduction, prefix sum, vertex-buffer transform feedback, and non-blocking readback portably across browser and desktop.

| Primitive | Use Case | GPU Mechanism |
| --- | --- | --- |
| `Ping_Pong` + `Compute_Pass` | 2D grid PDEs, fluid/cloth/reaction-diffusion, temporal buffers, MRT state | Fullscreen triangle (`gl_VertexID`) into double-buffered FBOs |
| `Ping_Pong_3D` | 3D voxel grids, volumetric smoke/fog, 2D texture-array layers | Layered FBO writes (`framebufferTextureLayer`) |
| `Reduction_Pyramid` | Global sum, min, max, average over 2D grids (incl. NPOT) | Hierarchical halving passes down to `1x1` |
| `TF_Ping_Pong` | Particle systems, boids, vertex physics, stream transforms (AOS or SOA) | Transform Feedback with `RASTERIZER_DISCARD` |
| `Async_Readback` | Non-blocking GPU → CPU readbacks without pipeline stalls | 2-slot `PIXEL_PACK_BUFFER` ring + `Fence_Sync` |
| `Scatter_Pass` | Histograms, particle-to-grid (P2G) splatting, Physarum trails, cell bounds | `GL_POINTS` scatter with ROP blending (`.Overwrite`/`.Add`/`.Min`/`.Max`) |
| `Prefix_Scan` | Parallel inclusive prefix sum, CDFs, Summed-Area Tables, stream compaction | Hillis-Steele recursive doubling ($\lceil\log_2 N\rceil$ passes) |

---

## 1. 2D Grid Compute (`Ping_Pong` + `Compute_Pass`)

`Compute_Pass` automatically supplies an attribute-less fullscreen-triangle vertex shader exposing `in vec2 v_uv;` (`[0, 1]` across the grid). You only write the fragment kernel:

```odin
STEP_FRAG :: `#version 300 es
precision highp float;
in vec2 v_uv;
out vec4 out_state;
uniform sampler2D u_state;
uniform vec2 u_texel;
uniform float u_dt;

void main() {
    vec4 c = texture(u_state, v_uv);
    vec4 lap = texture(u_state, v_uv + vec2(u_texel.x, 0.0))
             + texture(u_state, v_uv - vec2(u_texel.x, 0.0))
             + texture(u_state, v_uv + vec2(0.0, u_texel.y))
             + texture(u_state, v_uv - vec2(0.0, u_texel.y))
             - 4.0 * c;
    out_state = c + lap * (0.2 * u_dt);
}
`

// 1. Create double-buffered float grid:
pp, _ := oregl.ping_pong_create(ctx, oregl.Ping_Pong_Desc{
    width  = 256,
    height = 256,
    format = .RGBA32F,
    filter = .Nearest,
    wrap   = .Repeat,
})
defer oregl.ping_pong_destroy(ctx, &pp)

// Upload initial state slice:
_ = oregl.ping_pong_upload_slice(ctx, &pp, initial_grid[:])

// 2. Compile compute kernel:
pass, _ := oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
    frag = STEP_FRAG,
})
defer oregl.compute_pass_destroy(ctx, &pass)

// 3. Advance simulation (reads current texture as "u_state", writes back FBO, swaps automatically):
extra := [2]oregl.Uniform_Binding{
    {name = "u_texel", value = [2]f32{1.0 / 256.0, 1.0 / 256.0}},
    {name = "u_dt",    value = f32(0.016)},
}
_ = oregl.compute_pass_step(ctx, pass, &pp, "u_state", extra[:])

// 4. Present directly to the screen or sample the latest result in any render command:
latest_tex := oregl.ping_pong_read_texture(ctx, &pp)
_ = oregl.compute_pass_present(ctx, display_pass, {{name = "u_field", value = latest_tex}})
```

### Multi-Target (MRT) Grids

To update multiple fields per step (e.g., velocity + pressure, or accumulated color + history length), pass `formats` on `Ping_Pong_Desc` and use `compute_pass_step_mrt`:

```odin
fmts := [2]oregl.Texture_Format{.RGBA16F, .R16F}
pp, _ := oregl.ping_pong_create(ctx, oregl.Ping_Pong_Desc{
    width   = w,
    height  = h,
    formats = fmts[:],
    filter  = .Nearest,
    wrap    = .Clamp_To_Edge,
})

names := [2]string{"u_color_prev", "u_hist_prev"}
_ = oregl.compute_pass_step_mrt(ctx, pass, &pp, names[:], extra[:], sampler = nearest_sampler)

color_tex := oregl.ping_pong_read_texture(ctx, &pp, 0)
hist_tex  := oregl.ping_pong_read_texture(ctx, &pp, 1)
```

> **Tip**: Check `ctx.limits.color_buffer_float` before creating `.RGBA32F` / `.R32F` / `.RG32F` / `.R16F` / `.RG16F` / `.R11F_G11F_B10F` render targets on WebGL2; fall back to `.RGBA16F` when `ctx.limits.color_buffer_half_float` is true, or `.RGBA8` otherwise.

---

## 2. Volumetric & 2D-Array Compute (`Ping_Pong_3D`)

Update every slice `0 ..< depth` of a 3D or 2D-Array texture in one call (`Ping_Pong_3D_Desc.target` is a `Maybe(Texture_Target)` that defaults to `.Tex_3D` when omitted, and rejects targets other than `.Tex_3D`/`.Tex_2D_Array`). Your fragment shader receives `u_state` (`sampler3D` or `sampler2DArray`) and `uniform int u_layer`:

```odin
pp3d, _ := oregl.ping_pong_3d_create(ctx, oregl.Ping_Pong_3D_Desc{
    width  = 32,
    height = 32,
    depth  = 32,
    target = .Tex_3D,
    format = .RGBA16F,
    filter = .Linear,
    wrap   = .Clamp_To_Edge,
})
defer oregl.ping_pong_3d_destroy(ctx, &pp3d)

_ = oregl.compute_pass_step_3d(ctx, pass3d, &pp3d, "u_state", "u_layer", extra[:])
vol_tex := oregl.ping_pong_3d_read_texture(&pp3d)
```

---

## 3. Parallel GPU Reductions (`Reduction_Pyramid`)

Compute a global `Sum`, `Min`, `Max`, or `Avg` over any 2D texture (including non-power-of-two dimensions) down to a single `[4]f32`:

```odin
red, _ := oregl.reduction_create(ctx, 256, 256, op = .Sum, format = .RGBA32F)
defer oregl.reduction_destroy(ctx, &red)

total, ok := oregl.reduction_run(ctx, &red, oregl.ping_pong_read_texture(ctx, &pp))
```

`reduction_run` executes `ceil(log2(max(w, h)))` halving passes on the GPU and synchronously reads back the final `1x1` pixel. For zero-stall per-frame readbacks (especially on WebGL2), call `reduction_run_gpu(ctx, &red, tex)` and pipe the returned `1x1` `Framebuffer_Handle` (also accessible via `reduction_result_fbo(&red)`) into an `Async_Readback` ring, or sample `reduction_result_texture(ctx, &red)` directly in another shader pass. Note that for `op = .Avg`, `reduction_run_gpu` leaves the unnormalized sum in the `1x1` target — divide by `f32(width * height)` when consuming it directly.

---

## 4. Vertex-Buffer Compute with Transform Feedback (`TF_Ping_Pong`)

When your data is naturally a 1D array of structs or SOA attribute streams (particles, agents, spring-mass nodes), **Transform Feedback** runs a vertex shader with `RASTERIZER_DISCARD` enabled and streams outputs straight into a VBO that you can draw immediately with zero CPU involvement.

### Interleaved (AOS) Mode

```odin
Particle :: struct {
    pos: [2]f32,
    vel: [2]f32,
}

TF_VERT :: `#version 300 es
precision highp float;
layout(location = 0) in vec2 a_pos;
layout(location = 1) in vec2 a_vel;
out vec2 v_pos;
out vec2 v_vel;
uniform float u_dt;

void main() {
    vec2 vel = a_vel + vec2(0.0, -0.5) * u_dt;
    vec2 pos = a_pos + vel * u_dt;
    if (pos.y < -1.0) { pos.y = -1.0; vel.y = abs(vel.y) * 0.8; }
    v_pos = pos;
    v_vel = vel;
}
`

attrs := [2]oregl.Attribute_Desc{
    {location = 0, size = 2, type = .F32, stride = size_of(Particle), offset = offset_of(Particle, pos)},
    {location = 1, size = 2, type = .F32, stride = size_of(Particle), offset = offset_of(Particle, vel)},
}
varyings := [2]string{"v_pos", "v_vel"}

tf, _ := oregl.tf_ping_pong_create(ctx, oregl.TF_Ping_Pong_Desc{
    vert           = TF_VERT,
    varyings       = varyings[:],
    attributes     = attrs[:],
    element_count  = 1024,
    element_stride = size_of(Particle),
    initial_data   = slice.to_bytes(init_particles[:]),
    mode           = .Interleaved,
})
defer oregl.tf_ping_pong_destroy(ctx, &tf)

// Step simulation on GPU:
u := [1]oregl.Uniform_Binding{{name = "u_dt", value = f32(dt)}}
_ = oregl.tf_ping_pong_step(ctx, &tf, u[:])

// Render directly from the latest particle VBO or VAO (zero copies):
particle_vbo := oregl.tf_ping_pong_read_buffer(&tf)
particle_vao := oregl.tf_ping_pong_read_vao(&tf)

// Live shader hot-reload (preserves buffers/simulation state; pass vert = "" to re-expand updated #include files):
_ = oregl.tf_ping_pong_reload_shader(ctx, &tf, updated_tf_vert)
```

### Separate (SOA) Mode

Store each varying in its own buffer (ideal when rendering only needs positions, not velocities or extra simulation state) by setting `mode = .Separate` and passing `separate_strides` + `separate_initial_data`. Read individual buffers via `tf_ping_pong_read_buffer_at(&tf, slot)`.

`oregl` automatically unbinds all `TRANSFORM_FEEDBACK_BUFFER` bindings after every step so WebGL2 never rejects subsequent draws sampling the output buffer.

---

## 5. Non-Blocking GPU → CPU Readback (`Async_Readback`)

Calling `oregl.read_pixels` directly stalls the GPU pipeline until rendering finishes. For streaming readbacks (histograms, AI/physics queries, screenshots, GPGPU telemetry), use `Async_Readback`, which manages a 2-slot `PIXEL_PACK_BUFFER` ring paired with `Fence_Sync`:

```odin
// Init:
rb, _ := oregl.async_readback_create(ctx, 64, 64, .RGBA32F)
defer oregl.async_readback_destroy(ctx, &rb)

// Each frame:
// 1. Poll previous frame's readback without blocking:
if oregl.async_readback_poll(ctx, &rb, dst_bytes) {
    process_gpu_results(dst_bytes)
}

// 2. Kick off a new async PBO copy for the current frame (optional x, y sub-region offsets default to 0, 0):
_ = oregl.async_readback_begin(ctx, &rb, fbo, attachment = 0, x = 0, y = 0)
```

### Important WebGL2 Rules & Context-Loss Recovery
- Per the WebGL2 spec, fence syncs never signal within the **same JS event-loop turn**. Call `async_readback_begin` on frame `N` and collect the result via `async_readback_poll` on frame `N+1` or `N+2`. Both `read_pixels` and `Async_Readback` automatically handle WebGL2's restricted format/type readback rules and repack 1/2/3-channel, integer, and half-float formats transparently.
- **Automatic Context-Loss Recovery**: After `notify_context_lost` / `notify_context_restored`, any stale/aborted in-flight fences inside `Async_Readback` are automatically discarded on the next `async_readback_begin`, `async_readback_is_ready`, `async_readback_poll`, or `async_readback_read` call so the 2-slot ring never deadlocks.

For full implementation details, see [`docs/gpgpu_readback.md`](gpgpu_readback.md), and for live end-to-end examples of `Ping_Pong`, `reduction_run_gpu`, `Ping_Pong_3D`, `TF_Ping_Pong`, `Scatter_Pass`, and `Prefix_Scan` + stream compaction, see [`examples/showcase/scene_gpgpu.odin`](../examples/showcase/scene_gpgpu.odin) (Scenes 5–9).

---

## 6. Point Scatter & Emulated Float Atomics (`Scatter_Pass`)

`Compute_Pass` only supports **gather** (reading anywhere, writing only to `gl_FragCoord`). `Scatter_Pass` in [`oregl/gpgpu.odin`](../oregl/gpgpu.odin) is its exact dual: it draws `point_count` `GL_POINTS` primitives where your vertex shader computes the destination texel `(dst_x, dst_y)`, outputs its NDC center with `gl_PointSize = 1.0`, and lets the hardware ROP blending unit serialize colliding writes atomically:

- `.Overwrite` — blending disabled (collision-free scatter; also works on integer targets with a custom fragment shader).
- `.Add` — emulates `atomicAdd` (`GL_ONE, GL_ONE`, `GL_FUNC_ADD`).
- `.Min` / `.Max` — emulates `atomicMin` / `atomicMax` (`GL_MIN` / `GL_MAX`), with automatic format-aware clear sentinels (`±65504.0` for `R16F`/`RG16F`/`RGBA16F`, `±1e30` for `R32F`/`RG32F`/`RGBA32F`, `65024.0`/`0.0` for `R11F_G11F_B10F`, and `1.0`/`0.0` for UNORM).
- To skip writing an element, output `gl_Position = vec4(2.0, 2.0, 0.0, 1.0);` so the hardware clipper discards it before rasterization.

```odin
HIST_VERT :: `#version 300 es
precision highp float;
uniform sampler2D u_hdr_img;
uniform ivec2 u_img_size;
out vec4 v_value;
void main() {
    ivec2 p = ivec2(gl_VertexID % u_img_size.x, gl_VertexID / u_img_size.x);
    float lum = dot(texelFetch(u_hdr_img, p, 0).rgb, vec3(0.2126, 0.7152, 0.0722));
    float bin = clamp(floor(lum * 255.0), 0.0, 255.0);
    float ndc_x = ((bin + 0.5) / 256.0) * 2.0 - 1.0;
    gl_Position = vec4(ndc_x, 0.0, 0.0, 1.0);
    gl_PointSize = 1.0;
    v_value = vec4(1.0, 0.0, 0.0, 1.0);
}
`

sc, _ := oregl.scatter_pass_create(ctx, oregl.Scatter_Pass_Desc{
    vert = HIST_VERT,
    op   = .Add,
})
defer oregl.scatter_pass_destroy(ctx, &sc)

// Works with either gl_VertexID texture pulling OR a VAO (e.g., vao = oregl.tf_ping_pong_read_vao(&tf)):
_ = oregl.scatter_pass_dispatch(ctx, sc, hist_fbo, img_w * img_h, uniforms[:], clear_first = true)
```

> **Hardware note**: Blending into `.R32F`/`.RG32F`/`.RGBA32F` targets on WebGL 2 requires `ctx.limits.float_blend` (`EXT_float_blend`). Use `.RGBA16F` when `ctx.limits.float_blend == false`, and never enable `.Add`/`.Min`/`.Max` on integer FBO attachments (OpenGL/WebGL 2 forbid integer blending, and `oregl` rejects it explicitly).

---

## 7. Parallel Inclusive Prefix Sum (`Prefix_Scan`)

`Prefix_Scan` implements a Hillis-Steele recursive-doubling inclusive scan over any 2D floating-point texture (`width × height`, including non-power-of-two and `1×1`) in $\lceil\log_2(W \times H)\rceil$ passes:

```odin
scan, _ := oregl.prefix_scan_create(ctx, w, h, format = .R32F)
defer oregl.prefix_scan_destroy(ctx, &scan)

scanned_tex, ok := oregl.prefix_scan_run(ctx, &scan, input_tex)
// Exclusive scan at index i is simply: inclusive[i] - input[i]
// Total sum is stored at the bottom-right texel (w - 1, h - 1) of oregl.prefix_scan_result_fbo(&scan).
```

Use `.R32F` for single-channel counts/CDFs (exact integers up to $2^{24} = 16{,}777{,}216$ at 4× less bandwidth than `.RGBA32F`).

---

## 8. Recipe: GPU Stream Compaction (`Prefix_Scan` + `Scatter_Pass`)

Because real engines compact arbitrary layouts (multi-texture MRT particles, instance IDs, or active voxels), `oregl` composes stream compaction directly from `Prefix_Scan` + `Scatter_Pass` (`.Overwrite`) + a `1×1` `Async_Readback`:

1. Write `1.0` (keep) or `0.0` (discard) to a `W × H` `.R32F` predicate texture `pred_tex`.
2. Run `scanned_tex, _ := oregl.prefix_scan_run(ctx, &scan, pred_tex)`.
3. Run a `Scatter_Pass` (`.Overwrite`) with `W * H` points: discard when `pred < 0.5`, otherwise splat element `idx` (or just its compacted index `float(idx)`) to `dst_idx = int(round(scanned[idx])) - 1`.
4. Optionally kick off a non-blocking `1×1` `Async_Readback` at `(W - 1, H - 1)` of `oregl.prefix_scan_result_fbo(&scan)` to read `alive_count` on the next frame with zero stalls.

---

## 9. Recipe: Amortized GPU Bitonic Sort (and When to Sort on CPU)

A full Batcher bitonic merge sort over $N = 2^k$ items takes $\frac{k(k+1)}{2}$ compare-and-swap passes (`55` passes for `1,024`, `78` for `4,096`, `136` for `65,536`).

- **When CPU sorting wins:** If your keys are available on the CPU (e.g., translucent meshes or `< 16,384` billboard particles), sorting in Odin via `slice.sort_by_key` and streaming via `Transient_Buffer` takes `< 0.3 ms` and **1 upload**—typically much faster than 78–136 WebGL 2 FBO switches (see [`docs/render_queue.md`](render_queue.md)).
- **When GPU bitonic sort wins:** When keys live exclusively on the GPU (e.g., GPU-simulated particles or spatial-hash cells) and you **amortize** `4–8` compare-and-swap `Compute_Pass` steps per frame across a `Ping_Pong` `RGBA32F` texture storing `vec4(key, payload_xyz)`:
  - Maintain `(stage, step)` counters in Odin (`stage` doubles `2 .. N`, `step` halves `stage/2 .. 1`).
  - Each step computes `partner = idx ^ u_step`, `asc = ((idx & u_stage) == 0u)`, `keep_min = ((idx & u_step) == 0u) == asc`, and outputs `(keep_min ? a.x < b.x : a.x >= b.x) ? a : b`.
  - After a few frames of temporal coherence, particles remain nearly sorted at a fraction of a millisecond per frame.
