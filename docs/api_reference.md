# `oregl` API Reference

Concise reference of the public surface of `package oregl`. Every resource uses generational handles (`{id, gen}`) and reports failures via explicit `bool` returns plus diagnostics on `ctx.last_error`.

For copy-pasteable Odin usage examples matching every section below 1:1, see **[`docs/snippets.md`](snippets.md)**.

---

## 1. Context, Frame & Utilities (`oregl/oregl.odin`)

```odin
init                     :: proc(opts: Init_Options = {}, allocator := context.allocator) -> (^Context, bool)
destroy                  :: proc(ctx: ^Context)
resize                   :: proc(ctx: ^Context, width, height: i32)
begin_frame              :: proc(ctx: ^Context, dt: f64)
poll                     :: proc(ctx: ^Context)
refresh                  :: proc(ctx: ^Context)
flush                    :: proc(ctx: ^Context)
finish                   :: proc(ctx: ^Context)
get_error                :: proc(ctx: ^Context) -> GL_Enum
clear_error              :: proc(ctx: ^Context)
gl_error_string          :: proc(err: GL_Enum) -> string
check_gl_errors          :: proc(ctx: ^Context, site: string = "") -> GL_Enum
has_extension            :: proc(ctx: ^Context, name: string) -> bool
set_profiling            :: proc(ctx: ^Context, enabled: bool)
set_validation_mode      :: proc(ctx: ^Context, mode: Validation_Mode)
set_debug_callback       :: proc(ctx: ^Context, cb: Debug_Callback, user_data: rawptr = nil)
push_debug_group         :: proc(ctx: ^Context, label: string)
pop_debug_group          :: proc(ctx: ^Context)
set_context_callbacks    :: proc(ctx: ^Context, on_lost, on_restored: Context_Callback, user_data: rawptr = nil)
notify_context_lost      :: proc(ctx: ^Context)
notify_context_restored  :: proc(ctx: ^Context)
current_viewport         :: proc(ctx: ^Context) -> Rect
current_framebuffer_size :: proc(ctx: ^Context) -> (i32, i32)
```

### Handle Validity Queries

```odin
buffer_is_valid       :: proc(ctx: ^Context, h: Buffer_Handle) -> bool
elements_is_valid     :: proc(ctx: ^Context, h: Elements_Handle) -> bool
texture_is_valid      :: proc(ctx: ^Context, h: Texture_Handle) -> bool
sampler_is_valid      :: proc(ctx: ^Context, h: Sampler_Handle) -> bool
renderbuffer_is_valid :: proc(ctx: ^Context, h: Renderbuffer_Handle) -> bool
framebuffer_is_valid      :: proc(ctx: ^Context, h: Framebuffer_Handle) -> bool // false for Framebuffer_Handle{} (default backbuffer)
framebuffer_cube_is_valid :: proc(ctx: ^Context, h: Framebuffer_Cube_Handle) -> bool
vao_is_valid              :: proc(ctx: ^Context, h: VAO_Handle) -> bool
command_is_valid      :: proc(ctx: ^Context, h: Command_Handle) -> bool
query_is_valid        :: proc(ctx: ^Context, h: Query_Handle) -> bool
```

### Clear, Readback & Blit

```odin
clear                     :: proc(ctx: ^Context, opts: Clear_Options)
clear_depth_stencil       :: proc(ctx: ^Context, fb: Maybe(Framebuffer_Handle), depth: f32, stencil: i32)
clear_color_attachment_f32:: proc(ctx: ^Context, fb: Maybe(Framebuffer_Handle), attachment: i32, color: [4]f32)
clear_color_attachment_i32:: proc(ctx: ^Context, fb: Maybe(Framebuffer_Handle), attachment: i32, color: [4]i32)
clear_color_attachment_u32:: proc(ctx: ^Context, fb: Maybe(Framebuffer_Handle), attachment: i32, color: [4]u32)
framebuffer_invalidate    :: proc(ctx: ^Context, fb: Framebuffer_Handle, color: bool = false, depth: bool = true, stencil: bool = true)
read_pixels               :: proc(ctx: ^Context, opts: Read_Options, dst: []byte) -> bool
read_pixels_slice         :: proc(ctx: ^Context, opts: Read_Options, dst: []$T) -> bool
blit_framebuffer          :: proc(ctx: ^Context, opts: Blit_Options) -> bool
```

---

## 2. Buffers, Elements & Transient Ring (`oregl/buffer.odin`)

### Buffers (`Buffer_Handle`)
```odin
buffer_create        :: proc(ctx: ^Context, desc: Buffer_Desc) -> (Buffer_Handle, bool)
buffer_create_slice  :: proc(ctx: ^Context, data: []$T, target: Buffer_Target = .Array, usage: Buffer_Usage = .Static_Draw, persistent: bool = false, label: string = "") -> (Buffer_Handle, bool)
buffer_create_value  :: proc(ctx: ^Context, data: ^$T, target: Buffer_Target = .Uniform, usage: Buffer_Usage = .Dynamic_Draw, persistent: bool = false, label: string = "") -> (Buffer_Handle, bool)
buffer_update        :: proc(ctx: ^Context, handle: Buffer_Handle, data: []byte, usage: Maybe(Buffer_Usage) = nil) -> bool
buffer_update_slice  :: proc(ctx: ^Context, handle: Buffer_Handle, data: []$T, usage: Maybe(Buffer_Usage) = nil) -> bool
buffer_subdata       :: proc(ctx: ^Context, handle: Buffer_Handle, data: []byte, byte_offset: uintptr = 0) -> bool
buffer_subdata_slice :: proc(ctx: ^Context, handle: Buffer_Handle, data: []$T, byte_offset: uintptr = 0) -> bool
buffer_subdata_value :: proc(ctx: ^Context, handle: Buffer_Handle, data: ^$T, byte_offset: uintptr = 0) -> bool
buffer_copy          :: proc(ctx: ^Context, src, dst: Buffer_Handle, src_offset, dst_offset, size: int) -> bool
buffer_read          :: proc(ctx: ^Context, handle: Buffer_Handle, dst: []byte, src_offset: int = 0) -> bool
buffer_read_slice    :: proc(ctx: ^Context, handle: Buffer_Handle, dst: []$T, src_offset: int = 0) -> bool
buffer_size          :: proc(ctx: ^Context, handle: Buffer_Handle) -> int
buffer_usage         :: proc(ctx: ^Context, handle: Buffer_Handle) -> Buffer_Usage
buffer_destroy       :: proc(ctx: ^Context, handle: Buffer_Handle)
```

### Index Buffers (`Elements_Handle`)
```odin
elements_create        :: proc(ctx: ^Context, desc: Elements_Desc) -> (Elements_Handle, bool)
elements_create_u8     :: proc(ctx: ^Context, indices: []u8,  primitive: Primitive = .Triangles, usage: Buffer_Usage = .Static_Draw, persistent: bool = false, label: string = "") -> (Elements_Handle, bool)
elements_create_u16    :: proc(ctx: ^Context, indices: []u16, primitive: Primitive = .Triangles, usage: Buffer_Usage = .Static_Draw, persistent: bool = false, label: string = "") -> (Elements_Handle, bool)
elements_create_u32    :: proc(ctx: ^Context, indices: []u32, primitive: Primitive = .Triangles, usage: Buffer_Usage = .Static_Draw, persistent: bool = false, label: string = "") -> (Elements_Handle, bool)
elements_update        :: proc(ctx: ^Context, handle: Elements_Handle, data: []byte, count: i32 = -1, primitive: Maybe(Primitive) = nil, usage: Maybe(Buffer_Usage) = nil) -> bool
elements_update_slice  :: proc(ctx: ^Context, handle: Elements_Handle, indices: []$T, primitive: Maybe(Primitive) = nil, usage: Maybe(Buffer_Usage) = nil) -> bool
elements_subdata       :: proc(ctx: ^Context, handle: Elements_Handle, data: []byte, byte_offset: uintptr = 0) -> bool
elements_subdata_slice :: proc(ctx: ^Context, handle: Elements_Handle, indices: []$T, byte_offset: uintptr = 0) -> bool
elements_count         :: proc(ctx: ^Context, handle: Elements_Handle) -> i32
elements_size          :: proc(ctx: ^Context, handle: Elements_Handle) -> int
elements_destroy       :: proc(ctx: ^Context, handle: Elements_Handle)
```

### Streaming Ring (`Transient_Buffer`)
```odin
transient_buffer_create   :: proc(ctx: ^Context, capacity_bytes: int, target: Buffer_Target = .Array) -> (Transient_Buffer, bool)
transient_alloc           :: proc(ctx: ^Context, tb: ^Transient_Buffer, data: []byte, align: int = 16) -> (Buffer_Handle, uintptr, bool)
transient_alloc_slice     :: proc(ctx: ^Context, tb: ^Transient_Buffer, data: []$T, align: int = 16) -> (Buffer_Handle, uintptr, bool)
transient_alloc_ubo       :: proc(ctx: ^Context, tb: ^Transient_Buffer, block_name: string, data: ^$T) -> (UBO_Binding, bool)
transient_alloc_ubo_bytes :: proc(ctx: ^Context, tb: ^Transient_Buffer, block_name: string, data: []byte) -> (UBO_Binding, bool)
transient_reset           :: proc(ctx: ^Context, tb: ^Transient_Buffer)
transient_destroy         :: proc(ctx: ^Context, tb: ^Transient_Buffer)
```

---

## 3. Vertex Array Objects (`oregl/vao.odin`)

```odin
vao_create             :: proc(ctx: ^Context, desc: VAO_Desc) -> (VAO_Handle, bool)
vao_update             :: proc(ctx: ^Context, handle: VAO_Handle, desc: VAO_Desc) -> bool
vao_destroy            :: proc(ctx: ^Context, handle: VAO_Handle)
attributes_from_struct :: proc($T: typeid, buffer: Buffer_Handle, start_location: i32 = 0, divisor: u32 = 0, base_offset: uintptr = 0, allocator := context.temp_allocator) -> ([]Attribute_Desc, bool)
```

`Attribute_Desc` fields: `name`, `location`, `buffer`, `size`, `type`, `normalized`, `integer`, `stride`, `offset`, `divisor`, `matrix_cols` (`2..4`), `constant` (`Maybe([4]f32)`). `attributes_from_struct` supports float/integer scalars, typed `enum`/`bit_set` fields, `[1..4]` arrays, tightly-packed column-major `matrix[2..4, 2..4]f32`, and `` `oregl:"skip"` `` / `` `oregl:"-"` `` padding tags.

---

## 4. Textures & Samplers (`oregl/texture.odin`)

```odin
texture_create                :: proc(ctx: ^Context, desc: Texture_Desc) -> (Texture_Handle, bool)
texture_create_slice          :: proc(ctx: ^Context, desc: Texture_Desc, data: []$T) -> (Texture_Handle, bool)
texture_update                :: proc(ctx: ^Context, handle: Texture_Handle, desc: Texture_Desc) -> bool
texture_subimage              :: proc(ctx: ^Context, handle: Texture_Handle, data: []byte, x: i32 = 0, y: i32 = 0, w: i32 = 0, h: i32 = 0, z: i32 = 0, d: i32 = 1, level: i32 = 0, face: i32 = 0) -> bool
texture_subimage_slice        :: proc(ctx: ^Context, handle: Texture_Handle, data: []$T, x: i32 = 0, y: i32 = 0, w: i32 = 0, h: i32 = 0, z: i32 = 0, d: i32 = 1, level: i32 = 0, face: i32 = 0) -> bool
texture_subimage_from_buffer  :: proc(ctx: ^Context, handle: Texture_Handle, buf: Buffer_Handle, byte_offset: uintptr = 0, x: i32 = 0, y: i32 = 0, w: i32 = 0, h: i32 = 0, z: i32 = 0, d: i32 = 1, level: i32 = 0, face: i32 = 0, image_size: int = 0) -> bool
texture_copy_from_framebuffer :: proc(ctx: ^Context, handle: Texture_Handle, src_fbo: Maybe(Framebuffer_Handle) = nil, src_x: i32 = 0, src_y: i32 = 0, w: i32 = 0, h: i32 = 0, dst_x: i32 = 0, dst_y: i32 = 0, level: i32 = 0, face: i32 = 0, dst_z: i32 = 0) -> bool
texture_resize                :: proc(ctx: ^Context, handle: Texture_Handle, width, height: i32, depth: i32 = 1) -> bool
texture_generate_mipmaps      :: proc(ctx: ^Context, handle: Texture_Handle) -> bool
texture_size                  :: proc(ctx: ^Context, handle: Texture_Handle) -> (i32, i32)
texture_dimensions            :: proc(ctx: ^Context, handle: Texture_Handle) -> (i32, i32, i32)
texture_destroy               :: proc(ctx: ^Context, handle: Texture_Handle)

sampler_create                :: proc(ctx: ^Context, desc: Sampler_Desc) -> (Sampler_Handle, bool)
sampler_update                :: proc(ctx: ^Context, handle: Sampler_Handle, desc: Sampler_Desc) -> bool
sampler_destroy               :: proc(ctx: ^Context, handle: Sampler_Handle)
```

Supported `Texture_Target`: `.Tex_2D`, `.Tex_Cube`, `.Tex_2D_Array`, `.Tex_3D`.
Supported `Texture_Format`:
- Normalized: `.RGBA8`, `.RGB8`, `.RG8`, `.R8`, `.SRGB8_Alpha8`
- Float / Half-float: `.R16F`, `.RG16F`, `.RGBA16F`, `.R32F`, `.RG32F`, `.RGBA32F`, `.R11F_G11F_B10F`
- Integer: `.R32I`, `.RG32I`, `.RGBA32I`, `.R32UI`, `.RG32UI`, `.RGBA32UI`, `.RGBA8UI`, `.RGBA16UI`
- Depth / Stencil: `.Depth16`, `.Depth24`, `.Depth32F`, `.Depth24_Stencil8`, `.Stencil8`
- Compressed: `.ETC2_RGB8`, `.ETC2_RGBA8`, `.BC1_RGB`, `.BC1_RGBA`, `.BC3_RGBA`, `.ASTC_4x4`

---

## 5. Renderbuffers & Framebuffers (`oregl/framebuffer.odin`)

```odin
renderbuffer_create             :: proc(ctx: ^Context, desc: Renderbuffer_Desc) -> (Renderbuffer_Handle, bool)
renderbuffer_update             :: proc(ctx: ^Context, handle: Renderbuffer_Handle, desc: Renderbuffer_Desc) -> bool
renderbuffer_resize             :: proc(ctx: ^Context, handle: Renderbuffer_Handle, width, height: i32) -> bool
renderbuffer_size               :: proc(ctx: ^Context, handle: Renderbuffer_Handle) -> (i32, i32)
renderbuffer_destroy            :: proc(ctx: ^Context, handle: Renderbuffer_Handle)

framebuffer_create              :: proc(ctx: ^Context, desc: Framebuffer_Desc) -> (Framebuffer_Handle, bool)
framebuffer_update              :: proc(ctx: ^Context, fb: Framebuffer_Handle, desc: Framebuffer_Desc) -> bool
framebuffer_resize              :: proc(ctx: ^Context, fb: Framebuffer_Handle, width, height: i32) -> bool
framebuffer_size                :: proc(ctx: ^Context, fb: Framebuffer_Handle) -> (i32, i32)
framebuffer_color_texture       :: proc(ctx: ^Context, fb: Framebuffer_Handle, index: int = 0) -> Texture_Handle
framebuffer_generate_mipmaps    :: proc(ctx: ^Context, fb: Framebuffer_Handle, attachment: int = 0) -> bool
framebuffer_depth_texture       :: proc(ctx: ^Context, fb: Framebuffer_Handle) -> Texture_Handle
framebuffer_depth_renderbuffer  :: proc(ctx: ^Context, fb: Framebuffer_Handle) -> Renderbuffer_Handle
framebuffer_destroy             :: proc(ctx: ^Context, fb: Framebuffer_Handle)
format_is_color_renderable      :: proc(ctx: ^Context, fmt: Texture_Format) -> bool
choose_color_format             :: proc(ctx: ^Context, candidates: ..Texture_Format) -> (Texture_Format, bool)

framebuffer_cube_create         :: proc(ctx: ^Context, desc: Framebuffer_Cube_Desc) -> (Framebuffer_Cube_Handle, bool)
framebuffer_cube_update         :: proc(ctx: ^Context, cube: Framebuffer_Cube_Handle, desc: Framebuffer_Cube_Desc) -> bool
framebuffer_cube_resize         :: proc(ctx: ^Context, cube: Framebuffer_Cube_Handle, radius: i32) -> bool
framebuffer_cube_radius         :: proc(ctx: ^Context, cube: Framebuffer_Cube_Handle) -> i32
framebuffer_cube_face           :: proc(ctx: ^Context, cube: Framebuffer_Cube_Handle, face: int) -> Framebuffer_Handle
framebuffer_cube_color_texture  :: proc(ctx: ^Context, cube: Framebuffer_Cube_Handle, index: int = 0) -> Texture_Handle
framebuffer_cube_clear          :: proc(ctx: ^Context, cube: Framebuffer_Cube_Handle, opts: Clear_Options)
framebuffer_cube_destroy        :: proc(ctx: ^Context, cube: Framebuffer_Cube_Handle)
```

---

## 6. Commands, Render Passes, Shader Includes & State (`oregl/command.odin`, `oregl/shader.odin`, `oregl/state.odin`)

```odin
command_create                   :: proc(ctx: ^Context, desc: Command_Desc) -> (Command_Handle, bool)
command_reload_shader            :: proc(ctx: ^Context, handle: Command_Handle, vert: string = "", frag: string = "", defines: []Shader_Define = nil, replace_defines: bool = false) -> bool
command_destroy                  :: proc(ctx: ^Context, handle: Command_Handle)
command_stats                    :: proc(ctx: ^Context, handle: Command_Handle) -> Command_Stats
command_reset_stats              :: proc(ctx: ^Context, handle: Command_Handle)

shader_register_include          :: proc(ctx: ^Context, name: string, source: string) -> bool
shader_unregister_include        :: proc(ctx: ^Context, name: string)
shader_clear_includes            :: proc(ctx: ^Context)
shader_set_global_define         :: proc(ctx: ^Context, name: string, value: string = "") -> bool
shader_unset_global_define       :: proc(ctx: ^Context, name: string) -> bool
shader_clear_global_defines      :: proc(ctx: ^Context)
shader_reload_all_using_includes :: proc(ctx: ^Context) -> (reloaded: int, failed: int)
shader_reload_all_programs       :: proc(ctx: ^Context) -> (reloaded: int, failed: int)
prepare_shader_source            :: proc(src: string, backend_kind: Backend_Kind, allocator: runtime.Allocator, defines: []Shader_Define = nil) -> string
default_pipeline_state           :: proc(width, height: i32) -> Pipeline_State

// Live Disk Shader Hot-Reload Watcher (oregl/shader_watch.odin [!js] / oregl/shader_watch_js.odin [js no-op])
shader_watcher_init               :: proc(ctx: ^Context, poll_interval_s: f64 = 0.25) -> Shader_Watcher
shader_watcher_destroy            :: proc(w: ^Shader_Watcher)
shader_watcher_set_base_dir       :: proc(w: ^Shader_Watcher, base_dir: string)
shader_watcher_set_callback       :: proc(w: ^Shader_Watcher, cb: Shader_Reload_Callback, user_data: rawptr = nil)
shader_watcher_watch_include      :: proc(w: ^Shader_Watcher, name, path: string) -> bool
shader_watcher_watch_includes_dir :: proc(w: ^Shader_Watcher, dir: string = "", ext: string = ".glsl", register_now: bool = false) -> int
shader_watcher_watch_command      :: proc(w: ^Shader_Watcher, cmd: Command_Handle, vert_path: string = "", frag_path: string = "") -> bool
shader_watcher_watch_compute_pass :: proc(w: ^Shader_Watcher, pass: Compute_Pass, frag_path: string) -> bool
shader_watcher_watch_scatter_pass :: proc(w: ^Shader_Watcher, pass: Scatter_Pass, vert_path: string, frag_path: string = "") -> bool
shader_watcher_watch_tf           :: proc(w: ^Shader_Watcher, tf: ^TF_Ping_Pong, vert_path: string) -> bool
shader_watcher_watch_batch        :: proc(w: ^Shader_Watcher, entries: []Shader_Watch_Entry) -> int
shader_watcher_poll               :: proc(w: ^Shader_Watcher, dt: f64) -> (reloaded: int, failed: int)

draw                             :: proc(ctx: ^Context, handle: Command_Handle, args: Draw_Args = {}) -> bool
draw_u                           :: proc(ctx: ^Context, handle: Command_Handle, uniforms: ..Uniform_Binding) -> bool
draw_scoped                      :: proc(ctx: ^Context, args: Draw_Args = {}) -> bool
draw_scoped_u                    :: proc(ctx: ^Context, uniforms: ..Uniform_Binding) -> bool
draw_batch                       :: proc(ctx: ^Context, handle: Command_Handle, items: []Draw_Args) -> bool
draw_batch_count                 :: proc(ctx: ^Context, handle: Command_Handle, count: int) -> bool

scope_begin                      :: proc(ctx: ^Context, handle: Command_Handle, args: Draw_Args = {}) -> bool
scope_end                        :: proc(ctx: ^Context)
scope_call                       :: proc(ctx: ^Context, handle: Command_Handle, args: Draw_Args, user_data: rawptr, body: proc(ctx: ^Context, user_data: rawptr)) -> bool

pass_begin                       :: proc(ctx: ^Context, desc: Pass_Desc) -> bool
pass_end                         :: proc(ctx: ^Context)
```

State builders: `depth_state`, `blend_state`, `blend_disabled`, `blend_alpha`, `blend_additive`, `blend_additive_one`, `blend_premultiplied`, `cull_state`, `scissor_state`, `viewport_state`, `viewport_full_fb`, `polygon_offset_state`, `sample_state`, `stencil_state`.

---

## 7. GPGPU Primitives (`oregl/gpgpu.odin`)

```odin
// 2D / MRT Ping-Pong
ping_pong_create       :: proc(ctx: ^Context, desc: Ping_Pong_Desc) -> (Ping_Pong, bool)
ping_pong_read_fbo     :: proc(pp: ^Ping_Pong) -> Framebuffer_Handle
ping_pong_write_fbo    :: proc(pp: ^Ping_Pong) -> Framebuffer_Handle
ping_pong_read_texture :: proc(ctx: ^Context, pp: ^Ping_Pong, attachment: int = 0) -> Texture_Handle
ping_pong_write_texture:: proc(ctx: ^Context, pp: ^Ping_Pong, attachment: int = 0) -> Texture_Handle
ping_pong_swap         :: proc(pp: ^Ping_Pong)
ping_pong_upload       :: proc(ctx: ^Context, pp: ^Ping_Pong, data: []byte, attachment: int = 0) -> bool
ping_pong_upload_slice :: proc(ctx: ^Context, pp: ^Ping_Pong, data: []$T, attachment: int = 0) -> bool
ping_pong_clear        :: proc(ctx: ^Context, pp: ^Ping_Pong, color: [4]f32)
ping_pong_resize       :: proc(ctx: ^Context, pp: ^Ping_Pong, width, height: i32) -> bool
ping_pong_readback       :: proc(ctx: ^Context, pp: ^Ping_Pong, dst: []byte, attachment: int = 0) -> bool
ping_pong_readback_slice :: proc(ctx: ^Context, pp: ^Ping_Pong, dst: []$T, attachment: int = 0) -> bool
ping_pong_readback_f32   :: proc(ctx: ^Context, pp: ^Ping_Pong, dst: []f32, attachment: int = 0) -> bool
ping_pong_destroy        :: proc(ctx: ^Context, pp: ^Ping_Pong)

// Compute Pass
compute_pass_create        :: proc(ctx: ^Context, desc: Compute_Pass_Desc) -> (Compute_Pass, bool)
compute_pass_is_valid      :: proc(ctx: ^Context, pass: Compute_Pass) -> bool
compute_pass_stats         :: proc(ctx: ^Context, pass: Compute_Pass) -> Command_Stats
compute_pass_reload_shader :: proc(ctx: ^Context, pass: Compute_Pass, frag: string = "", defines: []Shader_Define = nil, replace_defines: bool = false) -> bool
compute_pass_dispatch      :: proc(ctx: ^Context, pass: Compute_Pass, dst_fbo: Framebuffer_Handle, uniforms: []Uniform_Binding = nil, ubos: []UBO_Binding = nil) -> bool
compute_pass_present       :: proc(ctx: ^Context, pass: Compute_Pass, uniforms: []Uniform_Binding = nil, ubos: []UBO_Binding = nil, viewport: Maybe(Viewport_State) = nil) -> bool
compute_pass_step          :: proc(ctx: ^Context, pass: Compute_Pass, pp: ^Ping_Pong, state_uniform_name: string = "u_state", extra_uniforms: []Uniform_Binding = nil, ubos: []UBO_Binding = nil, sampler: Sampler_Handle = {}) -> bool
compute_pass_step_mrt      :: proc(ctx: ^Context, pass: Compute_Pass, pp: ^Ping_Pong, state_uniform_names: []string, extra_uniforms: []Uniform_Binding = nil, ubos: []UBO_Binding = nil, sampler: Sampler_Handle = {}) -> bool
compute_pass_step_3d       :: proc(ctx: ^Context, pass: Compute_Pass, pp: ^Ping_Pong_3D, state_uniform_name: string = "u_state", layer_uniform_name: string = "u_layer", extra_uniforms: []Uniform_Binding = nil, ubos: []UBO_Binding = nil, sampler: Sampler_Handle = {}) -> bool
compute_pass_destroy       :: proc(ctx: ^Context, pass: ^Compute_Pass)

// 3D / Layered Ping-Pong
ping_pong_3d_create               :: proc(ctx: ^Context, desc: Ping_Pong_3D_Desc) -> (Ping_Pong_3D, bool)
ping_pong_3d_read_texture         :: proc(pp: ^Ping_Pong_3D) -> Texture_Handle
ping_pong_3d_write_fbo            :: proc(pp: ^Ping_Pong_3D, layer: i32) -> Framebuffer_Handle
ping_pong_3d_swap                 :: proc(pp: ^Ping_Pong_3D)
ping_pong_3d_upload               :: proc(ctx: ^Context, pp: ^Ping_Pong_3D, data: []byte) -> bool
ping_pong_3d_upload_slice         :: proc(ctx: ^Context, pp: ^Ping_Pong_3D, data: []$T) -> bool
ping_pong_3d_readback_layer       :: proc(ctx: ^Context, pp: ^Ping_Pong_3D, layer: i32, dst: []byte) -> bool
ping_pong_3d_readback_layer_slice :: proc(ctx: ^Context, pp: ^Ping_Pong_3D, layer: i32, dst: []$T) -> bool
ping_pong_3d_destroy              :: proc(ctx: ^Context, pp: ^Ping_Pong_3D)

// Reduction Pyramid
reduction_create         :: proc(ctx: ^Context, width, height: i32, op: Reduction_Op = .Sum, format: Texture_Format = .RGBA32F) -> (Reduction_Pyramid, bool)
reduction_run_gpu        :: proc(ctx: ^Context, red: ^Reduction_Pyramid, input_tex: Texture_Handle) -> (Framebuffer_Handle, bool)
reduction_result_fbo     :: proc(red: ^Reduction_Pyramid) -> Framebuffer_Handle
reduction_result_texture :: proc(ctx: ^Context, red: ^Reduction_Pyramid) -> Texture_Handle
reduction_run            :: proc(ctx: ^Context, red: ^Reduction_Pyramid, input_tex: Texture_Handle) -> ([4]f32, bool)
reduction_destroy        :: proc(ctx: ^Context, red: ^Reduction_Pyramid)

// Transform Feedback Ping-Pong
tf_ping_pong_create         :: proc(ctx: ^Context, desc: TF_Ping_Pong_Desc) -> (TF_Ping_Pong, bool)
tf_ping_pong_step           :: proc(ctx: ^Context, tf: ^TF_Ping_Pong, uniforms: []Uniform_Binding = nil, ubos: []UBO_Binding = nil, count: i32 = -1) -> bool
tf_ping_pong_read_buffer    :: proc(tf: ^TF_Ping_Pong) -> Buffer_Handle
tf_ping_pong_read_buffer_at :: proc(tf: ^TF_Ping_Pong, slot: int) -> Buffer_Handle
tf_ping_pong_read_vao          :: proc(tf: ^TF_Ping_Pong) -> VAO_Handle
tf_ping_pong_upload            :: proc(ctx: ^Context, tf: ^TF_Ping_Pong, data: []byte, byte_offset: uintptr = 0) -> bool
tf_ping_pong_upload_slice      :: proc(ctx: ^Context, tf: ^TF_Ping_Pong, data: []$T, byte_offset: uintptr = 0) -> bool
tf_ping_pong_upload_at         :: proc(ctx: ^Context, tf: ^TF_Ping_Pong, slot: int, data: []byte, byte_offset: uintptr = 0) -> bool
tf_ping_pong_upload_at_slice   :: proc(ctx: ^Context, tf: ^TF_Ping_Pong, slot: int, data: []$T, byte_offset: uintptr = 0) -> bool
tf_ping_pong_readback          :: proc(ctx: ^Context, tf: ^TF_Ping_Pong, dst: []byte) -> bool
tf_ping_pong_readback_slice    :: proc(ctx: ^Context, tf: ^TF_Ping_Pong, dst: []$T) -> bool
tf_ping_pong_readback_at       :: proc(ctx: ^Context, tf: ^TF_Ping_Pong, slot: int, dst: []byte) -> bool
tf_ping_pong_readback_at_slice :: proc(ctx: ^Context, tf: ^TF_Ping_Pong, slot: int, dst: []$T) -> bool
tf_ping_pong_reload_shader     :: proc(ctx: ^Context, tf: ^TF_Ping_Pong, vert: string = "") -> bool
tf_ping_pong_destroy           :: proc(ctx: ^Context, tf: ^TF_Ping_Pong)

// Async PBO Readback
async_readback_create      :: proc(ctx: ^Context, width, height: i32, format: Texture_Format = .RGBA32F) -> (Async_Readback, bool)
async_readback_begin       :: proc(ctx: ^Context, rb: ^Async_Readback, fbo: Framebuffer_Handle, attachment: i32 = 0, x: i32 = 0, y: i32 = 0) -> bool
async_readback_ready_count :: proc(rb: ^Async_Readback) -> int
async_readback_can_begin   :: proc(rb: ^Async_Readback) -> bool
async_readback_is_ready    :: proc(ctx: ^Context, rb: ^Async_Readback) -> bool
async_readback_poll        :: proc(ctx: ^Context, rb: ^Async_Readback, dst: []byte) -> bool
async_readback_poll_slice  :: proc(ctx: ^Context, rb: ^Async_Readback, dst: []$T) -> bool
async_readback_read        :: proc(ctx: ^Context, rb: ^Async_Readback, dst: []byte) -> bool
async_readback_read_slice  :: proc(ctx: ^Context, rb: ^Async_Readback, dst: []$T) -> bool
async_readback_destroy     :: proc(ctx: ^Context, rb: ^Async_Readback)

// Scatter Pass & Parallel Prefix Scan (oregl/gpgpu.odin)
scatter_pass_create        :: proc(ctx: ^Context, desc: Scatter_Pass_Desc) -> (Scatter_Pass, bool)
scatter_pass_is_valid      :: proc(ctx: ^Context, pass: Scatter_Pass) -> bool
scatter_pass_stats         :: proc(ctx: ^Context, pass: Scatter_Pass) -> Command_Stats
scatter_pass_reload_shader :: proc(ctx: ^Context, pass: Scatter_Pass, vert: string = "", frag: string = "", defines: []Shader_Define = nil, replace_defines: bool = false) -> bool
scatter_pass_dispatch      :: proc(ctx: ^Context, pass: Scatter_Pass, dst_fbo: Framebuffer_Handle, point_count: i32, uniforms: []Uniform_Binding = nil, ubos: []UBO_Binding = nil, vao: Maybe(VAO_Handle) = nil, clear_first: bool = true, clear_color: Maybe([4]f32) = nil) -> bool
scatter_pass_destroy       :: proc(ctx: ^Context, pass: ^Scatter_Pass)

prefix_scan_create         :: proc(ctx: ^Context, width, height: i32, format: Texture_Format = .RGBA32F) -> (Prefix_Scan, bool)
prefix_scan_run            :: proc(ctx: ^Context, scan: ^Prefix_Scan, input_tex: Texture_Handle) -> (Texture_Handle, bool)
prefix_scan_result_fbo     :: proc(scan: ^Prefix_Scan) -> Framebuffer_Handle
prefix_scan_result_texture :: proc(ctx: ^Context, scan: ^Prefix_Scan) -> Texture_Handle
prefix_scan_destroy        :: proc(ctx: ^Context, scan: ^Prefix_Scan)
```

---

## 8. Fence Sync, Queries & Timers (`oregl/oregl.odin`)

```odin
fence_create           :: proc(ctx: ^Context) -> Sync_Id
fence_is_signaled      :: proc(ctx: ^Context, id: Sync_Id) -> bool
fence_wait             :: proc(ctx: ^Context, id: Sync_Id, timeout_ns: u64 = 1_000_000_000) -> bool
fence_destroy          :: proc(ctx: ^Context, id: Sync_Id)

query_create           :: proc(ctx: ^Context, target: Query_Target = .Any_Samples_Passed) -> (Query_Handle, bool)
query_begin            :: proc(ctx: ^Context, handle: Query_Handle) -> bool
query_end              :: proc(ctx: ^Context, handle: Query_Handle) -> bool
query_is_pending       :: proc(ctx: ^Context, handle: Query_Handle) -> bool
query_result_available :: proc(ctx: ^Context, handle: Query_Handle) -> bool
query_result           :: proc(ctx: ^Context, handle: Query_Handle) -> (u32, bool)
query_result_u64       :: proc(ctx: ^Context, handle: Query_Handle) -> (u64, bool)
query_destroy          :: proc(ctx: ^Context, handle: Query_Handle)

poll_timers            :: proc(ctx: ^Context) -> int
pending_timer_queries  :: proc(ctx: ^Context) -> int
```

---

## 9. Core Descriptor Structs, `Uniform_Value` & `Context` Telemetry

### Context Telemetry (`^oregl.Context`)

```odin
// Public read-only telemetry fields on Context:
ctx.width, ctx.height: i32    // Default framebuffer pixel dimensions
ctx.pixel_ratio: f32          // Configured pixel ratio
ctx.tick: u64                 // Frame counter incremented by begin_frame
ctx.time: f64                 // Accumulated elapsed seconds
ctx.last_error: string        // Last diagnostic message from failed create/draw/validate
ctx.context_lost: bool        // True between notify_context_lost and notify_context_restored
ctx.limits: Limits            // Probed GPU/driver capabilities
ctx.stats: Stats              // Live resource counts, byte estimates, draw_calls, state_changes
```

```odin
Limits :: struct {
    max_texture_size, max_cube_map_size, max_3d_texture_size: i32,
    max_array_texture_layers, max_renderbuffer_size:          i32,
    max_texture_units, max_combined_tex_units:                i32,
    max_vertex_attribs, max_draw_buffers:                     i32,
    max_color_attachments, max_ubo_bindings:                  i32,
    max_uniform_block_size, uniform_buffer_offset_alignment:  i32,
    max_samples, max_tf_separate_attribs:                     i32,
    max_viewport_dims:                                        [2]i32,
    max_varying_vectors:                                      i32,
    max_anisotropy:                                           f32,
    color_buffer_float, color_buffer_half_float:              bool,
    float_blend, texture_float_linear:                        bool,
    compressed_texture_s3tc, compressed_texture_etc:          bool,
    compressed_texture_astc, timer_query, is_webgl2:          bool,
    vendor, renderer, version, glsl_version:                  string,
}

Stats :: struct {
    buffer_count, elements_count, texture_count, sampler_count: int,
    renderbuffer_count, framebuffer_count:                      int,
    framebuffer_cube_count, vao_count:                          int,
    program_count, command_count, query_count, fence_count:     int,
    draw_calls, state_changes:                                  u64,
    frame_draw_calls, frame_state_changes:                      u64,
    last_frame_draw_calls, last_frame_state_changes:            u64,
    warning_count, error_count:                                 u64,
    buffer_bytes, texture_bytes, renderbuffer_bytes:            int,
}
```

### Key Descriptor Structs

```odin
Validation_Mode :: enum { Default, Off, Warn, Strict, Assert }
Debug_Severity  :: enum { Info, Warning, Error }
Debug_Category  :: enum { Validation, State, Shader, Resource, Framebuffer, Draw, GPGPU, GL_Driver, Lifecycle }
Debug_Callback  :: #type proc(ctx: ^Context, severity: Debug_Severity, category: Debug_Category, message: string, user_data: rawptr)

Init_Options :: struct {
    backend:               Backend_Kind,    // .Auto, .WebGL2, .OpenGL, .Mock
    canvas_id:             string,          // WebGL2 canvas element ID
    width, height:         i32,             // Initial pixel dimensions (Desktop / Mock)
    pixel_ratio:           f32,
    antialias:             Maybe(bool),     // nil -> true
    depth:                 Maybe(bool),     // nil -> true
    stencil:               bool,
    alpha:                 Maybe(bool),     // nil -> true
    preserve_drawing:      bool,
    profile:               bool,
    validation:            Validation_Mode, // .Default => .Assert in -debug, .Strict in release
    debug_callback:        Debug_Callback,
    debug_user_data:       rawptr,
    warn_missing_uniforms: bool,            // Warn once per (program, name) on loc == -1
    check_gl_errors:       bool,            // Drain & report GL error queue on begin_frame
    gl_debug_output:       bool,            // Enable Desktop GL KHR_debug callback (auto in -debug)
}

Blit_Options :: struct {
    src_fbo, dst_fbo:               Framebuffer_Handle,
    src_attachment, dst_attachment: i32,
    src_rect, dst_rect:             Rect,
    color, depth, stencil:          bool,
    flip_x, flip_y:                 bool,
    filter:                         Filter_Mode,
}

Buffer_Desc :: struct {
    target:     Buffer_Target, // default .Array
    usage:      Buffer_Usage,  // default .Static_Draw
    size:       int,
    data:       []byte,
    persistent: bool,          // Retain CPU copy for WebGL2 context restore
    label:      string,        // Optional GPU object label (glObjectLabel on Desktop GL)
}

Elements_Desc :: struct {
    usage:      Buffer_Usage,  // default .Static_Draw
    index_type: Index_Type,    // default .U16
    primitive:  Primitive,     // default .Triangles
    count:      i32,
    data:       []byte,
    persistent: bool,
    label:      string,
}

Texture_Desc :: struct {
    target:       Texture_Target, // default .Tex_2D
    format:       Texture_Format, // default .RGBA8
    width, height, depth, levels: i32,
    min_filter, mag_filter: Filter_Mode, // default .Nearest
    wrap_s, wrap_t, wrap_r: Wrap_Mode,   // default .Clamp_To_Edge
    anisotropy:   f32,
    compare_mode: bool,
    compare_func: Compare_Func,   // default .Less
    mipmap, immutable, persistent, flip_y: bool,
    alignment:    i32,            // default 1
    data:         []byte,
    cube_faces:   [6][]byte,
    label:        string,
}

Sampler_Desc :: struct {
    min_filter, mag_filter: Filter_Mode,
    wrap_s, wrap_t, wrap_r: Wrap_Mode,
    anisotropy:   f32,
    compare_mode: bool,
    compare_func: Compare_Func,
    min_lod, max_lod: Maybe(f32),
    label:        string,
}

Framebuffer_Desc :: struct {
    width, height:    i32,
    color_count:      int,
    no_color:         bool,
    color_format:     Texture_Format,
    color_formats:    []Texture_Format,
    color_filter:     Filter_Mode,
    color_wrap:       Wrap_Mode,
    color_mipmap:     bool,
    colors:           []Framebuffer_Attachment,
    depth, stencil, depth_texture: bool,
    depth_format:     Texture_Format,
    depth_attachment: Framebuffer_Attachment,
    samples:          i32,
    label:            string,
}

Command_Desc :: struct {
    vert, frag:       string,
    defines:          []Shader_Define,
    attrib_locations: []Attrib_Location_Binding,
    tf_varyings:      []string,
    tf_mode:          Transform_Feedback_Mode,
    vao:              VAO_Handle,
    attributes:       []Attribute_Desc,
    elements:         Elements_Handle,
    uniforms:         []Uniform_Binding,
    ubos:             []UBO_Binding,
    state:            State_Overrides,
    primitive:        Maybe(Primitive),
    count, offset, instances: Maybe(i32),
    profile:          Maybe(bool),
    label:            string,
}

Command_Stats :: struct {
    draw_count:       u64,
    cpu_time_ns:      i64,
    last_cpu_time_ns: i64,
    gpu_time_ns:      u64,
    last_gpu_time_ns: u64,
    gpu_samples:      u64,
}

Draw_Args :: struct {
    uniforms:   []Uniform_Binding,
    ubos:       []UBO_Binding,
    attributes: []Attribute_Desc,
    vao:        Maybe(VAO_Handle),
    elements:   Maybe(Elements_Handle),
    state:      State_Overrides,
    primitive:  Maybe(Primitive),
    count, offset, instances: Maybe(i32),
}

Pass_Desc :: struct {
    framebuffer:        Framebuffer_Handle,
    viewport:           Maybe(Viewport_State),
    state:              State_Overrides,
    ubos:               []UBO_Binding,
    clear_color:        Maybe([4]f32),
    clear_colors:       []Maybe([4]f32),
    clear_color_i32:    Maybe([4]i32),
    clear_color_u32:    Maybe([4]u32),
    clear_depth:        Maybe(f32),
    clear_stencil:      Maybe(i32),
    resolve_fbo:        Framebuffer_Handle,
    resolve_attachment: i32,
    resolve_depth:      bool,
    resolve_filter:     Filter_Mode,
    invalidate_color:   bool,
    invalidate_depth:   bool,
    invalidate_stencil: bool,
    debug_label:        string,
}
```

### `Uniform_Value` Union & `Sampled_Texture`

```odin
Texture_Source :: union {
    Texture_Handle,
    Framebuffer_Handle,
    Framebuffer_Cube_Handle,
}

Sampled_Texture :: struct {
    source:  Texture_Source,
    sampler: Sampler_Handle, // Optional; {} uses texture's own sampling state
}

uniform_sampler :: proc(name: string, st: Sampled_Texture) -> Uniform_Binding

Uniform_Value :: union {
    f32, [2]f32, [3]f32, [4]f32,
    i32, [2]i32, [3]i32, [4]i32,
    u32, [2]u32, [3]u32, [4]u32,
    bool, [2]bool, [3]bool, [4]bool, []bool, [][2]bool, [][3]bool, [][4]bool,
    matrix[2, 2]f32, matrix[3, 3]f32, matrix[4, 4]f32,
    matrix[2, 3]f32, matrix[3, 2]f32,
    matrix[2, 4]f32, matrix[4, 2]f32,
    matrix[3, 4]f32, matrix[4, 3]f32,
    []f32, [][2]f32, [][3]f32, [][4]f32,
    []i32, [][2]i32, [][3]i32, [][4]i32,
    []u32, [][2]u32, [][3]u32, [][4]u32,
    []matrix[2, 2]f32, []matrix[3, 3]f32, []matrix[4, 4]f32,
    []matrix[2, 3]f32, []matrix[3, 2]f32,
    []matrix[2, 4]f32, []matrix[4, 2]f32,
    []matrix[3, 4]f32, []matrix[4, 3]f32,
    Texture_Handle, Framebuffer_Handle, Framebuffer_Cube_Handle,
}
```

> **Empty `Uniform_Binding{}` Slots**: Any `Uniform_Binding` with `len(name) == 0` (including `uniform_sampler` when `st.source == nil`, or trailing unused slots returned by `tools/shdc`'s `<prog>_bindings`) is silently skipped across `command_create`, `draw`, `draw_batch`, `scope_begin`, and `compute_pass_step*`.

> **Non-Square Matrix Convention**: Odin's column-major `matrix[Rows, Cols]f32` maps to GLSL's `mat<Cols>x<Rows>` (e.g., `matrix[3, 4]f32` uploads via `glUniformMatrix4x3fv` for a GLSL `mat4x3`, and `matrix[4, 3]f32` uploads via `glUniformMatrix3x4fv` for a GLSL `mat3x4`).

For zero-value enum defaults, internal hard caps, allocation boundaries, and `Mock_Backend_State` fields, see [`docs/architecture_and_perf.md`](architecture_and_perf.md).
