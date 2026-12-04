# GPGPU Compute Tutorial

WebGL2 and OpenGL 3.3 Core do not have compute shaders, so `oregl` provides five first-class GPGPU primitives in [`oregl/gpgpu.odin`](../oregl/gpgpu.odin) that cover nearly every GPU simulation and data-parallel workload portably across browser and desktop.

| Primitive | Use Case | GPU Mechanism |
| --- | --- | --- |
| `Ping_Pong` + `Compute_Pass` | 2D grid PDEs, fluid/cloth/reaction-diffusion, temporal buffers, MRT state | Fullscreen triangle (`gl_VertexID`) into double-buffered FBOs |
| `Ping_Pong_3D` | 3D voxel grids, volumetric smoke/fog, 2D texture-array layers | Layered FBO writes (`framebufferTextureLayer`) |
| `Reduction_Pyramid` | Global sum, min, max, average over 2D grids (incl. NPOT) | Hierarchical halving passes down to `1x1` |
| `TF_Ping_Pong` | Particle systems, boids, vertex physics, stream transforms (AOS or SOA) | Transform Feedback with `RASTERIZER_DISCARD` |
| `Async_Readback` | Non-blocking GPU → CPU readbacks without pipeline stalls | 2-slot `PIXEL_PACK_BUFFER` ring + `Fence_Sync` |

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

// 4. Sample the latest result in any render command:
latest_tex := oregl.ping_pong_read_texture(ctx, &pp)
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
_ = oregl.compute_pass_step_mrt(ctx, pass, &pp, names[:], extra[:])

color_tex := oregl.ping_pong_read_texture(ctx, &pp, 0)
hist_tex  := oregl.ping_pong_read_texture(ctx, &pp, 1)
```

> **Tip**: Check `ctx.limits.color_buffer_float` before creating `.RGBA32F` render targets on WebGL2; fall back to `.RGBA16F` or `.RGBA8` on devices lacking `EXT_color_buffer_float`.

---

## 2. Volumetric & 2D-Array Compute (`Ping_Pong_3D`)

Update every slice `0 ..< depth` of a 3D or 2D-Array texture in one call. Your fragment shader receives `u_state` (`sampler3D` or `sampler2DArray`) and `uniform int u_layer`:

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

`reduction_run` executes `ceil(log2(max(w, h)))` halving passes on the GPU and reads back only the final `1x1` pixel.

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

// Render directly from the latest particle VBO (zero copies):
particle_vbo := oregl.tf_ping_pong_read_buffer(&tf)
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

// 2. Kick off a new async PBO copy for the current frame:
_ = oregl.async_readback_begin(ctx, &rb, fbo, attachment = 0)
```

### Important WebGL2 Rule
Per the WebGL2 spec, fence syncs never signal within the **same JS event-loop turn**. Call `async_readback_begin` on frame `N` and collect the result via `async_readback_poll` on frame `N+1` or `N+2`. Both `read_pixels` and `Async_Readback` automatically handle WebGL2's restricted format/type readback rules and repack 1/2/3-channel and half-float formats transparently.

For full implementation details, see [`docs/gpgpu_readback.md`](gpgpu_readback.md).
