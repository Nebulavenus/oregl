# `oregl` API Snippets Cookbook

Practical, copy-pasteable Odin snippets mirroring every section of [`docs/api_reference.md`](api_reference.md) 1:1.

---

## 1. Context, Frame, Clear, Readback & Blit

### Initialize, Resize, Frame Loop & Teardown

```odin
ctx, ok := oregl.init(oregl.Init_Options{
    backend = .OpenGL, // or .WebGL2 (with canvas_id = "glCanvas"), or .Mock
    width   = 1280,
    height  = 720,
    profile = true,
})
if !ok { return }
defer oregl.destroy(ctx)

// On window or canvas resize:
oregl.resize(ctx, new_w, new_h)

// Start of each frame:
oregl.begin_frame(ctx, dt)

// Query active viewport / target dimensions & extensions:
vp := oregl.current_viewport(ctx)
fb_w, fb_h := oregl.current_framebuffer_size(ctx)
has_aniso := ctx.limits.max_anisotropy > 1.0
has_ext := oregl.has_extension(ctx, "EXT_color_buffer_float")

// Re-sync cached GL state if external GL code ran:
oregl.refresh(ctx)

// Drain async timers / check GL error:
oregl.poll(ctx)
if err := oregl.check_gl_errors(ctx, "frame_end"); err != oregl.GL_NO_ERROR {
    fmt.eprintln("GL error:", oregl.gl_error_string(err))
}
```

### Validation, Debug Callbacks, Markers & Handle Validity

```odin
oregl.set_validation_mode(ctx, .Strict) // .Default (.Assert in -debug, .Strict in release), .Strict, .Assert, .Off
oregl.set_debug_callback(ctx, proc(ctx: ^oregl.Context, sev: oregl.Debug_Severity, cat: oregl.Debug_Category, msg: string, _: rawptr) {
    fmt.eprintf("[%v/%v] %s\n", sev, cat, msg)
})

oregl.push_debug_group(ctx, "ShadowPass")
// ... draw calls ...
oregl.pop_debug_group(ctx)

if oregl.framebuffer_is_valid(ctx, shadow_fbo) && oregl.framebuffer_cube_is_valid(ctx, env_cube) {
    // Handles are still live (matching generation)
}
```

### Context-Loss Callbacks (WebGL2)

```odin
on_lost :: proc(ctx: ^oregl.Context, user_data: rawptr) {
    // Pause dynamic GPU work while context is lost
}
on_restored :: proc(ctx: ^oregl.Context, user_data: rawptr) {
    // Re-seed dynamic FBOs / ping-pong targets after oregl restores static resources
}

oregl.set_context_callbacks(ctx, on_lost, on_restored, my_state_ptr)
// Wire browser events to:
//   oregl.notify_context_lost(ctx)
//   oregl.notify_context_restored(ctx)
```

### Clearing Buffers & MRT Attachments

```odin
// Clear default framebuffer (or pass framebuffer = my_fbo):
oregl.clear(ctx, oregl.Clear_Options{
    color   = [4]f32{0.06, 0.07, 0.10, 1.0},
    depth   = f32(1.0),
    stencil = i32(0),
})

// Clear individual MRT attachments (float / signed int / unsigned int):
oregl.clear_color_attachment_f32(ctx, gbuf_fbo, 0, {0, 0, 0, 0})
oregl.clear_color_attachment_i32(ctx, id_fbo,   1, {-1, 0, 0, 0})
oregl.clear_color_attachment_u32(ctx, mask_fbo, 2, {0, 0, 0, 0})

// Clear depth + stencil only:
oregl.clear_depth_stencil(ctx, gbuf_fbo, 1.0, 0)

// Hint driver to discard transient depth/stencil at pass end:
oregl.framebuffer_invalidate(ctx, gbuf_fbo, color = false, depth = true, stencil = true)
```

### Synchronous Pixel Readback & Framebuffer Blit

```odin
// Read a 4x4 float region from an FBO color attachment:
pixels: [4 * 4 * 4]f32
ok := oregl.read_pixels_slice(ctx, oregl.Read_Options{
    x           = 0,
    y           = 0,
    width       = 4,
    height      = 4,
    framebuffer = hdr_fbo,
    attachment  = 0,
    format      = .RGBA32F,
}, pixels[:])

// Blit (or MSAA-resolve) from src_fbo into dst_fbo (Framebuffer_Handle{} = screen):
_ = oregl.blit_framebuffer(ctx, oregl.Blit_Options{
    src_fbo = msaa_fbo,
    dst_fbo = oregl.Framebuffer_Handle{},
    color   = true,
    filter  = .Linear,
})
```

---

## 2. Buffers, Elements & Transient Ring

### Vertex, Uniform & Copy Buffers

```odin
Vertex :: struct { pos: [3]f32, uv: [2]f32 }

// Create & upload typed slice (persistent = true keeps CPU shadow copy for WebGL2 restore):
vbo, _ := oregl.buffer_create_slice(ctx, verts[:], .Array, .Static_Draw, persistent = true)
defer oregl.buffer_destroy(ctx, vbo)

// Full reallocation or partial in-place update:
_ = oregl.buffer_update_slice(ctx, vbo, new_verts[:])
_ = oregl.buffer_subdata_slice(ctx, vbo, updated_slice[:], byte_offset = 0)

// Create & update a typed UBO directly from a struct pointer (no slice.bytes_from_ptr):
ubo, _ := oregl.buffer_create_value(ctx, &cam_data, .Uniform, .Dynamic_Draw, label = "camera_ubo")
_ = oregl.buffer_subdata_value(ctx, ubo, &cam_data)

// GPU-to-GPU buffer copy and typed CPU readback:
_ = oregl.buffer_copy(ctx, src_buf, dst_buf, src_offset = 0, dst_offset = 0, size = byte_len)
_ = oregl.buffer_read_slice(ctx, dst_buf, cpu_dst_floats[:], src_offset = 0)
n_bytes := oregl.buffer_size(ctx, vbo)
```

### Index Buffers (`Elements_Handle`)

```odin
indices := [6]u16{0, 1, 2, 0, 2, 3}
ebo, _ := oregl.elements_create_u16(ctx, indices[:], .Triangles, .Static_Draw, persistent = true)
defer oregl.elements_destroy(ctx, ebo)

// Update indices or sub-range later:
_ = oregl.elements_update_slice(ctx, ebo, new_indices[:])
_ = oregl.elements_subdata_slice(ctx, ebo, patch_indices[:], byte_offset = 0)
idx_count := oregl.elements_count(ctx, ebo)
```

### Per-Frame Streaming Ring (`Transient_Buffer`)

```odin
ring, _ := oregl.transient_buffer_create(ctx, 128 * 1024, .Array)
defer oregl.transient_destroy(ctx, &ring)

// Once per frame before allocating:
oregl.transient_reset(ctx, &ring)

if buf, byte_off, ok := oregl.transient_alloc_slice(ctx, &ring, quads[:n], align = 16); ok {
    attrs := [1]oregl.Attribute_Desc{
        {location = 0, buffer = buf, size = 4, type = .F32, stride = size_of(Quad_Vert), offset = byte_off},
    }
    _ = oregl.draw(ctx, quad_cmd, {attributes = attrs[:], count = i32(n)})
}

// Per-frame UBO streaming (auto-aligned to ctx.limits.uniform_buffer_offset_alignment):
ubo_ring, _ := oregl.transient_buffer_create(ctx, 16 * 1024, .Uniform)
defer oregl.transient_destroy(ctx, &ubo_ring)

oregl.transient_reset(ctx, &ubo_ring)
if mat_ubo, ok := oregl.transient_alloc_ubo(ctx, &ubo_ring, "MaterialUBO", &mat_data); ok {
    ubos := [1]oregl.UBO_Binding{mat_ubo}
    _ = oregl.draw(ctx, mesh_cmd, {ubos = ubos[:]})
}
```

---

## 3. Vertex Array Objects (`VAO_Handle`)

```odin
attrs := [5]oregl.Attribute_Desc{
    // Interleaved float attributes:
    {location = 0, buffer = mesh_vbo, size = 3, type = .F32, stride = size_of(Mesh_Vert), offset = offset_of(Mesh_Vert, pos)},
    // True integer attribute (glVertexAttribIPointer -> in uvec4 a_joints):
    {location = 1, buffer = mesh_vbo, size = 4, type = .U16, integer = true, stride = size_of(Mesh_Vert), offset = offset_of(Mesh_Vert, joints)},
    // Constant vertex attribute (re-applied automatically on every VAO bind):
    {location = 2, constant = [4]f32{1, 1, 1, 1}},
    // Per-instance mat4 attribute (auto-expands across locations 3, 4, 5, 6):
    {location = 3, buffer = inst_vbo, size = 4, type = .F32, stride = size_of(matrix[4, 4]f32), divisor = 1, matrix_cols = 4},
    // Per-instance tint color:
    {location = 7, buffer = tint_vbo, size = 4, type = .F32, stride = size_of([4]f32), divisor = 1},
}

// Or auto-derive attributes directly from an interleaved Odin struct (supports f32/i32/u32/i16/u16/i8/u8 vectors & mat2..4):
mesh_attrs, _ := oregl.attributes_from_struct(Mesh_Vert, mesh_vbo, start_location = 0)
vao, _ := oregl.vao_create(ctx, oregl.VAO_Desc{
    attributes = mesh_attrs,
    elements   = ebo,
    label      = "mesh_vao",
})
defer oregl.vao_destroy(ctx, vao)

// Reconfigure an existing VAO handle in place without rebuilding commands:
_ = oregl.vao_update(ctx, vao, oregl.VAO_Desc{attributes = new_attrs[:], elements = new_ebo})
```

---

## 4. Textures & Samplers

### 2D, Cube, 2D-Array & 3D Textures

```odin
// 2D mipmapped texture with flip_y and context-loss persistence:
albedo, _ := oregl.texture_create(ctx, oregl.Texture_Desc{
    width      = 512,
    height     = 512,
    format     = .SRGB8_Alpha8,
    min_filter = .Linear_Mipmap_Linear,
    mag_filter = .Linear,
    wrap_s     = .Repeat,
    wrap_t     = .Repeat,
    anisotropy = 8.0,
    mipmap     = true,
    flip_y     = true,
    persistent = true,
    data       = rgba_bytes,
})
defer oregl.texture_destroy(ctx, albedo)

// Cubemap:
sky_cube, _ := oregl.texture_create(ctx, oregl.Texture_Desc{
    target     = .Tex_Cube,
    width      = 256,
    height     = 256,
    format     = .RGBA8,
    min_filter = .Linear,
    mag_filter = .Linear,
    wrap_s     = .Clamp_To_Edge,
    wrap_t     = .Clamp_To_Edge,
    cube_faces = {px, nx, py, ny, pz, nz},
})

// 3D integer lookup grid (e.g., clustered light grid — typed slice upload):
grid_3d, _ := oregl.texture_create_slice(ctx, oregl.Texture_Desc{
    target     = .Tex_3D,
    width      = 16,
    height     = 8,
    depth      = 16,
    format     = .RGBA8UI,
    min_filter = .Nearest,
    mag_filter = .Nearest,
    wrap_s     = .Clamp_To_Edge,
    wrap_t     = .Clamp_To_Edge,
    wrap_r     = .Clamp_To_Edge,
    label      = "light_grid_3d",
}, grid_cells[:])
```

### Subimage, PBO Unpack, Framebuffer Copy & Resize

```odin
// CPU partial upload:
_ = oregl.texture_subimage(ctx, albedo, patch_bytes, x = 32, y = 32, w = 64, h = 64)

// GPU-to-texture upload from a PIXEL_UNPACK_BUFFER:
_ = oregl.texture_subimage_from_buffer(ctx, albedo, unpack_pbo, byte_offset = 0, x = 0, y = 0, w = 512, h = 512)

// Copy directly from an FBO (supports 2D, Cube face, or 3D/2D-Array dst_z slice):
_ = oregl.texture_copy_from_framebuffer(ctx, tex_2d, src_fbo = my_fbo, src_x = 0, src_y = 0, w = 256, h = 256)
_ = oregl.texture_copy_from_framebuffer(ctx, tex_3d, src_fbo = my_fbo, w = 64, h = 64, dst_z = slice_idx)

// Resize & regenerate mipmaps:
_ = oregl.texture_resize(ctx, dynamic_tex, 1024, 1024)
_ = oregl.texture_generate_mipmaps(ctx, albedo)
tw, th, td := oregl.texture_dimensions(ctx, grid_3d)
```

### Hardware Sampler Objects (incl. Shadow PCF Compare)

```odin
shadow_sampler, _ := oregl.sampler_create(ctx, oregl.Sampler_Desc{
    min_filter   = .Linear,
    mag_filter   = .Linear,
    wrap_s       = .Clamp_To_Edge,
    wrap_t       = .Clamp_To_Edge,
    compare_mode = true,
    compare_func = .Lequal,
})
defer oregl.sampler_destroy(ctx, shadow_sampler)

// Bind sampler alongside texture in any Uniform_Binding:
u := [1]oregl.Uniform_Binding{
    {name = "u_shadow_map", value = shadow_depth_tex, sampler = shadow_sampler},
}
```

---

## 5. Renderbuffers & Framebuffers

### Mixed-Format MRT + Shared Depth Renderbuffer

```odin
fmts := [3]oregl.Texture_Format{.RGBA32F, .RGBA16F, .RGBA8}
gbuf, _ := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
    width         = w,
    height        = h,
    color_formats = fmts[:],
    color_filter  = .Nearest,
    color_wrap    = .Clamp_To_Edge,
    depth         = true,
    depth_format  = .Depth24,
})
defer oregl.framebuffer_destroy(ctx, gbuf)

pos_tex   := oregl.framebuffer_color_texture(ctx, gbuf, 0)
norm_tex  := oregl.framebuffer_color_texture(ctx, gbuf, 1)
depth_rb  := oregl.framebuffer_depth_renderbuffer(ctx, gbuf)

// Forward pass sharing the exact same depth renderbuffer:
fwd_fbo, _ := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
    width            = w,
    height           = h,
    color_format     = .RGBA16F,
    depth_attachment = {renderbuffer = depth_rb},
})

// Resize both cleanly when resolution changes:
_ = oregl.framebuffer_resize(ctx, gbuf, new_w, new_h)
_ = oregl.framebuffer_resize(ctx, fwd_fbo, new_w, new_h)
```

### Depth-Texture Shadow Map & Cubemap Framebuffer

```odin
shadow_fbo, _ := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
    width         = 1024,
    height        = 1024,
    no_color      = true,
    depth         = true,
    depth_texture = true,
    depth_format  = .Depth24,
})
shadow_tex := oregl.framebuffer_depth_texture(ctx, shadow_fbo)

cube_fbo, _ := oregl.framebuffer_cube_create(ctx, oregl.Framebuffer_Cube_Desc{
    radius       = 256,
    color_format = .RGBA16F,
    depth        = true,
})
defer oregl.framebuffer_cube_destroy(ctx, cube_fbo)

oregl.framebuffer_cube_clear(ctx, cube_fbo, oregl.Clear_Options{
    color = [4]f32{0, 0, 0, 1},
    depth = f32(1.0),
})
for face in 0 ..< 6 {
    face_fb := oregl.framebuffer_cube_face(ctx, cube_fbo, face)
    _ = oregl.draw(ctx, scene_cmd, {state = oregl.State_Overrides{framebuffer = face_fb}})
}
env_tex := oregl.framebuffer_cube_color_texture(ctx, cube_fbo, 0)
```

---

## 6. Commands, Scopes & State

### Command Creation (`defines`, `attrib_locations`, `State_Overrides`)

```odin
defs := [1]oregl.Shader_Define{{name = "ENABLE_FOG", value = "1"}}
locs := [2]oregl.Attrib_Location_Binding{{name = "a_pos", location = 0}, {name = "a_uv", location = 1}}

cmd, _ := oregl.command_create(ctx, oregl.Command_Desc{
    vert             = VERT_SRC,
    frag             = FRAG_SRC,
    defines          = defs[:],
    attrib_locations = locs[:],
    vao              = mesh_vao,
    ubos             = {{block_name = "CameraBlock", buffer = cam_ubo}},
    uniforms         = {{name = "u_albedo", value = albedo_tex}},
    state = oregl.State_Overrides{
        depth = oregl.depth_state(enable = true, mask = true, func = .Less),
        cull  = oregl.cull_state(enable = true, face = .Back),
        blend = oregl.blend_disabled(),
    },
    profile = true,
})
defer oregl.command_destroy(ctx, cmd)

// Single draw with inline variadic uniforms (zero locals, zero manual array count):
_ = oregl.draw_u(ctx, cmd, {name = "u_model", value = model_mat})
// Or full by-value Draw_Args when overriding state/instances/VAO:
_ = oregl.draw(ctx, cmd, {instances = 64})
```

### Invariant-Hoisted Batching (`draw_batch` / `draw_batch_count`)

```odin
batch: [64]oregl.Draw_Args
u_store: [64][1]oregl.Uniform_Binding
for i in 0 ..< 64 {
    u_store[i][0] = {name = "u_model", value = transforms[i]}
    batch[i] = oregl.Draw_Args{uniforms = u_store[i][:]}
}
_ = oregl.draw_batch(ctx, cmd, batch[:])

// Or N identical draws:
_ = oregl.draw_batch_count(ctx, particle_cmd, 4)
```

### Scopes, `draw_scoped` & Single-Stage Shader Composition

```odin
// Parent scope supplies shared fragment shader, FBO, UBO, and raster state:
pass_scope, _ := oregl.command_create(ctx, oregl.Command_Desc{
    frag  = SHARED_GBUFFER_FRAG,
    ubos  = {{block_name = "CameraBlock", buffer = cam_ubo}},
    state = oregl.State_Overrides{
        framebuffer = gbuf,
        depth       = oregl.depth_state(enable = true, mask = true),
    },
})

// Child command supplies only the vertex stage + VAO:
static_cmd, _ := oregl.command_create(ctx, oregl.Command_Desc{
    vert = STATIC_MESH_VERT,
    vao  = static_vao,
})

if oregl.scope_begin(ctx, pass_scope) {
    defer oregl.scope_end(ctx)
    _ = oregl.draw(ctx, static_cmd)
    _ = oregl.draw_scoped_u(ctx, {name = "u_tint", value = [3]f32{1, 1, 1}}) // if scope also provided vert
}
```

### Scoped Render Passes (`pass_begin` / `pass_end`)

```odin
// MSAA color+depth pass with pass-level UBOs, per-attachment clears, automatic resolve, and debug label:
if oregl.pass_begin(ctx, oregl.Pass_Desc{
    framebuffer      = msaa_fb,
    ubos             = {{block_name = "CameraBlock", buffer = cam_ubo}},
    clear_color      = [4]f32{0.04, 0.05, 0.09, 1.0},
    clear_depth      = 1.0,
    resolve_fbo      = resolve_fb,
    resolve_depth    = true,
    invalidate_depth = true,
    debug_label      = "MainSceneMSAA",
}) {
    defer oregl.pass_end(ctx)
    _ = oregl.draw(ctx, mesh_cmd, args)
}

// Integer FBO pass (e.g., R32UI Visibility Buffer — float clear_color is rejected on integer FBOs):
if oregl.pass_begin(ctx, oregl.Pass_Desc{
    framebuffer     = vis_u32_fb,
    clear_color_u32 = [4]u32{0, 0, 0, 0},
    clear_depth     = 1.0,
    debug_label     = "VisibilityBuffer",
}) {
    defer oregl.pass_end(ctx)
    _ = oregl.draw(ctx, vis_cmd)
}
```

### Virtual Shader `#include` & Atomic Hot-Reload

```odin
// Register shared GLSL snippets once at startup:
_ = oregl.shader_register_include(ctx, "camera_ubo.glsl", `
layout(std140) uniform CameraUBO {
    mat4 u_view_proj;
    vec4 u_cam_pos;
};
`)

// Atomic single-command hot-reload (keeps previous shader & VAO intact if compilation fails):
if !oregl.command_reload_shader(ctx, mesh_cmd, frag = updated_frag_src) {
    fmt.eprintln("Shader reload failed:", ctx.last_error)
}

// Update a shared #include and reload every command (including single-stage scope commands) using #include:
_ = oregl.shader_register_include(ctx, "camera_ubo.glsl", updated_camera_glsl)
reloaded, failed := oregl.shader_reload_all_using_includes(ctx)
```

### Shader Workflows: Without `tools/shdc` (Manual) vs. With `tools/shdc`

`tools/shdc` is completely optional. All 4 patterns below work with `package oregl` alone (no build-time codegen step):

#### 1. Without `tools/shdc` — Inline GLSL Strings, `draw_u` & `uniform_sampler`

```odin
VERT :: `#version 300 es
layout(location = 0) in vec2 a_pos;
out vec2 v_uv;
void main() {
    v_uv = a_pos * 0.5 + 0.5;
    gl_Position = vec4(a_pos, 0.0, 1.0);
}
`

FRAG :: `#version 300 es
precision highp float;
in vec2 v_uv;
uniform sampler2D u_albedo;
uniform sampler2D u_scene;
uniform float u_exposure;
uniform mat4x3 u_bones[2];
uniform bvec2 u_flags[2];
out vec4 o_color;
void main() {
    vec3 c = texture(u_albedo, v_uv).rgb + texture(u_scene, v_uv).rgb;
    float s = u_flags[0].x ? u_bones[0][0][0] : 1.0;
    o_color = vec4(c * u_exposure * s, 1.0);
}
`

cmd, _ := oregl.command_create(ctx, oregl.Command_Desc{
    vert     = VERT,
    frag     = FRAG,
    vao      = quad_vao,
    uniforms = {
        oregl.uniform_sampler("u_albedo", {source = albedo_tex, sampler = linear_sampler}),
    },
    label    = "composite",
})
defer oregl.command_destroy(ctx, cmd)

// Per-frame draw with variadic draw_u (works directly with Texture_Handle, Framebuffer_Handle, or Framebuffer_Cube_Handle):
bones := [2]matrix[3, 4]f32{}
flags := [2][2]bool{{true, false}, {false, true}}
_ = oregl.draw_u(ctx, cmd,
    oregl.uniform_sampler("u_scene", {source = hdr_fbo}),
    {name = "u_exposure", value = f32(1.25)},
    {name = "u_bones",    value = bones[:]},
    {name = "u_flags",    value = flags[:]},
)
```

#### 2. Without `tools/shdc` — Real `.vert`/`.frag`/`.glsl` Files via `#load` & Manual `std140` UBO

```odin
INC_COMMON :: #load("shaders/common.glsl", string)
VERT_MESH  :: #load("shaders/mesh.vert", string)
FRAG_MESH  :: #load("shaders/mesh.frag", string)

// Match GLSL std140 manually with #align(16) and compile-time layout assertions:
Camera_UBO :: struct #align(16) {
    view_proj: matrix[4, 4]f32,
    cam_pos:   [3]f32,
    _pad0:     f32,
}
#assert(size_of(Camera_UBO) == 80)
#assert(offset_of(Camera_UBO, cam_pos) == 64)

_ = oregl.shader_register_include(ctx, "common.glsl", INC_COMMON)
defer oregl.shader_unregister_include(ctx, "common.glsl")

cam := Camera_UBO{view_proj = vp_mat, cam_pos = eye}
cam_buf, _ := oregl.buffer_create_value(ctx, &cam, .Uniform, .Dynamic_Draw, label = "CameraBlock")
defer oregl.buffer_destroy(ctx, cam_buf)

mesh_cmd, _ := oregl.command_create(ctx, oregl.Command_Desc{
    vert = VERT_MESH,
    frag = FRAG_MESH,
    vao  = mesh_vao,
    ubos = {{block_name = "CameraBlock", buffer = cam_buf}},
})
defer oregl.command_destroy(ctx, mesh_cmd)

// Update UBO in place each frame (or stream via transient_alloc_ubo):
_ = oregl.buffer_subdata_value(ctx, cam_buf, &cam)
_ = oregl.draw(ctx, mesh_cmd)
```

#### 3. Without `tools/shdc` — Manual `Shader_Watcher`, Reload Callbacks & Global Defines

```odin
on_reload :: proc(ctx: ^oregl.Context, ev: oregl.Shader_Reload_Event, user_data: rawptr) {
    if !ev.ok {
        fmt.eprintfln("shader reload failed [%s]: %s", ev.label, ev.error_msg)
    }
}

watcher := oregl.shader_watcher_init(ctx, poll_interval_s = 0.25)
defer oregl.shader_watcher_destroy(&watcher)

oregl.shader_watcher_set_base_dir(&watcher, "my_app/shaders")
oregl.shader_watcher_set_callback(&watcher, on_reload)
_ = oregl.shader_watcher_watch_includes_dir(&watcher)
_ = oregl.shader_watcher_watch_batch(&watcher, {
    {command = mesh_cmd, vert_path = "mesh.vert", frag_path = "mesh.frag"},
    {compute_pass = sim_pass, frag_path = "sim.frag"},
    {tf = &particle_tf, vert_path = "particle_tf.vert"},
})

// Toggle context-wide GLSL #define variants across all live programs atomically:
_ = oregl.shader_set_global_define(ctx, "DEBUG_NORMALS", "1")
reloaded, failed := oregl.shader_reload_all_programs(ctx)
```

#### 4. Without `tools/shdc` — Manual GPGPU (`Compute_Pass` & `TF_Ping_Pong`)

```odin
sim_pass, _ := oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
    frag  = #load("shaders/sim.frag", string),
    label = "sim",
})
defer oregl.compute_pass_destroy(ctx, &sim_pass)

_ = oregl.compute_pass_step(ctx, sim_pass, &pp, "u_state", {
    {name = "u_texel", value = [2]f32{1.0 / f32(w), 1.0 / f32(h)}},
    {name = "u_dt",    value = f32(dt)},
})

tf, _ := oregl.tf_ping_pong_create(ctx, oregl.TF_Ping_Pong_Desc{
    vert       = #load("shaders/particle_tf.vert", string),
    varyings   = {"v_pos", "v_vel"},
    count      = 512,
    stride     = size_of(Particle),
    attributes = particle_attrs[:],
})
defer oregl.tf_ping_pong_destroy(ctx, &tf)
_ = oregl.tf_ping_pong_step(ctx, &tf, {{name = "u_dt", value = f32(dt)}})
```

#### 5. Same Setup With `tools/shdc` (`.\build.ps1 shdc`)

Compare how `shaders_gen.odin` replaces manual `#load` constants, `std140` padding, raw uniform/varying strings, and watcher path literals with compile-time checked equivalents:

```odin
shdc_register_includes(ctx)
defer shdc_unregister_includes(ctx)

// Generated #align(16) std140 UBO + compile-time #assert(size_of/offset_of):
cam := CameraBlock_UBO{view_proj = vp_mat, cam_pos = {eye.x, eye.y, eye.z}}
cam_buf, _ := oregl.buffer_create_value(ctx, &cam, .Uniform, .Dynamic_Draw)

// Same zero-alloc mesh_bindings(...) works for static subsets, dynamic subsets, and compute_pass_step:
static_u := mesh_bindings({u_albedo = {source = albedo_tex, sampler = linear_sampler}})
mesh_cmd, _ := oregl.command_create(ctx, oregl.Command_Desc{
    vert     = SHDC_VERT_MESH,
    frag     = SHDC_FRAG_MESH,
    vao      = mesh_vao,
    ubos     = {{block_name = UB_CAMERA_BLOCK, buffer = cam_buf}},
    uniforms = static_u[:],
})

dyn_u := mesh_bindings({u_scene = {source = hdr_fbo}, u_exposure = f32(1.25)})
_ = oregl.draw(ctx, mesh_cmd, {uniforms = dyn_u[:]})

sim_u := sim_bindings({u_texel = {1.0 / f32(w), 1.0 / f32(h)}, u_dt = f32(dt)})
_ = oregl.compute_pass_step(ctx, sim_pass, &pp, U_SIM_U_STATE, sim_u[:])

tf_varyings := TF_PARTICLE_TF_VARYINGS
tf, _ := oregl.tf_ping_pong_create(ctx, oregl.TF_Ping_Pong_Desc{
    vert       = SHDC_VERT_PARTICLE_TF,
    varyings   = tf_varyings[:],
    count      = 512,
    stride     = size_of(Particle),
    attributes = particle_attrs[:],
})

oregl.shader_watcher_set_base_dir(&watcher, SHDC_SHADER_DIR)
_ = oregl.shader_watcher_watch_batch(&watcher, {
    shdc_watch_mesh(mesh_cmd),
    shdc_watch_sim(sim_pass),
    shdc_watch_particle_tf(&tf),
})
```

---

## 7. GPGPU Primitives

### 2D / MRT `Ping_Pong` + `Compute_Pass`

```odin
pp, _ := oregl.ping_pong_create(ctx, oregl.Ping_Pong_Desc{
    width = 256, height = 256, format = .RGBA32F, filter = .Nearest, wrap = .Repeat,
})
defer oregl.ping_pong_destroy(ctx, &pp)

_ = oregl.ping_pong_upload_slice(ctx, &pp, init_data[:])

pass, _ := oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{frag = SIM_FRAG})
defer oregl.compute_pass_destroy(ctx, &pass)

// Single-target step (binds read texture to "u_state", renders to write FBO, swaps):
_ = oregl.compute_pass_step(ctx, pass, &pp, "u_state", extra_uniforms[:])

// Or MRT step:
mrt_names := [2]string{"u_vel", "u_pressure"}
_ = oregl.compute_pass_step_mrt(ctx, mrt_pass, &mrt_pp, mrt_names[:], extra_uniforms[:])

// Present a fullscreen Compute_Pass directly to the default screen framebuffer:
_ = oregl.compute_pass_present(ctx, display_pass, {{name = "u_field", value = result_tex}})
```

### 3D Volumetric `Ping_Pong_3D`

```odin
pp3d, _ := oregl.ping_pong_3d_create(ctx, oregl.Ping_Pong_3D_Desc{
    width = 32, height = 32, depth = 32, target = .Tex_3D, format = .RGBA16F, filter = .Linear, wrap = .Clamp_To_Edge,
})
defer oregl.ping_pong_3d_destroy(ctx, &pp3d)

_ = oregl.compute_pass_step_3d(ctx, pass3d, &pp3d, "u_state", "u_layer", extra_uniforms[:])
vol_tex := oregl.ping_pong_3d_read_texture(&pp3d)
```

### `Reduction_Pyramid`

```odin
red, _ := oregl.reduction_create(ctx, 256, 256, op = .Sum, format = .RGBA32F)
defer oregl.reduction_destroy(ctx, &red)

// Blocking CPU result:
sum_rgba, ok := oregl.reduction_run(ctx, &red, result_tex)

// Or zero-stall GPU-only reduction (consume via texture or Async_Readback):
if res_fbo, rok := oregl.reduction_run_gpu(ctx, &red, result_tex); rok {
    res_tex := oregl.reduction_result_texture(ctx, &red)
    _ = oregl.async_readback_begin(ctx, &sum_rb, res_fbo)
    _ = res_tex
}
```

### `TF_Ping_Pong` (Interleaved, Separate SOA & Live Reload)

```odin
tf, _ := oregl.tf_ping_pong_create(ctx, oregl.TF_Ping_Pong_Desc{
    vert           = PARTICLE_TF_VERT,
    varyings       = {"v_pos", "v_vel"},
    attributes     = particle_attrs[:],
    element_count  = 1024,
    element_stride = size_of(Particle),
    initial_data   = slice.to_bytes(init_particles[:]),
    mode           = .Interleaved, // or .Separate with separate_strides + separate_initial_data
})
defer oregl.tf_ping_pong_destroy(ctx, &tf)

_ = oregl.tf_ping_pong_step(ctx, &tf, step_uniforms[:])
latest_vbo := oregl.tf_ping_pong_read_buffer(&tf)
latest_vao := oregl.tf_ping_pong_read_vao(&tf)

// Atomic hot-reload (pass vert = "" to re-expand updated #include files):
_ = oregl.tf_ping_pong_reload_shader(ctx, &tf, updated_tf_vert)
```

### Non-Blocking `Async_Readback`

```odin
rb, _ := oregl.async_readback_create(ctx, 64, 64, .RGBA32F)
defer oregl.async_readback_destroy(ctx, &rb)

// Each frame (zero stall, typed slice + ring capacity check):
if oregl.async_readback_poll_slice(ctx, &rb, dst_floats[:]) {
    // Previous frame's pixels are ready in dst_floats with zero stall
}
if oregl.async_readback_can_begin(&rb) {
    _ = oregl.async_readback_begin(ctx, &rb, sim_fbo, attachment = 0)
}
```

### `Scatter_Pass` (`GL_POINTS` Scatter & Emulated Float Atomics)

```odin
sc, _ := oregl.scatter_pass_create(ctx, oregl.Scatter_Pass_Desc{
    vert = HISTOGRAM_SCATTER_VERT, // emits NDC texel center, gl_PointSize = 1.0, out vec4 v_value
    op   = .Add,                   // .Overwrite, .Add, .Min, or .Max
})
defer oregl.scatter_pass_destroy(ctx, &sc)

// Scatter from texture via gl_VertexID (or pass vao = oregl.tf_ping_pong_read_vao(&tf)):
_ = oregl.scatter_pass_dispatch(ctx, sc, histogram_fbo, point_count = 65536, uniforms = u[:], clear_first = true)
```

### `Prefix_Scan` (Hillis-Steele Parallel Inclusive Prefix Sum)

```odin
scan, _ := oregl.prefix_scan_create(ctx, width = 256, height = 256, format = .R32F)
defer oregl.prefix_scan_destroy(ctx, &scan)

scanned_tex, ok := oregl.prefix_scan_run(ctx, &scan, predicate_tex)
// Read back total count from bottom-right texel (width - 1, height - 1) without stalling:
_ = oregl.async_readback_begin(ctx, &count_rb, oregl.prefix_scan_result_fbo(&scan), 0, 255, 255)
```

---

## 8. Fence Sync, Queries & Timers

### `Fence_Sync`

```odin
fence := oregl.fence_create(ctx)
defer oregl.fence_destroy(ctx, fence)

// Non-blocking poll (required on WebGL2, safe on Desktop GL):
if oregl.fence_is_signaled(ctx, fence) {
    // GPU has passed fence point
}

// Desktop GL blocking wait (non-blocking poll on WebGL2):
done := oregl.fence_wait(ctx, fence, timeout_ns = 10_000_000)
```

### Hardware Queries (`Query_Handle`)

```odin
q, _ := oregl.query_create(ctx, .Any_Samples_Passed) // or .Transform_Feedback_Primitives_Written, .Time_Elapsed
defer oregl.query_destroy(ctx, q)

// Poll previous frame's in-flight query without stalling:
if oregl.query_is_pending(ctx, q) && oregl.query_result_available(ctx, q) {
    if val, ok := oregl.query_result(ctx, q); ok {
        // val > 0 means samples passed (use query_result_u64 for 64-bit Time_Elapsed)
    }
}

// Issue a new query only when none is in-flight:
if !oregl.query_is_pending(ctx, q) && oregl.query_begin(ctx, q) {
    _ = oregl.draw(ctx, occluder_cmd)
    _ = oregl.query_end(ctx, q)
}
```

### Per-Command GPU + CPU Profiling

```odin
oregl.set_profiling(ctx, true)

// End of frame:
_ = oregl.poll_timers(ctx)
st := oregl.command_stats(ctx, cmd)
if st.last_gpu_time_ns > 0 {
    last_gpu_ms := f64(st.last_gpu_time_ns) / 1e6
    avg_gpu_ms  := f64(st.gpu_time_ns) / f64(st.gpu_samples) / 1e6
}
oregl.command_reset_stats(ctx, cmd)
```
