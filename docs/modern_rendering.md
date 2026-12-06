# Modern Rendering Patterns ("AZDO-Lite") in `oregl`

`oregl` ships with the low-level WebGL2 / OpenGL 3.3 Core primitives needed for modern, low-driver-overhead rendering architectures—including attribute-less vertex pulling (`empty_vao` + dynamic EBO binding), `Tex_2D_Array`, decoupled `Sampler_Handle` objects, `UBO_Binding` sub-ranges + `transient_alloc_ubo`, `Transient_Buffer` streaming, virtual GLSL `#include` modules, `Shader_Define` permutations, atomic live shader hot-reload (`command_reload_shader`), single-stage shader scoping, declarative `pass_begin`/`pass_end` render passes (`Pass_Desc` with float/i32/u32 clears, MSAA resolve, and TBDR invalidation), shared depth renderbuffers (`framebuffer_depth_renderbuffer`), hardware shadow comparison (`sampler2DArrayShadow`), integer FBOs (`.RGBA8UI`/`.RGBA16UI`/`.R32UI`/`.RG32UI`), conservative occlusion queries (`query_is_pending`), and mobile TBDR framebuffer invalidation.

---

## Pattern Compatibility Matrix

| Modern Pattern | Support in `oregl` | Key `oregl` Primitives Used |
| --- | --- | --- |
| **Programmable Vertex Pulling (PVP)** | Native | `empty_vao` (with dynamic `Draw_Args.elements` EBO binding), `RGBA32F`/`RGBA32UI` textures, auto-injected `highp usampler2D`, `Filter_Mode.Nearest` |
| **Ubershaders, `#include` & Live Reload** | Native | `shader_register_include`, `Command_Desc.defines`, ref-counted program deduplication, single-stage `scope_begin`/`draw` composition, `command_reload_shader` / `shader_reload_all_using_includes`, `UBO_Binding` / `transient_alloc_ubo` |
| **Pseudo-Bindless Materials** | Native | `Texture_Target.Tex_2D_Array`, `Sampler_Handle` (`anisotropy`, `min_lod`/`max_lod`), `UBO_Binding`, `Transient_Buffer` (`transient_alloc_ubo`) |
| **Instanced Mega-Batching** | Native | `Attribute_Desc` (`divisor`, `integer`, `matrix_cols`), `Transient_Buffer` (`transient_alloc_slice`, `transient_alloc_ubo`), `draw_batch` |
| **Visibility Buffer (Modern Deferred)** | Native | Integer FBOs (`RG32UI` / `R32UI` / `RGBA8UI` / `RGBA16UI`), `pass_begin` (`Pass_Desc.clear_color_u32`), `framebuffer_depth_renderbuffer`, `Compute_Pass`, `framebuffer_color_texture` |
| **Cascaded Shadow Maps + Hardware PCF** | Native | `Tex_2D_Array` depth attachment (`Framebuffer_Attachment.layer`), `compare_mode`/`compare_func` (`sampler2DArrayShadow`), `polygon_offset_state` |
| **Clustered Forward+ Lighting** | Native | `Tex_3D` integer grids (`RGBA8UI`/`RGBA16UI`/`RG32UI`/`R32UI`), `UBO_Binding`, `texture_subimage_from_buffer` (PBO unpack) |
| **Occlusion Culling & Mobile TBDR** | Native | `Query_Target.Any_Samples_Passed_Conservative` + `query_is_pending`, `pass_begin`/`pass_end` (`resolve_fbo` + `invalidate_depth`/`invalidate_stencil`) |

---

## 1. Programmable Vertex Pulling (PVP)

Instead of binding per-mesh VAOs and juggling attribute layouts (`a_pos`, `a_normal`, `a_uv`, `a_tangent`), pack all geometry into a shared `RGBA32F` or quantized `RGBA32UI` 2D texture and pull vertices in the vertex shader via `gl_VertexID` and `texelFetch`.

### Why `oregl` Supports PVP Cleanly
- `ctx.empty_vao` is bound automatically for attribute-less commands on Desktop OpenGL 3.3 Core, and `bind_geometry_for_draw` binds any per-draw `Draw_Args.elements` (or `scoped_elements`) directly to `GL_ELEMENT_ARRAY_BUFFER` on `empty_vao`—supporting both `draw` and `draw_batch` with zero VAOs.
- Integer texture formats (`RGBA32UI`, `RG32UI`, `R32UI`, `RGBA8UI`, `RGBA16UI`) enforce `.Nearest` filtering automatically.
- `prepare_shader_source` injects `precision highp usampler2D;` and `precision highp isampler2D;` on WebGL2 for versionless shaders.

### Packed 16-Byte Quantized Vertex Pool (`RGBA32UI`)

Pack `(pos.xyz, oct_normal, uv)` into a single `uvec4` texel (16 bytes/vertex) using core GLSL `unpackHalf2x16` / `unpackSnorm2x16`. Using a power-of-two texture width (`1024`) replaces division/modulo with `& 1023` and `>> 10`:

```odin
vpool_tex, _ := oregl.texture_create(ctx, oregl.Texture_Desc{
    target    = .Tex_2D,
    format    = .RGBA32UI,
    width     = 1024,
    height    = (vertex_count + 1023) / 1024,
    immutable = true,
    data      = slice.to_bytes(packed_vertices),
})

pull_cmd, _ := oregl.command_create(ctx, oregl.Command_Desc{
    vert     = PULL_VERT,
    frag     = PBR_FRAG,
    uniforms = {{name = "u_vpool", value = vpool_tex}},
    ubos     = {{block_name = "CameraBlock", buffer = camera_ubo}},
    state    = oregl.State_Overrides{
        depth = oregl.depth_state(enable = true, mask = true, func = .Less),
        cull  = oregl.cull_state(enable = true, face = .Back),
    },
})

// Draw any mesh from the shared pool by passing only base_vertex + elements:
u := [2]oregl.Uniform_Binding{
    {name = "u_base_vertex", value = mesh.base_vertex},
    {name = "u_model",       value = mesh.transform},
}
args := oregl.Draw_Args{
    elements = mesh.ebo,
    uniforms = u[:],
}
_ = oregl.draw(ctx, pull_cmd, &args)
```

```glsl
#version 300 es
precision highp float;
precision highp int;
precision highp usampler2D;

uniform usampler2D u_vpool;
uniform int u_base_vertex;
uniform mat4 u_model;

layout(std140) uniform CameraBlock {
    mat4 u_view_proj;
};

out vec3 v_normal;
out vec2 v_uv;

vec3 decode_oct_normal(vec2 f) {
    vec3 n = vec3(f.x, f.y, 1.0 - abs(f.x) - abs(f.y));
    float t = clamp(-n.z, 0.0, 1.0);
    n.xy += vec2(n.x >= 0.0 ? -t : t, n.y >= 0.0 ? -t : t);
    return normalize(n);
}

void main() {
    int vid = u_base_vertex + gl_VertexID;
    uvec4 raw = texelFetch(u_vpool, ivec2(vid & 1023, vid >> 10), 0);

    vec2 pxy = unpackHalf2x16(raw.x);
    float pz = unpackHalf2x16(raw.y).x;
    vec3 pos = vec3(pxy, pz);

    v_normal = mat3(u_model) * decode_oct_normal(unpackSnorm2x16(raw.z));
    v_uv     = unpackHalf2x16(raw.w);

    gl_Position = u_view_proj * u_model * vec4(pos, 1.0);
}
```

### Full Index + Vertex Pulling (Zero-EBO & Geometry-Shader Replacement)

You can take vertex pulling one step further by moving the **index buffer itself** into an `R32UI` 2D texture (`u_ipool`) and drawing with plain non-indexed `Draw_Args{count = index_count}` (zero VAOs, zero VBOs, zero EBOs).

Because every emitted triangle corner gets its own unique `gl_VertexID` (`0 ..< index_count`), the vertex shader knows:
- **Which triangle** it belongs to: `tri_id = gl_VertexID / 3`
- **Which corner** of that triangle it is: `corner = gl_VertexID % 3` (`0`, `1`, or `2`)
- **Any neighboring vertex or index**: `fetch(id - 1)`, `fetch(id + 1)`, or all 3 corners of the triangle simultaneously!

This completely replaces Geometry Shaders (which do not exist in WebGL2) for flat shading, single-pass wireframes, screen-space wide lines, ribbons, and Visibility Buffers.

#### A. Shared `R32UI` Index Pool + Non-Indexed `oregl` Draw

Pack all mesh indices (`[]u32`) into a single `1024`-wide `R32UI` texture alongside `u_vpool`:

```odin
ipool_tex, _ := oregl.texture_create(ctx, oregl.Texture_Desc{
    target    = .Tex_2D,
    format    = .R32UI,
    width     = 1024,
    height    = (index_count + 1023) / 1024,
    immutable = true,
    data      = slice.to_bytes(all_indices),
})

full_pull_cmd, _ := oregl.command_create(ctx, oregl.Command_Desc{
    vert     = FULL_PULL_VERT,
    frag     = PBR_FRAG,
    uniforms = {
        {name = "u_ipool", value = ipool_tex},
        {name = "u_vpool", value = vpool_tex},
    },
    ubos = {{block_name = "CameraBlock", buffer = camera_ubo}},
    state = oregl.State_Overrides{
        depth = oregl.depth_state(enable = true, mask = true, func = .Less),
        cull  = oregl.cull_state(enable = true, face = .Back),
    },
})

// Draw ANY mesh with zero EBOs (also works identically inside draw_batch):
u := [3]oregl.Uniform_Binding{
    {name = "u_first_index", value = mesh.first_index},
    {name = "u_base_vertex", value = mesh.base_vertex},
    {name = "u_model",       value = mesh.transform},
}
args := oregl.Draw_Args{
    count    = mesh.index_count,
    uniforms = u[:],
}
_ = oregl.draw(ctx, full_pull_cmd, &args)
```

```glsl
#version 300 es
precision highp float;
precision highp int;
precision highp usampler2D;

uniform usampler2D u_ipool;
uniform usampler2D u_vpool;
uniform int u_first_index;
uniform int u_base_vertex;
uniform mat4 u_model;

layout(std140) uniform CameraBlock {
    mat4 u_view_proj;
};

uint fetch_index(int idx) {
    return texelFetch(u_ipool, ivec2(idx & 1023, idx >> 10), 0).r;
}

vec3 fetch_pos(int vid) {
    uvec4 raw = texelFetch(u_vpool, ivec2(vid & 1023, vid >> 10), 0);
    return vec3(unpackHalf2x16(raw.x), unpackHalf2x16(raw.y).x);
}

void main() {
    int idx = u_first_index + gl_VertexID;
    int vid = u_base_vertex + int(fetch_index(idx));
    vec3 pos = fetch_pos(vid);
    gl_Position = u_view_proj * u_model * vec4(pos, 1.0);
}
```

#### B. Flat Shading, Single-Pass Anti-Aliased Wireframes & `v_tri_id`

Because vertices are not shared across triangles during a non-indexed pull, you can emit per-corner barycentrics and exact per-triangle geometric normals directly in the vertex shader without duplicating vertex data in memory:

```glsl
out vec3 v_bary;
flat out vec3 v_face_normal;
flat out uint v_tri_id;

void main() {
    int tri    = gl_VertexID / 3;
    int corner = gl_VertexID - tri * 3;
    int base_i = u_first_index + tri * 3;

    // Pull all 3 triangle vertices to compute exact flat normal (no dFdx/dFdy artifacts):
    vec3 p0 = fetch_pos(u_base_vertex + int(fetch_index(base_i + 0)));
    vec3 p1 = fetch_pos(u_base_vertex + int(fetch_index(base_i + 1)));
    vec3 p2 = fetch_pos(u_base_vertex + int(fetch_index(base_i + 2)));

    vec3 pos = (corner == 0) ? p0 : ((corner == 1) ? p1 : p2);
    v_bary = vec3(float(corner == 0), float(corner == 1), float(corner == 2));
    v_face_normal = normalize(mat3(u_model) * cross(p1 - p0, p2 - p0));
    v_tri_id = uint(tri);

    gl_Position = u_view_proj * u_model * vec4(pos, 1.0);
}
```

In the fragment shader, `v_bary` produces razor-sharp, resolution-independent wireframes in one pass:

```glsl
in vec3 v_bary;
out vec4 out_color;

void main() {
    vec3 d = fwidth(v_bary);
    vec3 a3 = smoothstep(vec3(0.0), d * 1.5, v_bary);
    float edge_factor = min(min(a3.x, a3.y), a3.z);
    out_color = vec4(mix(vec3(0.05), vec3(0.85), edge_factor), 1.0);
}
```

#### C. Procedural Screen-Space Wide Lines & Ribbons (No `glLineWidth`, No Geometry Shader)

Both WebGL2 (ANGLE/D3D11/Metal) and Desktop OpenGL 3.3 Core clamp `glLineWidth` to `1.0` pixel. With vertex pulling, store a polyline's `N` control points in an `RGBA32F` texture (`xyz = world pos`, `w = half-width in px`) and draw `(N - 1) * 6` vertices (two triangles = one screen-space quad per segment):

```odin
// N polyline control points -> (N - 1) segments -> 6 vertices per segment:
args := oregl.Draw_Args{
    count = (point_count - 1) * 6,
    uniforms = {
        {name = "u_points",     value = polyline_tex},
        {name = "u_num_points", value = i32(point_count)},
        {name = "u_viewport",   value = [2]f32{f32(vp.w), f32(vp.h)}},
    },
}
_ = oregl.draw(ctx, wide_line_cmd, &args)
```

```glsl
#version 300 es
precision highp float;

uniform sampler2D u_points;
uniform int u_num_points;
uniform vec2 u_viewport;

layout(std140) uniform CameraBlock {
    mat4 u_view_proj;
};

vec4 fetch_pt(int i) {
    int c = clamp(i, 0, u_num_points - 1);
    return texelFetch(u_points, ivec2(c & 1023, c >> 10), 0);
}

void main() {
    int seg = gl_VertexID / 6;
    int v   = gl_VertexID - seg * 6;

    // 2 triangles per segment: end_bit (0 = p0, 1 = p1), side (-1 or +1)
    const int END_LUT[6]  = int[6](0, 1, 1, 0, 1, 0);
    const float SIDE_LUT[6] = float[6](-1.0, -1.0, 1.0, -1.0, 1.0, 1.0);
    int end_bit = END_LUT[v];
    float side  = SIDE_LUT[v];

    // Fetch current segment + neighbors (seg - 1 and seg + 2) for mitered joins:
    vec4 pt_prev = fetch_pt(seg - 1);
    vec4 pt0     = fetch_pt(seg);
    vec4 pt1     = fetch_pt(seg + 1);
    vec4 pt_next = fetch_pt(seg + 2);

    vec4 c0 = u_view_proj * vec4(pt0.xyz, 1.0);
    vec4 c1 = u_view_proj * vec4(pt1.xyz, 1.0);
    vec4 cp = u_view_proj * vec4(pt_prev.xyz, 1.0);
    vec4 cn = u_view_proj * vec4(pt_next.xyz, 1.0);

    vec2 s0 = (c0.xy / c0.w) * 0.5 * u_viewport;
    vec2 s1 = (c1.xy / c1.w) * 0.5 * u_viewport;
    vec2 sp = (cp.xy / cp.w) * 0.5 * u_viewport;
    vec2 sn = (cn.xy / cn.w) * 0.5 * u_viewport;

    vec2 dir = normalize(s1 - s0);
    vec2 nrm = vec2(-dir.y, dir.x);

    // Miter direction from neighbor segment (clamped to prevent spikes at acute corners):
    vec2 neighbor_dir = (end_bit == 0)
        ? (seg > 0 ? normalize(s0 - sp) : dir)
        : (seg + 2 < u_num_points ? normalize(sn - s1) : dir);
    vec2 tangent = normalize(dir + neighbor_dir);
    vec2 miter   = vec2(-tangent.y, tangent.x);
    float miter_len = clamp(1.0 / max(dot(miter, nrm), 0.25), 1.0, 2.5);

    vec4 clip   = (end_bit == 0) ? c0 : c1;
    float half_w = (end_bit == 0) ? pt0.w : pt1.w;
    vec2 offset_ndc = (miter * (side * half_w * miter_len)) * (2.0 / u_viewport);

    clip.xy += offset_ndc * clip.w;
    gl_Position = clip;
}
```

The exact same pattern powers **3D camera-facing ribbons/trails** (extrude along `cross(world_dir, view_dir)` instead of screen-space `nrm`), **volumetric billboards** (`count = particle_count * 6`), and **shadow-volume / outline extrusion**.

#### D. EBO-Indexed Pulling vs. Full Index + Vertex Pulling

| Aspect | EBO-Indexed Pulling (`Draw_Args{elements = ebo}`) | Full Index + Vertex Pulling (`R32UI` + `count`) |
| --- | --- | --- |
| **Post-Transform Vertex Cache** | Hardware reuses shaded vertices across shared indices. | Runs vertex shader once per triangle corner (3× for dense meshes), usually negligible for simple vertex shaders. |
| **GPU Objects** | 1 shared `u_vpool` texture + 1 `Elements_Handle` per mesh. | 1 shared `u_vpool` + 1 shared `u_ipool` (zero EBOs; switch meshes with two integer uniforms). |
| **Neighbor / Triangle Access** | Only sees current `gl_VertexID`. | Sees `tri_id`, `corner`, all 3 triangle vertices, and `seg ± 1` polyline neighbors. |
| **Best Used For** | Large high-poly indexed meshes with expensive vertex shaders (e.g. skinning). | Visibility Buffers (`v_tri_id`), flat shading, wireframes, wide lines/ribbons, and zero-EBO mega-batching. |

---

## 2. Ubershaders & Single-Stage Shader Composition

`oregl` combines four complementary mechanisms to avoid combinatorial shader bloat and speed up iteration:

1. **Virtual `#include` Snippets & Atomic Hot-Reload**: Register shared `std140` UBOs, lighting, or noise modules via `shader_register_include(ctx, "camera_ubo.glsl", src)` (expanded before `defines` and program deduplication). Hot-reload individual commands (including single-stage scope commands) via `command_reload_shader`, or bulk-reload after editing an include with `shader_reload_all_using_includes`.
2. **Compile-Time Permutations (`Command_Desc.defines`)**: `#define` macros are injected directly after `#version`, and identical `(vert, frag, defines, attrib_locations)` programs are deduplicated and ref-counted.
3. **Runtime Material UBO Sub-Ranges (`UBO_Binding` / `transient_alloc_ubo`)**: For static material tables, align offsets to `ctx.limits.uniform_buffer_offset_alignment` (up to 256 bytes) and bind `UBO_Binding{block_name = "MaterialBlock", buffer = mat_ubo, offset = mat_id * stride, size = stride}`. For dynamic per-pass/per-draw structs, stream straight into a `.Uniform` `Transient_Buffer` via `oregl.transient_alloc_ubo(ctx, &ubo_ring, "MaterialBlock", &mat_data)`.
4. **Single-Stage Shader Scoping**: Put a pass-level fragment shader on a scope (`shadow_pass_scope`, `gbuf_pass_scope`, `forward_pass_scope`) and geometry-level vertex shaders on mesh commands (`static_cmd`, `skinned_cmd`, `foliage_cmd`). `oregl` links and caches each `(vert, frag)` pair on demand (hitting its O(1) `dynamic_prog_idx` cache even when shaders use `#include`):

```odin
shadow_pass_scope, _ := oregl.command_create(ctx, oregl.Command_Desc{
    frag  = DEPTH_ONLY_FRAG,
    state = oregl.State_Overrides{
        framebuffer    = shadow_fbo,
        depth          = oregl.depth_state(enable = true, mask = true, func = .Less),
        color_mask     = [4]bool{false, false, false, false},
        polygon_offset = oregl.polygon_offset_state(enable = true, factor = 2.0, units = 4.0),
    },
})

skinned_geo_cmd, _ := oregl.command_create(ctx, oregl.Command_Desc{
    vert    = UBER_VERT,
    defines = {{name = "SKINNED", value = "1"}},
    vao     = character_vao,
})

if oregl.scope_begin(ctx, shadow_pass_scope) {
    defer oregl.scope_end(ctx)
    _ = oregl.draw(ctx, skinned_geo_cmd, &character_args)
}
```

---

## 3. Pseudo-Bindless Materials & Instanced Mega-Batching

WebGL2 lacks `ARB_bindless_texture` and mobile GPUs can expose as few as 8–16 texture units. Combine four `oregl` features to draw hundreds of differently textured meshes in one instanced draw call:

1. Pack same-resolution textures into a `Texture_Target.Tex_2D_Array` (`immutable = true`, `mipmap = true`, bounded by `ctx.limits.max_array_texture_layers`).
2. Decouple sampling state with a reusable `Sampler_Handle` (`anisotropy`, `min_filter = .Linear_Mipmap_Linear`).
3. Stream per-instance transforms + `u32 material_id` each frame via `oregl.Transient_Buffer` (`transient_reset` + `transient_alloc_slice`), and dynamic material/light UBO blocks via `transient_alloc_ubo`.
4. Bind `material_id` as an instanced integer attribute (`Attribute_Desc{type = .U32, integer = true, divisor = 1}`) and fetch material layer indices from a `MaterialTable` UBO.

---

## 4. Visibility Buffer (Modern Deferred Shading)

Reduce G-Buffer bandwidth from 48–64 bytes/pixel down to **8 bytes/pixel**:

1. **Visibility Pass**: Create an `RG32UI` or `R32UI` + `Depth24` `Framebuffer_Handle` (or `.RGBA8UI`/`.RGBA16UI` for compact integer masks) and wrap the pass in `oregl.pass_begin(ctx, oregl.Pass_Desc{framebuffer = vis_fb, clear_color_u32 = [4]u32{0, 0, 0, 0}, clear_depth = 1.0})` / `defer oregl.pass_end(ctx)` (float `clear_color` alone is rejected on integer FBOs). Using non-indexed vertex pulling, pass `flat out uint v_draw_id;` and `flat out uint v_tri_id = uint(gl_VertexID / 3);` from the vertex shader (since WebGL2 lacks `gl_PrimitiveID` in fragment shaders) and output `uvec2(v_draw_id, v_tri_id)`.
2. **Resolve Pass (`Compute_Pass`) & Shared-Depth Forward**: Dispatch one fullscreen triangle (`compute_pass_create`). Fetch `(draw_id, tri_id)` via `texelFetch`, pull the 3 triangle vertices from `u_vpool`, compute perspective-correct barycentrics and analytic screen-space UV derivatives, and shade once per visible pixel with zero overdraw. To composite translucent VFX against the same depth buffer without re-rendering geometry, share `oregl.framebuffer_depth_renderbuffer(ctx, vis_fb)` on the forward pass FBO.

---

## 5. Cascaded Shadow Maps (CSM) with Hardware 2×2 PCF

Bind all shadow cascades as a single `sampler2DArrayShadow` texture unit with hardware PCF:

```odin
csm_tex, _ := oregl.texture_create(ctx, oregl.Texture_Desc{
    target       = .Tex_2D_Array,
    format       = .Depth24,
    width        = 1024,
    height       = 1024,
    depth        = 4,
    min_filter   = .Linear,
    mag_filter   = .Linear,
    wrap_s       = .Clamp_To_Edge,
    wrap_t       = .Clamp_To_Edge,
    compare_mode = true,
    compare_func = .Lequal,
})

csm_fbos: [4]oregl.Framebuffer_Handle
for i in 0 ..< 4 {
    csm_fbos[i], _ = oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
        width            = 1024,
        height           = 1024,
        no_color         = true,
        depth_attachment = {texture = csm_tex, layer = i32(i)},
    })
}
```

`prepare_shader_source` automatically injects `precision highp sampler2DArrayShadow;` on WebGL2 for versionless shaders (and if you write an explicit `#version 300 es` header, declare `precision highp sampler2DArrayShadow;` explicitly).

---

## 6. Hardware Occlusion Culling & Mobile TBDR

- **Temporal Occlusion Culling**: Draw simplified bounding volumes with `color_mask = [4]bool{false, false, false, false}` and `depth = oregl.depth_state(enable = true, mask = false, func = .Lequal)` inside `query_begin`/`query_end` using `Query_Target.Any_Samples_Passed_Conservative` (automatically mapped to `GL_ANY_SAMPLES_PASSED` on Desktop OpenGL 3.3 Core). Guard reads and re-issues with `oregl.query_is_pending(ctx, q)` — poll `query_is_pending(ctx, q) && query_result_available(ctx, q)` on the following frame, and issue a new `query_begin` only when `!query_is_pending(ctx, q)` (automatically reset on WebGL2 context loss/restore).
- **Mobile TBDR Bandwidth Savings**: Use `pass_begin(ctx, Pass_Desc{framebuffer = msaa_fb, resolve_fbo = res_fb, invalidate_depth = true, invalidate_stencil = true})` / `pass_end(ctx)` (or call `oregl.framebuffer_invalidate(ctx, fbo, color = false, depth = true, stencil = true)` manually) at the end of offscreen shadow, MSAA, or post-process passes so tile-based mobile GPUs discard transient depth/stencil buffers on-chip instead of flushing them to main memory.

> **Live Reference Implementations**: See [`examples/showcase/showcase.odin`](../examples/showcase/showcase.odin) (`shader_register_include`) and [`examples/showcase/scene_rendering.odin`](../examples/showcase/scene_rendering.odin) (Scene 0 `command_reload_shader`, Scene 1 `pass_begin` + `transient_alloc_ubo`, Scene 3 `query_is_pending`, Scene 4 PVP + wide lines + `R32UI` visibility buffer `pass_begin`, and Scene 10 MSAA `resolve_fbo` + `invalidate_depth`).
