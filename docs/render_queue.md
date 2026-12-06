# Building a Sorted Render Queue on Top of `oregl`

`oregl` is intentionally a **stateless, declarative immediate API**—not a retained scene graph. You own your entities, transforms, visibility culling, and pass structure; `oregl` owns safe GPU resource handles, state diffing, and command execution.

When a game needs **opaque front-to-back sorting** (to minimize shader switches and maximize Early-Z rejection) or **transparent back-to-front sorting** (for correct alpha blending), you do **not** need a heavy retained scene graph. Because `oregl` handles (`Command_Handle`, `VAO_Handle`, `Texture_Handle`, `Buffer_Handle`) are plain 8-byte value structs, a ~70-line frame-local **Render Queue** backed by `context.temp_allocator` gives you the best of both worlds.

---

## 1. Immediate API vs. Retained Scene Graph vs. Immediate + Thin Queue

| Approach | Pros | Cons |
| --- | --- | --- |
| **Pure Immediate (`oregl.draw` during traversal)** | Zero boilerplate, trivial data flow, easy to debug. | Draw order is coupled to gameplay traversal; transparent objects can blend out of order; frequent shader/material ping-ponging. |
| **Retained Scene Graph (inside graphics lib)** | Automatic sorting and culling. | Hidden shadow copies of every game object, lifecycle sync bugs, awkward for procedural/ECS/GPGPU workloads. |
| **Immediate `oregl` + Frame-Local Render Queue** | Zero retained state to sync, custom sort keys per game, automatic `draw_batch` / instancing coalescing, freed in O(1) via `free_all(context.temp_allocator)`. | ~70 lines of straightforward code in your game layer. |

---

## 2. Designing a 64-Bit Sort Key

Pack pass, translucency, pipeline/material identity, and quantized depth into a single `u64` so sorting the entire frame is one cache-friendly `slice.sort_by_key` call:

### Recommended Bit Layout

```text
Opaque Pass (Pass 0..2 — minimize state switches, maximize Early-Z):
┌──────────┬───────────────┬──────────────────┬────────────────────────┬──────────┐
│ Pass (4) │ Cmd ID (16)   │ Material ID (16) │ Depth Front→Back (16)  │ Sub (12) │
│ bits 60..63  bits 44..59 │ bits 28..43      │ bits 12..27            │ bits 0..11
└──────────┴───────────────┴──────────────────┴────────────────────────┴──────────┘

Transparent Pass (Pass 3 — strict back-to-front painter's order):
┌──────────┬───────────────────────────┬───────────────┬──────────────────┬───────┐
│ Pass (4) │ Depth Back→Front (24)     │ Cmd ID (16)   │ Material ID (16) │ Sub(4)│
│ bits 60..63  bits 36..59             │ bits 20..35   │ bits 4..19       │ 0..3  │
└──────────┴───────────────────────────┴───────────────┴──────────────────┴───────┘
```

Why the two layouts differ:
- **Opaque (`depth` after `cmd` & `material`)**: Minimizing shader program and texture/UBO switches is usually more valuable than strict per-object depth ordering; sorting front-to-back within each material group still captures most Early-Z savings. (If your fragment shader is extremely heavy—e.g., ray marching or multi-bounce PBR—swap `Depth` ahead of `Material ID` to prioritize Early-Z first.)
- **Transparent (`depth` first, inverted `max - d`)**: Alpha blending is order-dependent (`src * a + dst * (1 - a)`), so **strict back-to-front depth** must take priority over state grouping.

---

## 3. Complete Frame-Local `Render_Queue` Implementation

> **Important Lifetime Rule**: `oregl.Draw_Args` holds slices (`uniforms: []Uniform_Binding`, `ubos: []UBO_Binding`, `attributes: []Attribute_Desc`). Never store a slice pointing to a stack variable inside a loop that will be overwritten before `queue_flush` runs! Cloning those slices onto `context.temp_allocator` inside `queue_push` is a fast bump-pointer copy and guarantees safe lifetimes until `free_all(context.temp_allocator)` at the end of the frame.

```odin
package render

import "core:math"
import "core:slice"
import "oregl"

Render_Pass :: enum u8 {
    Shadow      = 0,
    Opaque      = 1,
    Alpha_Test  = 2,
    Transparent = 3,
    Overlay_UI  = 4,
}

Render_Item :: struct {
    sort_key: u64,
    pass:     Render_Pass,
    cmd:      oregl.Command_Handle,
    args:     oregl.Draw_Args,
}

Render_Queue :: struct {
    items: [dynamic]Render_Item,
}

queue_init :: proc(q: ^Render_Queue, capacity := 1024) {
    q.items = make([dynamic]Render_Item, 0, capacity, context.temp_allocator)
}

quantize_depth_u16 :: proc(view_z, near_z, far_z: f32) -> u16 {
    t := clamp((view_z - near_z) / max(far_z - near_z, 0.0001), f32(0.0), f32(1.0))
    return u16(math.round(t * 65535.0))
}

quantize_depth_u24 :: proc(view_z, near_z, far_z: f32) -> u32 {
    t := clamp((view_z - near_z) / max(far_z - near_z, 0.0001), f32(0.0), f32(1.0))
    return u32(math.round(t * 16777215.0))
}

make_opaque_key :: proc(pass: Render_Pass, cmd: oregl.Command_Handle, mat_id: u16, depth_u16: u16) -> u64 {
    return (u64(pass) << 60) |
           (u64(cmd.id & 0xFFFF) << 44) |
           (u64(mat_id) << 28) |
           (u64(depth_u16) << 12)
}

make_transparent_key :: proc(cmd: oregl.Command_Handle, mat_id: u16, depth_u24: u32) -> u64 {
    inv_depth := u64(0xFFFFFF - (depth_u24 & 0xFFFFFF))
    return (u64(Render_Pass.Transparent) << 60) |
           (inv_depth << 36) |
           (u64(cmd.id & 0xFFFF) << 20) |
           (u64(mat_id) << 4)
}

queue_push :: proc(q: ^Render_Queue, pass: Render_Pass, sort_key: u64, cmd: oregl.Command_Handle, args: oregl.Draw_Args) {
    copied := args
    if len(args.uniforms) > 0 {
        copied.uniforms = slice.clone(args.uniforms, context.temp_allocator)
    }
    if len(args.ubos) > 0 {
        copied.ubos = slice.clone(args.ubos, context.temp_allocator)
    }
    if len(args.attributes) > 0 {
        copied.attributes = slice.clone(args.attributes, context.temp_allocator)
    }
    append(&q.items, Render_Item{
        sort_key = sort_key,
        pass     = pass,
        cmd      = cmd,
        args     = copied,
    })
}

queue_sort :: proc(q: ^Render_Queue) {
    slice.sort_by_key(q.items[:], proc(it: Render_Item) -> u64 { return it.sort_key })
}

queue_flush_pass :: proc(ctx: ^oregl.Context, q: ^Render_Queue, pass: Render_Pass) {
    if len(q.items) == 0 { return }
    batch := make([]oregl.Draw_Args, len(q.items), context.temp_allocator)

    i := 0
    for i < len(q.items) {
        if q.items[i].pass != pass {
            i += 1
            continue
        }
        cmd := q.items[i].cmd
        b_len := 0
        for i < len(q.items) && q.items[i].pass == pass && q.items[i].cmd == cmd {
            batch[b_len] = q.items[i].args
            b_len += 1
            i += 1
        }
        if b_len == 1 {
            _ = oregl.draw(ctx, cmd, &batch[0])
        } else {
            _ = oregl.draw_batch(ctx, cmd, batch[:b_len])
        }
    }
}
```

---

## 4. Combining Sorted Queues with `oregl` Scopes

Pairing `queue_flush_pass` with `oregl.scope_begin` / `oregl.scope_end` keeps pass-level FBOs, camera UBOs, depth masks, and blend modes completely decoupled from the submitted draw items:

```odin
render_frame :: proc(ctx: ^oregl.Context, world: ^World, r: ^Renderer, dt: f64) {
    defer free_all(context.temp_allocator)
    oregl.begin_frame(ctx, dt)

    q: Render_Queue
    queue_init(&q, len(world.entities))

    // 1. Traverse game world once, cull against camera frustum, submit into queue:
    for &ent in world.entities {
        if !frustum_visible(&world.cam, ent.bounds) { continue }
        view_z := v3_dot(ent.pos - world.cam.pos, world.cam.fwd)

        u := [1]oregl.Uniform_Binding{{name = "u_model", value = ent.model_mat}}
        // Static material table aligned to ctx.limits.uniform_buffer_offset_alignment (or use transient_alloc_ubo for dynamic per-draw structs):
        mat_stride := max(256, int(ctx.limits.uniform_buffer_offset_alignment))
        ubos := [1]oregl.UBO_Binding{{block_name = "MaterialBlock", buffer = r.mat_ubo, offset = int(ent.mat_id) * mat_stride, size = mat_stride}}
        args := oregl.Draw_Args{vao = ent.vao, uniforms = u[:], ubos = ubos[:]}

        if ent.transparent {
            key := make_transparent_key(r.transparent_cmd, ent.mat_id, quantize_depth_u24(view_z, 0.1, 200.0))
            queue_push(&q, .Transparent, key, r.transparent_cmd, args)
        } else {
            key := make_opaque_key(.Opaque, r.opaque_cmd, ent.mat_id, quantize_depth_u16(view_z, 0.1, 200.0))
            queue_push(&q, .Opaque, key, r.opaque_cmd, args)
        }
    }

    // 2. Sort entire frame in one pass:
    queue_sort(&q)

    // 3. Flush each pass inside a declarative render pass + oregl scope:
    if oregl.pass_begin(ctx, oregl.Pass_Desc{
        framebuffer      = r.scene_fbo, // or Framebuffer_Handle{} for default backbuffer
        clear_color      = [4]f32{0.05, 0.06, 0.09, 1.0},
        clear_depth      = 1.0,
        invalidate_depth = true,
        debug_label      = "MainScenePass",
    }) {
        defer oregl.pass_end(ctx)

        if oregl.scope_begin(ctx, r.opaque_scope) {
            defer oregl.scope_end(ctx)
            queue_flush_pass(ctx, &q, .Opaque)
        }

        if oregl.scope_begin(ctx, r.transparent_scope) {
            defer oregl.scope_end(ctx)
            queue_flush_pass(ctx, &q, .Transparent)
        }
    }
}
```

Notice how clean the separation is:
- **`pass_begin` / `pass_end`** handles the target FBO bind, viewport/scissor reset, float or typed integer (`clear_color_i32`/`clear_color_u32`) clears, optional MSAA `resolve_fbo` blit, mobile TBDR `invalidate_*`, and GPU `debug_label` markers.
- **`opaque_scope`** sets `depth = depth_state(true, true, .Less)` and `blend = blend_disabled()`.
- **`transparent_scope`** sets `depth = depth_state(true, false, .Less)` (depth test ON, depth write OFF) and `blend = blend_alpha()`.
- Consecutive items sharing the same `Command_Handle` automatically coalesce into `oregl.draw_batch` (hoisting program, state, VAO, static uniforms, and static UBOs once per run).

> **Live Reference**: See [`examples/showcase/scene_rendering.odin`](../examples/showcase/scene_rendering.odin) Scene 0 (instancing + transparent back-to-front sorting) and Scene 1 (`pass_begin` + `transient_alloc_ubo` + `draw_batch`).

---

## 5. Scaling Further: Auto-Instancing with `Transient_Buffer`

When your scene has hundreds of identical meshes (crates, trees, torches, projectiles), you can upgrade the same queue to coalesce consecutive items sharing `(cmd, vao)` into **one hardware-instanced draw call**:

1. Sort opaque items by `(pass, cmd.id, vao.id, depth_u16)`.
2. Store a compact `Instance_Data{model: matrix[4, 4]f32, mat_id: u32}` directly on each `Render_Item` (instead of per-item `Uniform_Binding` slices).
3. In `queue_flush_pass`, collect each consecutive `(cmd, vao)` run into a temporary `[]Instance_Data`, stream it into a per-frame `oregl.Transient_Buffer` via `oregl.transient_alloc_slice`, and issue a **single** `oregl.draw(ctx, cmd, &Draw_Args{vao = vao, attributes = inst_attrs[:], instances = i32(run_len)})`.

Pair this with `Tex_2D_Array` pseudo-bindless materials (see [`docs/modern_rendering.md`](modern_rendering.md)) and an entire courtyard or forest collapses into a handful of draw calls while keeping `oregl` completely stateless.
