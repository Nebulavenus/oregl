# Commands, State, Scopes & Framebuffers

In `oregl`, you never toggle global GL flags directly (`glEnable`, `glBlendFunc`, `glBindFramebuffer`). Instead, you declare desired state on **Commands** and **Scopes**, and `oregl` diffs against its tracked driver state to emit only minimal GL calls.

---

## 0. Mental Model: Generational Handles & Precedence Rules

### Generational Handles (`{id, gen}`)
Every GPU resource (`Buffer_Handle`, `Texture_Handle`, `Framebuffer_Handle`, `VAO_Handle`, `Command_Handle`, etc.) is a tiny 8-byte `{id, gen}` value safe to copy freely:
- Zero handle (`{id = 0}`) represents **null** (or the default window/canvas backbuffer for `Framebuffer_Handle{}`).
- Destroying a resource increments its pool slot's generation, so passing a stale or double-destroyed handle fails safely (`false` / no-op) instead of corrupting another object.

### Override Precedence Stack

When scopes, commands, and per-draw arguments are nested, bindings resolve strictly from lowest to highest priority:

```text
default_pipeline_state  <  outer scope  <  inner scope  <  Command_Desc  <  Draw_Args
```

Exact rules per category:
- **Pipeline State (`State_Overrides`)**: Every `Maybe(T)` field merges top-down; omitted (`nil`) fields inherit from the layer below. Changing `framebuffer` automatically resets `viewport` and `scissor` to `use_full_fb = true` unless explicitly overridden at the same level.
- **Uniforms & UBOs**: Applied in order `scoped` → `Command_Desc` → `Draw_Args` (last write wins).
- **Geometry (`vao`, `elements`, `attributes`, `count`, `primitive`, `offset`, `instances`)**:
  - `VAO`: `scoped_vao` → `Command_Desc.vao` → `Draw_Args.vao`.
  - `Elements`: `scoped_elements` → `VAO_Desc.elements` → `Command_Desc.elements` → `Draw_Args.elements`.
  - `count` & `primitive`: `Elements` intrinsic count/primitive → `VAO_Desc` → `scoped` → `Command_Desc` → `Draw_Args`.
  - `attributes`: Merged by location (`scoped_attribs` → `VAO`/command attributes → `Draw_Args.attributes`); whenever dynamic attributes are present, `oregl` binds them via `ctx.scratch_vao` with zero heap allocations.

---

## 1. Pipeline State & `State_Overrides`

Every field on `State_Overrides` is a `Maybe(T)`. Omitted (`nil`) fields inherit from the active scope (or `default_pipeline_state` at the root):

```odin
state := oregl.State_Overrides{
    framebuffer = my_fbo,
    depth       = oregl.depth_state(enable = true, mask = true, func = .Less),
    blend       = oregl.blend_alpha(),
    cull        = oregl.cull_state(enable = true, face = .Back),
    scissor     = oregl.scissor_state(0, 0, 320, 240),
    viewport    = oregl.viewport_state(0, 0, 320, 240),
    color_mask  = [4]bool{true, true, true, true},
}
```

### Safe State Builders

> **Warning — Avoid raw zero-initialized state structs**: Writing `depth = oregl.Depth_State{enable = true}` leaves `mask = false` and `range_far = 0.0` (flattening the depth range to `[0, 0]`), and writing `blend = oregl.Blend_State{enable = true}` leaves factors at `.One`/`.One`. Always use the builder helpers below so every subfield gets a valid default.

| Helper | Purpose |
| --- | --- |
| `depth_state(enable, mask, func, range_near, range_far)` | Depth test, depth write mask, compare func, depth range. |
| `blend_disabled()` / `blend_alpha()` / `blend_additive()` / `blend_premultiplied()` | Standard blending presets. |
| `cull_state(enable, face)` | Back/front face culling. |
| `scissor_state(x, y, w, h, enable)` | Scissor test + box. |
| `viewport_state(x, y, w, h)` / `viewport_full_fb()` | Explicit viewport or automatic full-framebuffer sizing. |
| `stencil_state(enable, cmp, ref, func_mask, write_mask, fail, zfail, zpass)` | Stencil test and ops. |
| `polygon_offset_state(enable, factor, units)` | Shadow-map / decal depth bias. |
| `sample_state(alpha_to_coverage, coverage_enable, coverage_value, coverage_invert)` | MSAA coverage options. |

**Auto-Viewport & Auto-Scissor on FBO Changes**: Whenever a command or scope changes `framebuffer` without explicitly setting `viewport` or `scissor`, `oregl` automatically sizes the viewport (and scissor box when enabled) to the target framebuffer's dimensions—matching `regl` semantics.

---

## 2. Composable Scopes (`scope_begin` / `scope_end`)

A scope command is just a regular `Command_Handle` created with only the shared state, UBOs, uniforms, or shaders you want to inherit across inner draws:

```odin
gbuf_scope, _ := oregl.command_create(ctx, oregl.Command_Desc{
    ubos  = {{block_name = "CameraBlock", buffer = cam_ubo}},
    state = oregl.State_Overrides{
        framebuffer = gbuf_fbo,
        depth       = oregl.depth_state(enable = true, mask = true, func = .Less),
        cull        = oregl.cull_state(enable = true, face = .Back),
        blend       = oregl.blend_disabled(),
    },
    profile = true,
})

// Execute a pass inside the scope:
if oregl.scope_begin(ctx, gbuf_scope) {
    defer oregl.scope_end(ctx)

    oregl.clear(ctx, oregl.Clear_Options{
        color = [4]f32{0, 0, 0, 0},
        depth = f32(1.0),
    })

    _ = oregl.draw(ctx, box_cmd, {instances = i32(box_count)})
    _ = oregl.draw(ctx, sphere_cmd, {instances = i32(sph_count)})
    _ = oregl.draw(ctx, cloth_cmd)
}
```

### Scope Capabilities
- **Zero-allocation stack**: Scopes push onto a fixed-depth stack inside `Context` and restore previous state, shaders, uniforms, UBOs, and attributes cleanly on `scope_end`.
- **Single-stage shader composition**: A parent scope can supply only `frag` (e.g., a shared G-Buffer material shader) while child commands supply only `vert` (e.g., static mesh vs. skinned mesh vs. cloth), or vice versa—`oregl` compiles/caches the combined program automatically.
- **`draw_scoped(ctx, args)` / `draw_scoped_u(ctx, ..Uniform_Binding)`**: Issues a draw directly using the currently active scoped program, state, and bindings without needing a child command handle.
- **`draw_u(ctx, handle, ..Uniform_Binding)`**: Concise variadic-uniform draw for single draws without constructing a `Draw_Args` struct or counting array elements.
- **`scope_call(ctx, handle, args, user_data, body)`**: Callback-style alternative to `scope_begin`/`scope_end`.

---

## 3. High-Throughput Drawing

### `draw_batch`: Invariant-Hoisted Multi-Draw

When rendering many objects with the same command (same shader, VAO, and base state) but different per-object uniforms or offsets, use `draw_batch` instead of calling `draw` in a loop:

```odin
items := make([]oregl.Draw_Args, len(objects), context.temp_allocator)
for obj, i in objects {
    items[i] = oregl.Draw_Args{
        uniforms = obj.uniforms[:],
    }
}
_ = oregl.draw_batch(ctx, mesh_cmd, items)
```

`draw_batch` binds the program, base pipeline state, VAO, static uniforms, and static UBOs **once** before the loop and only applies per-item deltas (and restores overridden state/uniforms/UBOs cleanly between items). For `N` identical draws, `draw_batch_count(ctx, cmd, N)` is also available.

### Sorting on Top of `oregl`: Frame-Local Render Queue Pattern

Because `oregl` is intentionally a **stateless, declarative immediate API** (not a retained scene graph), a common question is: *"How do I sort opaque meshes by shader/material/front-to-back depth, or sort transparent objects back-to-front?"*

Because `oregl` handles (`Command_Handle`, `VAO_Handle`, `Texture_Handle`) are plain 8-byte value structs, you can add a tiny ~35-line render queue in your game layer using `context.temp_allocator`—getting full sorting and automatic `draw_batch` coalescing while keeping `oregl` lean and easy to reason about:

```odin
import "core:slice"

Render_Item :: struct {
    sort_key: u64,
    cmd:      oregl.Command_Handle,
    args:     oregl.Draw_Args,
}

make_sort_key :: proc(transparent: bool, cmd: oregl.Command_Handle, mat_id: u16, depth_u16: u16) -> u64 {
    if transparent {
        // Transparent: bucket 1, sorted strictly back-to-front (descending depth)
        return (u64(1) << 63) | (u64(0xFFFF - depth_u16) << 47) | (u64(cmd.id & 0xFFFF) << 16) | u64(mat_id)
    }
    // Opaque: bucket 0, sorted by (cmd, material, front-to-back depth) to minimize state changes & overdraw
    return (u64(cmd.id & 0xFFFF) << 32) | (u64(mat_id) << 16) | u64(depth_u16)
}

flush_render_queue :: proc(ctx: ^oregl.Context, queue: []Render_Item) {
    if len(queue) == 0 { return }
    slice.sort_by_key(queue, proc(it: Render_Item) -> u64 { return it.sort_key })

    // Coalesce consecutive items sharing the same Command_Handle into draw_batch:
    batch := make([]oregl.Draw_Args, len(queue), context.temp_allocator)
    i := 0
    for i < len(queue) {
        cmd := queue[i].cmd
        start := i
        for i < len(queue) && queue[i].cmd == cmd {
            batch[i] = queue[i].args
            i += 1
        }
        if i - start == 1 {
            _ = oregl.draw(ctx, cmd, batch[start])
        } else {
            _ = oregl.draw_batch(ctx, cmd, batch[start:i])
        }
    }
}
```

During gameplay traversal, push `Render_Item`s into a `[dynamic]Render_Item` backed by `context.temp_allocator` (along with any per-draw `Uniform_Binding` slices), call `flush_render_queue(ctx, queue[:])`, and call `free_all(context.temp_allocator)` at the end of the frame. For a full multi-pass guide (64-bit bit layouts, `temp_allocator` slice-lifetime safety, combining with `oregl` scopes, and auto-instancing via `Transient_Buffer`), see [`docs/render_queue.md`](render_queue.md).

### Hardware Instancing, Matrix Attributes & Struct Layouts

Set `divisor = 1` on per-instance `Attribute_Desc` entries, and pass `instances` on `Command_Desc` or `Draw_Args`. For `mat2`/`mat3`/`mat4` vertex attributes, set `matrix_cols = 2..4` to automatically expand consecutive locations, or derive the full interleaved layout automatically from an Odin struct with `attributes_from_struct`:

```odin
inst_attrs, _ := oregl.attributes_from_struct(Instance_Data, inst_vbo, start_location = 3, divisor = 1)
```

### `Transient_Buffer`: Per-Frame Streaming Ring

Avoid reallocating or stalling buffers for dynamic particles, UI quads, or debug lines:

```odin
// Init:
ring, _ := oregl.transient_buffer_create(ctx, 64 * 1024, .Array)
defer oregl.transient_destroy(ctx, &ring)

// Each frame:
oregl.transient_reset(ctx, &ring)

if buf, off, ok := oregl.transient_alloc_slice(ctx, &ring, particles[:count], align = 16); ok {
    attrs := [2]oregl.Attribute_Desc{
        {location = 0, buffer = quad_vbo, size = 2, type = .F32, stride = size_of([2]f32)},
        {location = 1, buffer = buf, size = 4, type = .F32, stride = size_of(Particle), offset = off, divisor = 1},
    }
    _ = oregl.draw(ctx, particle_cmd, {attributes = attrs[:], instances = i32(count)})
}
```

Dynamic `Draw_Args.attributes` are bound via `ctx.scratch_vao` with an enabled-attribute bitmask—zero temporary VAO allocations per frame.

For dynamic per-pass or per-draw UBO streaming, create a `.Uniform` `Transient_Buffer` and allocate with `transient_alloc_ubo` (or `transient_alloc_ubo_bytes`), which automatically aligns offsets to `ctx.limits.uniform_buffer_offset_alignment` and returns a ready-to-bind `UBO_Binding`:

```odin
ubo_ring, _ := oregl.transient_buffer_create(ctx, 32 * 1024, .Uniform)
defer oregl.transient_destroy(ctx, &ubo_ring)

oregl.transient_reset(ctx, &ubo_ring)
if mat_ubo, ok := oregl.transient_alloc_ubo(ctx, &ubo_ring, "MaterialUBO", &mat_data); ok {
    ubos := [1]oregl.UBO_Binding{mat_ubo}
    _ = oregl.draw(ctx, mesh_cmd, {ubos = ubos[:]})
}
```

### Scoped Render Passes (`pass_begin` / `pass_end`)

Bundle target FBO binding, viewport/scissor setup, pass-level `state` overrides and `ubos`, uniform or per-attachment MRT float clears (`clear_color`, `clear_colors`), typed integer clears (`clear_color_i32`, `clear_color_u32`), `clear_depth`/`clear_stencil`, MSAA color/depth resolve (`resolve_fbo`, `resolve_attachment`, `resolve_depth`), mobile TBDR attachment invalidation (`invalidate_color`/`invalidate_depth`/`invalidate_stencil`), scope-balance checks, and GPU debug markers (`debug_label`) into one declarative scope:

```odin
if oregl.pass_begin(ctx, oregl.Pass_Desc{
    framebuffer      = msaa_fbo,
    ubos             = {{block_name = "CameraBlock", buffer = cam_ubo}},
    clear_color      = [4]f32{0.04, 0.05, 0.08, 1.0},
    clear_depth      = 1.0,
    resolve_fbo      = resolve_fbo,
    resolve_depth    = true,
    invalidate_depth = true,
    debug_label      = "MainScenePass",
}) {
    defer oregl.pass_end(ctx)
    _ = oregl.draw(ctx, scene_cmd)
}
```

For purely integer FBOs (such as an `.R32UI` visibility buffer), pass `clear_color_u32` or `clear_color_i32` (float `clear_color` alone is rejected on purely integer FBOs). On mixed float+integer MRT FBOs, float `clear_color` or `clear_colors` clears only the float attachments while leaving integer attachments untouched unless `clear_color_i32`/`clear_color_u32` is also specified.

### Live Shader Hot-Reload (`command_reload_shader`)

Atomically recompile a command's shaders (including single-stage scope commands) without destroying the `Command_Handle` or losing state on compile/link errors:

```odin
_ = oregl.command_reload_shader(ctx, mesh_cmd, vert = new_vert, frag = new_frag)
// Or after updating a virtual #include via shader_register_include:
reloaded, failed := oregl.shader_reload_all_using_includes(ctx)
```

---

## 4. Framebuffers: MRT, Shared Depth, MSAA & Cubemaps

### Mixed-Format MRT G-Buffer + Shared Depth Forward Pass

```odin
gbuf_fmts := [4]oregl.Texture_Format{.RGBA32F, .RGBA16F, .RGBA16F, .RGBA16F}
gbuf_fbo, _ := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
    width         = w,
    height        = h,
    color_formats = gbuf_fmts[:],
    color_filter  = .Nearest,
    color_wrap    = .Clamp_To_Edge,
    depth         = true,
    depth_format  = .Depth24,
})

// Reuse the G-Buffer's depth renderbuffer for a forward VFX pass:
shared_depth := oregl.framebuffer_depth_renderbuffer(ctx, gbuf_fbo)
vfx_fbo, _ := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
    width            = w,
    height           = h,
    color_format     = .RGBA16F,
    depth_attachment = {renderbuffer = shared_depth},
})
```

### MSAA Resolve & Blitting

Create an MSAA framebuffer (`samples = 4`) and resolve it into a texture-backed FBO or default backbuffer (`Framebuffer_Handle{}`) with `blit_framebuffer`:

```odin
msaa_fbo, _ := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
    width        = w,
    height       = h,
    color_format = .RGBA8,
    depth        = true,
    samples      = 4,
})

_ = oregl.blit_framebuffer(ctx, oregl.Blit_Options{
    src_fbo = msaa_fbo,
    dst_fbo = oregl.Framebuffer_Handle{},
    color   = true,
    filter  = .Linear,
})
```

### Cubemap Framebuffers (`Framebuffer_Cube`)

Render dynamic reflections or omnidirectional shadow maps into all 6 faces with a shared depth renderbuffer, then pass the `Framebuffer_Cube_Handle` (or `framebuffer_cube_color_texture`) as a `samplerCube` uniform:

```odin
cube_fbo, _ := oregl.framebuffer_cube_create(ctx, oregl.Framebuffer_Cube_Desc{
    radius       = 256,
    color_format = .RGBA16F,
    depth        = true,
})
for face in 0 ..< 6 {
    face_fb := oregl.framebuffer_cube_face(ctx, cube_fbo, face)
    // draw scene with state.framebuffer = face_fb
}
```

### Validation, Feedback-Loop Detection & Debug Markers

`oregl` validates resource lifetimes, link-time uniform/UBO types and sizes, integer/float clear compatibility, and FBO feedback loops (detecting when a texture bound as a uniform is simultaneously attached to the active draw framebuffer) in **both debug and release builds** unless `Validation_Mode.Off` is selected:
- `Validation_Mode.Default` resolves to `.Assert` in `-debug` (`ODIN_DEBUG`) builds and `.Strict` in release builds.
- Change modes at runtime via `oregl.set_validation_mode(ctx, .Strict)`, capture structured diagnostics via `oregl.set_debug_callback(ctx, cb, user_data)`, and annotate GPU captures (RenderDoc / Spector.js) with `oregl.push_debug_group(ctx, "PassName")` / `oregl.pop_debug_group(ctx)` (or `Pass_Desc.debug_label`).

---

## 5. GPU & CPU Profiling

Enable profiling globally via `Init_Options{profile = true}` (or `oregl.set_profiling(ctx, true)`), and optionally opt commands in or out via `Command_Desc.profile: Maybe(bool)` (`nil` inherits global setting, `true` opts in, `false` opts out):

```odin
// Each frame:
_ = oregl.poll_timers(ctx)
stats := oregl.command_stats(ctx, my_cmd)
if stats.last_gpu_time_ns > 0 {
    last_gpu_ms := f64(stats.last_gpu_time_ns) / 1e6
    avg_gpu_ms  := f64(stats.gpu_time_ns) / f64(stats.gpu_samples) / 1e6
    last_cpu_ms := f64(stats.last_cpu_time_ns) / 1e6
}
```

- Uses `GL_TIME_ELAPSED` via `glGetQueryObjectui64v` on Desktop OpenGL 3.3 Core and `EXT_disjoint_timer_query_webgl2` on WebGL2 (automatically discarding disjoint frames).
- If a browser disables timer queries for privacy (e.g., Firefox), `ctx.limits.timer_query` is `false` and `oregl` silently records CPU timings with zero GL errors.

---

## 6. Headless Unit Testing (`Backend_Kind.Mock`)

Test your renderer's state transitions, resource lifetimes, command compilation, and leak freedom without opening a window or GPU context:

```odin
ctx, ok := oregl.init(oregl.Init_Options{
    backend = .Mock,
    width   = 640,
    height  = 480,
})
defer oregl.destroy(ctx)
```

Combine with Odin's `mem.Tracking_Allocator` (as in [`tests/oregl_unit_test.odin`](../tests/oregl_unit_test.odin)) to assert zero memory leaks and exact draw/state-change counts in milliseconds.
