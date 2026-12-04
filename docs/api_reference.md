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
get_error                :: proc(ctx: ^Context) -> GL_Enum
has_extension            :: proc(ctx: ^Context, name: string) -> bool
set_profiling            :: proc(ctx: ^Context, enabled: bool)
set_context_callbacks    :: proc(ctx: ^Context, on_lost, on_restored: Context_Callback, user_data: rawptr = nil)
notify_context_lost      :: proc(ctx: ^Context)
notify_context_restored  :: proc(ctx: ^Context)
current_viewport         :: proc(ctx: ^Context) -> Rect
current_framebuffer_size :: proc(ctx: ^Context) -> (i32, i32)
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
blit_framebuffer          :: proc(ctx: ^Context, opts: Blit_Options) -> bool
```

---

## 2. Buffers, Elements & Transient Ring (`oregl/buffer.odin`)

### Buffers (`Buffer_Handle`)
```odin
buffer_create        :: proc(ctx: ^Context, desc: Buffer_Desc) -> (Buffer_Handle, bool)
buffer_create_slice  :: proc(ctx: ^Context, data: []$T, target: Buffer_Target = .Array, usage: Buffer_Usage = .Static_Draw, persistent: bool = false) -> (Buffer_Handle, bool)
buffer_update        :: proc(ctx: ^Context, handle: Buffer_Handle, data: []byte, usage: Maybe(Buffer_Usage) = nil) -> bool
buffer_update_slice  :: proc(ctx: ^Context, handle: Buffer_Handle, data: []$T, usage: Maybe(Buffer_Usage) = nil) -> bool
buffer_subdata       :: proc(ctx: ^Context, handle: Buffer_Handle, data: []byte, byte_offset: uintptr = 0) -> bool
buffer_subdata_slice :: proc(ctx: ^Context, handle: Buffer_Handle, data: []$T, byte_offset: uintptr = 0) -> bool
buffer_copy          :: proc(ctx: ^Context, src, dst: Buffer_Handle, src_offset, dst_offset, size: int) -> bool
buffer_read          :: proc(ctx: ^Context, handle: Buffer_Handle, dst: []byte, src_offset: int = 0) -> bool
buffer_size          :: proc(ctx: ^Context, handle: Buffer_Handle) -> int
buffer_destroy       :: proc(ctx: ^Context, handle: Buffer_Handle)
```

### Index Buffers (`Elements_Handle`)
```odin
elements_create        :: proc(ctx: ^Context, desc: Elements_Desc) -> (Elements_Handle, bool)
elements_create_u8     :: proc(ctx: ^Context, indices: []u8,  primitive: Primitive = .Triangles, usage: Buffer_Usage = .Static_Draw, persistent: bool = false) -> (Elements_Handle, bool)
elements_create_u16    :: proc(ctx: ^Context, indices: []u16, primitive: Primitive = .Triangles, usage: Buffer_Usage = .Static_Draw, persistent: bool = false) -> (Elements_Handle, bool)
elements_create_u32    :: proc(ctx: ^Context, indices: []u32, primitive: Primitive = .Triangles, usage: Buffer_Usage = .Static_Draw, persistent: bool = false) -> (Elements_Handle, bool)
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
transient_buffer_create :: proc(ctx: ^Context, capacity_bytes: int, target: Buffer_Target = .Array) -> (Transient_Buffer, bool)
transient_alloc         :: proc(ctx: ^Context, tb: ^Transient_Buffer, data: []byte, align: int = 16) -> (Buffer_Handle, uintptr, bool)
transient_alloc_slice   :: proc(ctx: ^Context, tb: ^Transient_Buffer, data: []$T, align: int = 16) -> (Buffer_Handle, uintptr, bool)
transient_reset         :: proc(ctx: ^Context, tb: ^Transient_Buffer)
transient_destroy       :: proc(ctx: ^Context, tb: ^Transient_Buffer)
```

---

## 3. Vertex Array Objects (`oregl/vao.odin`)

```odin
vao_create  :: proc(ctx: ^Context, desc: VAO_Desc) -> (VAO_Handle, bool)
vao_update  :: proc(ctx: ^Context, handle: VAO_Handle, desc: VAO_Desc) -> bool
vao_destroy :: proc(ctx: ^Context, handle: VAO_Handle)
```

`Attribute_Desc` fields: `name`, `location`, `buffer`, `size`, `type`, `normalized`, `integer`, `stride`, `offset`, `divisor`, `matrix_cols` (`2..4`), `constant` (`Maybe([4]f32)`).

---

## 4. Textures & Samplers (`oregl/texture.odin`)

```odin
texture_create                :: proc(ctx: ^Context, desc: Texture_Desc) -> (Texture_Handle, bool)
texture_update                :: proc(ctx: ^Context, handle: Texture_Handle, desc: Texture_Desc) -> bool
texture_subimage              :: proc(ctx: ^Context, handle: Texture_Handle, data: []byte, x, y, w, h, z: i32 = 0, d: i32 = 1, level: i32 = 0, face: i32 = 0) -> bool
texture_subimage_from_buffer  :: proc(ctx: ^Context, handle: Texture_Handle, buf: Buffer_Handle, byte_offset: uintptr = 0, x, y, w, h, z: i32 = 0, d: i32 = 1, level: i32 = 0, face: i32 = 0) -> bool
texture_copy_from_framebuffer :: proc(ctx: ^Context, handle: Texture_Handle, src_fbo: Maybe(Framebuffer_Handle) = nil, src_x, src_y, w, h, dst_x, dst_y, dst_z, level, face: i32 = 0) -> bool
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
Supported `Texture_Format` groups: normalized (`R8`..`RGBA8`, `SRGB8_Alpha8`, `RGB10_A2`), float/half-float (`R16F`..`RGBA16F`, `R32F`..`RGBA32F`, `R11F_G11F_B10F`), signed/unsigned integer (`R8I`..`RGBA32UI`, `RGBA8UI`, `RGBA16UI`), depth/stencil (`Depth16`, `Depth24`, `Depth32F`, `Depth24_Stencil8`, `Depth32F_Stencil8`, `Stencil8`), and compressed (`ETC2`, `BC1`, `BC3`, `ASTC`).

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
framebuffer_depth_texture       :: proc(ctx: ^Context, fb: Framebuffer_Handle) -> Texture_Handle
framebuffer_depth_renderbuffer  :: proc(ctx: ^Context, fb: Framebuffer_Handle) -> Renderbuffer_Handle
framebuffer_destroy             :: proc(ctx: ^Context, fb: Framebuffer_Handle)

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

## 6. Commands, Scopes & State (`oregl/command.odin`, `oregl/state.odin`)

```odin
command_create      :: proc(ctx: ^Context, desc: Command_Desc) -> (Command_Handle, bool)
command_destroy     :: proc(ctx: ^Context, handle: Command_Handle)
command_stats       :: proc(ctx: ^Context, handle: Command_Handle) -> Command_Stats
command_reset_stats :: proc(ctx: ^Context, handle: Command_Handle)

draw                :: proc(ctx: ^Context, handle: Command_Handle, args: ^Draw_Args = nil) -> bool
draw_scoped         :: proc(ctx: ^Context, args: ^Draw_Args = nil) -> bool
draw_batch          :: proc(ctx: ^Context, handle: Command_Handle, items: []Draw_Args) -> bool
draw_batch_count    :: proc(ctx: ^Context, handle: Command_Handle, count: int) -> bool

scope_begin         :: proc(ctx: ^Context, handle: Command_Handle, args: ^Draw_Args = nil) -> bool
scope_end           :: proc(ctx: ^Context)
scope_call          :: proc(ctx: ^Context, handle: Command_Handle, args: ^Draw_Args, user_data: rawptr, body: proc(ctx: ^Context, user_data: rawptr)) -> bool
```

State builders: `depth_state`, `blend_disabled`, `blend_alpha`, `blend_additive`, `blend_premultiplied`, `cull_state`, `scissor_state`, `viewport_state`, `viewport_full_fb`, `polygon_offset_state`, `sample_state`, `stencil_state`.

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
ping_pong_readback     :: proc(ctx: ^Context, pp: ^Ping_Pong, dst: []byte, attachment: int = 0) -> bool
ping_pong_readback_f32 :: proc(ctx: ^Context, pp: ^Ping_Pong, dst: []f32, attachment: int = 0) -> bool
ping_pong_destroy      :: proc(ctx: ^Context, pp: ^Ping_Pong)

// Compute Pass
compute_pass_create    :: proc(ctx: ^Context, desc: Compute_Pass_Desc) -> (Compute_Pass, bool)
compute_pass_dispatch  :: proc(ctx: ^Context, pass: Compute_Pass, dst_fbo: Framebuffer_Handle, uniforms: []Uniform_Binding = nil, ubos: []UBO_Binding = nil) -> bool
compute_pass_step      :: proc(ctx: ^Context, pass: Compute_Pass, pp: ^Ping_Pong, state_uniform_name: string = "u_state", extra_uniforms: []Uniform_Binding = nil, ubos: []UBO_Binding = nil) -> bool
compute_pass_step_mrt  :: proc(ctx: ^Context, pass: Compute_Pass, pp: ^Ping_Pong, state_uniform_names: []string, extra_uniforms: []Uniform_Binding = nil, ubos: []UBO_Binding = nil) -> bool
compute_pass_step_3d   :: proc(ctx: ^Context, pass: Compute_Pass, pp: ^Ping_Pong_3D, state_uniform_name: string = "u_state", layer_uniform_name: string = "u_layer", extra_uniforms: []Uniform_Binding = nil, ubos: []UBO_Binding = nil) -> bool
compute_pass_destroy   :: proc(ctx: ^Context, pass: ^Compute_Pass)

// 3D / Layered Ping-Pong
ping_pong_3d_create         :: proc(ctx: ^Context, desc: Ping_Pong_3D_Desc) -> (Ping_Pong_3D, bool)
ping_pong_3d_read_texture   :: proc(pp: ^Ping_Pong_3D) -> Texture_Handle
ping_pong_3d_write_fbo      :: proc(pp: ^Ping_Pong_3D, layer: i32) -> Framebuffer_Handle
ping_pong_3d_swap           :: proc(pp: ^Ping_Pong_3D)
ping_pong_3d_upload         :: proc(ctx: ^Context, pp: ^Ping_Pong_3D, data: []byte) -> bool
ping_pong_3d_readback_layer :: proc(ctx: ^Context, pp: ^Ping_Pong_3D, layer: i32, dst: []byte) -> bool
ping_pong_3d_destroy        :: proc(ctx: ^Context, pp: ^Ping_Pong_3D)

// Reduction Pyramid
reduction_create  :: proc(ctx: ^Context, width, height: i32, op: Reduction_Op = .Sum, format: Texture_Format = .RGBA32F) -> (Reduction_Pyramid, bool)
reduction_run     :: proc(ctx: ^Context, red: ^Reduction_Pyramid, input_tex: Texture_Handle) -> ([4]f32, bool)
reduction_destroy :: proc(ctx: ^Context, red: ^Reduction_Pyramid)

// Transform Feedback Ping-Pong
tf_ping_pong_create         :: proc(ctx: ^Context, desc: TF_Ping_Pong_Desc) -> (TF_Ping_Pong, bool)
tf_ping_pong_step           :: proc(ctx: ^Context, tf: ^TF_Ping_Pong, uniforms: []Uniform_Binding = nil, ubos: []UBO_Binding = nil, count: i32 = -1) -> bool
tf_ping_pong_read_buffer    :: proc(tf: ^TF_Ping_Pong) -> Buffer_Handle
tf_ping_pong_read_buffer_at :: proc(tf: ^TF_Ping_Pong, slot: int) -> Buffer_Handle
tf_ping_pong_read_vao       :: proc(tf: ^TF_Ping_Pong) -> VAO_Handle
tf_ping_pong_readback       :: proc(ctx: ^Context, tf: ^TF_Ping_Pong, dst: []byte) -> bool
tf_ping_pong_readback_at    :: proc(ctx: ^Context, tf: ^TF_Ping_Pong, slot: int, dst: []byte) -> bool
tf_ping_pong_destroy        :: proc(ctx: ^Context, tf: ^TF_Ping_Pong)

// Async PBO Readback
async_readback_create      :: proc(ctx: ^Context, width, height: i32, format: Texture_Format = .RGBA32F) -> (Async_Readback, bool)
async_readback_begin       :: proc(ctx: ^Context, rb: ^Async_Readback, fbo: Framebuffer_Handle, attachment: i32 = 0, x: i32 = 0, y: i32 = 0) -> bool
async_readback_ready_count :: proc(rb: ^Async_Readback) -> int
async_readback_is_ready    :: proc(ctx: ^Context, rb: ^Async_Readback) -> bool
async_readback_poll        :: proc(ctx: ^Context, rb: ^Async_Readback, dst: []byte) -> bool
async_readback_read        :: proc(ctx: ^Context, rb: ^Async_Readback, dst: []byte) -> bool
async_readback_destroy     :: proc(ctx: ^Context, rb: ^Async_Readback)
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
query_result_available :: proc(ctx: ^Context, handle: Query_Handle) -> bool
query_result           :: proc(ctx: ^Context, handle: Query_Handle) -> (u32, bool)
query_result_u64       :: proc(ctx: ^Context, handle: Query_Handle) -> (u64, bool)
query_destroy          :: proc(ctx: ^Context, handle: Query_Handle)

poll_timers            :: proc(ctx: ^Context) -> int
pending_timer_queries  :: proc(ctx: ^Context) -> int
```
