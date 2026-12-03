package oregl

import "base:runtime"
import "core:strings"
import "core:time"

Query_Resource :: struct {
	gl_id:  u32,
	target: Query_Target,
	active: bool,
}

Texture_Unit_Slot :: struct {
	tex_gl_id:  u32,
	target:     GL_Enum,
	sampler_id: u32,
	bind_count: int,
	last_used:  u64,
}

Pending_Timer_Stat :: struct {
	cmd:         Command_Handle,
	start_query: int,
	end_query:   int,
	sum_ns:      u64,
	disjoint:    bool,
}

GPU_Timer_State :: struct {
	query_pool:       [dynamic]u32,
	pending_queries:  [dynamic]u32,
	pending_stats:    [dynamic]Pending_Timer_Stat,
	time_sum_buf:     [dynamic]u64,
	query_ptr_buf:    [dynamic]int,
	gpu_query_active: bool,
}

Scope_Frame :: struct {
	prev_state:          Pipeline_State,
	prev_program:        int,
	prev_vert_src:       string,
	prev_frag_src:       string,
	prev_vao:            VAO_Handle,
	prev_elements:       Elements_Handle,
	prev_primitive:      Maybe(Primitive),
	prev_count:          Maybe(i32),
	prev_offset:         Maybe(i32),
	prev_instances:      Maybe(i32),
	uniform_start:       int,
	ubo_start:           int,
	attrib_start:        int,
	profile_active:      bool,
	profile_cmd:         Command_Handle,
	profile_query_start: int,
	profile_sum_ns:      u64,
	profile_disjoint:    bool,
	profile_had_gpu:     bool,
	profile_start_tick:  time.Tick,
}

Context :: struct {
	allocator:       runtime.Allocator,
	backend:         GL_Backend,
	limits:          Limits,
	stats:           Stats,
	width:           i32,
	height:          i32,
	pixel_ratio:     f32,
	tick:            u64,
	time:            f64,
	last_error:      string,

	current_state:   Pipeline_State,
	next_state:      Pipeline_State,
	state_dirty:     bool,
	current_program: u32,
	current_vao:     u32,
	empty_vao:       u32,
	scratch_vao:     u32,
	scratch_attrib_mask: u32,
	active_tex_unit: i32,
	tex_use_clock:   u64,
	texture_units:   [MAX_TEXTURE_UNITS]Texture_Unit_Slot,

	profiling_enabled:   bool,
	profile_scope_depth: int,
	timer:               GPU_Timer_State,
	context_lost:        bool,
	on_context_lost:     Context_Callback,
	on_context_restored: Context_Callback,
	callback_user_data:  rawptr,

	scope_stack:     [MAX_SCOPE_DEPTH]Scope_Frame,
	scope_depth:     int,
	scoped_program:  int,
	scoped_vert_src: string,
	scoped_frag_src: string,
	scoped_vao:      VAO_Handle,
	scoped_elements: Elements_Handle,
	scoped_primitive: Maybe(Primitive),
	scoped_count:    Maybe(i32),
	scoped_offset:   Maybe(i32),
	scoped_instances: Maybe(i32),
	scoped_uniforms: [dynamic]Uniform_Binding,
	scoped_ubos:     [dynamic]UBO_Binding,
	scoped_attribs:  [dynamic]Attribute_Desc,

	buffers:         Pool(Buffer_Resource),
	elements:        Pool(Elements_Resource),
	textures:        Pool(Texture_Resource),
	samplers:        Pool(Sampler_Resource),
	renderbuffers:     Pool(Renderbuffer_Resource),
	framebuffers:      Pool(Framebuffer_Resource),
	framebuffer_cubes: Pool(Framebuffer_Cube_Resource),
	vaos:              Pool(VAO_Resource),
	commands:          Pool(Command_Resource),
	queries:           Pool(Query_Resource),
	programs:          [dynamic]Program_Entry,
}

Clear_Options :: struct {
	color:       Maybe([4]f32),
	depth:       Maybe(f32),
	stencil:     Maybe(i32),
	framebuffer: Maybe(Framebuffer_Handle),
}

Read_Options :: struct {
	x:           i32,
	y:           i32,
	width:       i32,
	height:      i32,
	framebuffer: Maybe(Framebuffer_Handle),
	attachment:  i32,
	format:      Maybe(Texture_Format),
}

Blit_Options :: struct {
	src_fbo:    Framebuffer_Handle,
	dst_fbo:    Framebuffer_Handle,
	src_rect:   Rect,
	dst_rect:   Rect,
	color:      bool,
	depth:      bool,
	stencil:    bool,
	filter:     Filter_Mode,
}

set_error :: proc(ctx: ^Context, msg: string) {
	if len(ctx.last_error) > 0 {
		delete(ctx.last_error, ctx.allocator)
		ctx.last_error = ""
	}
	if len(msg) > 0 {
		ctx.last_error = strings.clone(msg, ctx.allocator)
	}
}

clear_error :: proc(ctx: ^Context) {
	if len(ctx.last_error) > 0 {
		delete(ctx.last_error, ctx.allocator)
		ctx.last_error = ""
	}
}

init :: proc(opts: Init_Options = {}, allocator := context.allocator) -> (^Context, bool) {
	actual_opts := opts
	if actual_opts.pixel_ratio <= 0 {
		actual_opts.pixel_ratio = 1.0
	}

	backend, ok := create_backend(actual_opts, allocator)
	if !ok {
		return nil, false
	}

	ctx := new(Context, allocator)
	ctx.allocator = allocator
	ctx.backend = backend
	ctx.pixel_ratio = actual_opts.pixel_ratio
	ctx.profiling_enabled = actual_opts.profile
	ctx.scoped_program = -1

	w, h := backend.drawing_buffer_size(&ctx.backend)
	if w <= 0 {
		w = actual_opts.width > 0 ? actual_opts.width : 800
	}
	if h <= 0 {
		h = actual_opts.height > 0 ? actual_opts.height : 600
	}
	ctx.width = w
	ctx.height = h

	query_limits(ctx)

	pool_init(&ctx.buffers, allocator)
	pool_init(&ctx.elements, allocator)
	pool_init(&ctx.textures, allocator)
	pool_init(&ctx.samplers, allocator)
	pool_init(&ctx.renderbuffers, allocator)
	pool_init(&ctx.framebuffers, allocator)
	pool_init(&ctx.framebuffer_cubes, allocator)
	pool_init(&ctx.vaos, allocator)
	pool_init(&ctx.commands, allocator)
	pool_init(&ctx.queries, allocator)
	ctx.programs = make([dynamic]Program_Entry, allocator)
	ctx.scoped_uniforms = make([dynamic]Uniform_Binding, allocator)
	ctx.scoped_ubos = make([dynamic]UBO_Binding, allocator)
	ctx.scoped_attribs = make([dynamic]Attribute_Desc, allocator)
	ctx.timer.query_pool = make([dynamic]u32, allocator)
	ctx.timer.pending_queries = make([dynamic]u32, allocator)
	ctx.timer.pending_stats = make([dynamic]Pending_Timer_Stat, allocator)
	ctx.timer.time_sum_buf = make([dynamic]u64, allocator)
	ctx.timer.query_ptr_buf = make([dynamic]int, allocator)

	ctx.empty_vao = ctx.backend.create_vao(&ctx.backend)
	ctx.scratch_vao = ctx.backend.create_vao(&ctx.backend)

	def_state := default_pipeline_state(ctx.width, ctx.height)
	ctx.next_state = def_state
	ctx.current_state = def_state
	force_refresh_state(ctx)

	return ctx, true
}

free_limit_strings :: proc(ctx: ^Context) {
	if len(ctx.limits.vendor) > 0 { delete(ctx.limits.vendor, ctx.allocator) }
	if len(ctx.limits.renderer) > 0 { delete(ctx.limits.renderer, ctx.allocator) }
	if len(ctx.limits.version) > 0 { delete(ctx.limits.version, ctx.allocator) }
	if len(ctx.limits.glsl_version) > 0 { delete(ctx.limits.glsl_version, ctx.allocator) }
	ctx.limits.vendor = ""
	ctx.limits.renderer = ""
	ctx.limits.version = ""
	ctx.limits.glsl_version = ""
}

query_limits :: proc(ctx: ^Context) {
	free_limit_strings(ctx)
	b := &ctx.backend
	v_str := b.get_string(b, GL_VENDOR)
	r_str := b.get_string(b, GL_RENDERER)
	ver_str := b.get_string(b, GL_VERSION)
	glsl_str := b.get_string(b, GL_SHADING_LANGUAGE_VERSION)
	ctx.limits = Limits{
		max_texture_size         = b.get_integer(b, GL_MAX_TEXTURE_SIZE),
		max_cube_map_size        = b.get_integer(b, GL_MAX_CUBE_MAP_TEXTURE_SIZE),
		max_3d_texture_size      = b.get_integer(b, GL_MAX_3D_TEXTURE_SIZE),
		max_array_texture_layers = b.get_integer(b, GL_MAX_ARRAY_TEXTURE_LAYERS),
		max_renderbuffer_size    = b.get_integer(b, GL_MAX_RENDERBUFFER_SIZE),
		max_texture_units        = min(b.get_integer(b, GL_MAX_TEXTURE_IMAGE_UNITS), i32(MAX_TEXTURE_UNITS)),
		max_combined_tex_units   = b.get_integer(b, GL_MAX_COMBINED_TEXTURE_IMAGE_UNITS),
		max_vertex_attribs       = min(b.get_integer(b, GL_MAX_VERTEX_ATTRIBS), i32(MAX_VERTEX_ATTRIBS)),
		max_draw_buffers         = min(b.get_integer(b, GL_MAX_DRAW_BUFFERS), i32(MAX_COLOR_ATTACHMENTS)),
		max_color_attachments    = min(b.get_integer(b, GL_MAX_COLOR_ATTACHMENTS), i32(MAX_COLOR_ATTACHMENTS)),
		max_ubo_bindings         = min(b.get_integer(b, GL_MAX_UNIFORM_BUFFER_BINDINGS), i32(MAX_UBO_BINDINGS)),
		max_samples              = b.get_integer(b, GL_MAX_SAMPLES),
		max_tf_separate_attribs  = b.get_integer(b, GL_MAX_TRANSFORM_FEEDBACK_SEPARATE_ATTRIBS),
		max_viewport_dims        = b.get_integer2(b, GL_MAX_VIEWPORT_DIMS),
		max_varying_vectors      = b.get_integer(b, GL_MAX_VARYING_VECTORS),
		max_anisotropy           = 1.0,
		color_buffer_float       = b.enable_extension(b, "EXT_color_buffer_float"),
		texture_float_linear     = b.enable_extension(b, "OES_texture_float_linear"),
		timer_query              = b.enable_extension(b, "EXT_disjoint_timer_query_webgl2"),
		is_webgl2                = b.kind == .WebGL2,
		vendor                   = len(v_str) > 0 ? strings.clone(v_str, ctx.allocator) : "",
		renderer                 = len(r_str) > 0 ? strings.clone(r_str, ctx.allocator) : "",
		version                  = len(ver_str) > 0 ? strings.clone(ver_str, ctx.allocator) : "",
		glsl_version             = len(glsl_str) > 0 ? strings.clone(glsl_str, ctx.allocator) : "",
	}
	if b.enable_extension(b, "EXT_texture_filter_anisotropic") {
		aniso := b.get_float(b, GL_MAX_TEXTURE_MAX_ANISOTROPY_EXT)
		if aniso >= 1.0 {
			ctx.limits.max_anisotropy = aniso
		}
	}
	if ctx.limits.max_texture_units <= 0 {
		ctx.limits.max_texture_units = 8
	}
	if ctx.limits.max_draw_buffers <= 0 {
		ctx.limits.max_draw_buffers = 1
	}
	if ctx.limits.max_color_attachments <= 0 {
		ctx.limits.max_color_attachments = 1
	}
	if ctx.limits.max_tf_separate_attribs <= 0 {
		ctx.limits.max_tf_separate_attribs = 4
	}
}

destroy :: proc(ctx: ^Context) {
	if ctx == nil {
		return
	}

	for i in 0 ..< len(ctx.queries.slots) {
		slot := &ctx.queries.slots[i]
		if slot.alive {
			h := Query_Handle{id = u32(i + 1), gen = slot.gen}
			query_destroy(ctx, h)
		}
	}

	for i in 0 ..< len(ctx.commands.slots) {
		slot := &ctx.commands.slots[i]
		if slot.alive {
			h := Command_Handle{id = u32(i + 1), gen = slot.gen}
			command_destroy(ctx, h)
		}
	}

	for &prog in ctx.programs {
		if prog.alive {
			destroy_program_entry(ctx, &prog)
		}
	}
	delete(ctx.programs)

	for i in 0 ..< len(ctx.framebuffer_cubes.slots) {
		slot := &ctx.framebuffer_cubes.slots[i]
		if slot.alive {
			h := Framebuffer_Cube_Handle{id = u32(i + 1), gen = slot.gen}
			framebuffer_cube_destroy(ctx, h)
		}
	}

	for i in 0 ..< len(ctx.framebuffers.slots) {
		slot := &ctx.framebuffers.slots[i]
		if slot.alive {
			h := Framebuffer_Handle{id = u32(i + 1), gen = slot.gen}
			framebuffer_destroy(ctx, h)
		}
	}

	for i in 0 ..< len(ctx.renderbuffers.slots) {
		slot := &ctx.renderbuffers.slots[i]
		if slot.alive {
			h := Renderbuffer_Handle{id = u32(i + 1), gen = slot.gen}
			renderbuffer_destroy_immediate(ctx, h)
		}
	}

	for i in 0 ..< len(ctx.vaos.slots) {
		slot := &ctx.vaos.slots[i]
		if slot.alive {
			h := VAO_Handle{id = u32(i + 1), gen = slot.gen}
			vao_destroy(ctx, h)
		}
	}

	for i in 0 ..< len(ctx.samplers.slots) {
		slot := &ctx.samplers.slots[i]
		if slot.alive {
			h := Sampler_Handle{id = u32(i + 1), gen = slot.gen}
			sampler_destroy(ctx, h)
		}
	}

	for i in 0 ..< len(ctx.textures.slots) {
		slot := &ctx.textures.slots[i]
		if slot.alive {
			h := Texture_Handle{id = u32(i + 1), gen = slot.gen}
			texture_destroy_immediate(ctx, h)
		}
	}

	for i in 0 ..< len(ctx.elements.slots) {
		slot := &ctx.elements.slots[i]
		if slot.alive {
			h := Elements_Handle{id = u32(i + 1), gen = slot.gen}
			elements_destroy(ctx, h)
		}
	}

	for i in 0 ..< len(ctx.buffers.slots) {
		slot := &ctx.buffers.slots[i]
		if slot.alive {
			h := Buffer_Handle{id = u32(i + 1), gen = slot.gen}
			buffer_destroy(ctx, h)
		}
	}

	if ctx.scratch_vao != 0 {
		ctx.backend.delete_vao(&ctx.backend, ctx.scratch_vao)
		ctx.scratch_vao = 0
	}
	if ctx.empty_vao != 0 {
		ctx.backend.delete_vao(&ctx.backend, ctx.empty_vao)
		ctx.empty_vao = 0
	}

	pool_destroy(&ctx.queries)
	pool_destroy(&ctx.commands)
	pool_destroy(&ctx.framebuffer_cubes)
	pool_destroy(&ctx.framebuffers)
	pool_destroy(&ctx.renderbuffers)
	pool_destroy(&ctx.vaos)
	pool_destroy(&ctx.samplers)
	pool_destroy(&ctx.textures)
	pool_destroy(&ctx.elements)
	pool_destroy(&ctx.buffers)

	for q in ctx.timer.query_pool {
		if q != 0 {
			ctx.backend.delete_query(&ctx.backend, q)
		}
	}
	for q in ctx.timer.pending_queries {
		if q != 0 {
			ctx.backend.delete_query(&ctx.backend, q)
		}
	}
	delete(ctx.timer.query_pool)
	delete(ctx.timer.pending_queries)
	delete(ctx.timer.pending_stats)
	delete(ctx.timer.time_sum_buf)
	delete(ctx.timer.query_ptr_buf)

	delete(ctx.scoped_uniforms)
	delete(ctx.scoped_ubos)
	delete(ctx.scoped_attribs)
	free_limit_strings(ctx)
	clear_error(ctx)

	if ctx.backend.destroy_backend != nil {
		ctx.backend.destroy_backend(&ctx.backend)
	}

	alloc := ctx.allocator
	free(ctx, alloc)
}

resize :: proc(ctx: ^Context, width, height: i32) {
	if width <= 0 || height <= 0 {
		return
	}
	ctx.width = width
	ctx.height = height
	if ctx.backend.set_drawing_buffer_size != nil {
		ctx.backend.set_drawing_buffer_size(&ctx.backend, width, height)
	}
	if ctx.next_state.framebuffer.id == 0 {
		if ctx.next_state.viewport.use_full_fb {
			ctx.next_state.viewport.w = width
			ctx.next_state.viewport.h = height
			ctx.state_dirty = true
		}
		if ctx.next_state.scissor.use_full_fb {
			ctx.next_state.scissor.box = Rect{0, 0, width, height}
			ctx.state_dirty = true
		}
	}
}

begin_frame :: proc(ctx: ^Context, dt: f64) {
	ctx.tick += 1
	ctx.time += dt
	if ctx.backend.kind == .WebGL2 {
		w, h := ctx.backend.drawing_buffer_size(&ctx.backend)
		if w > 0 && h > 0 && (w != ctx.width || h != ctx.height) {
			resize(ctx, w, h)
		}
	}
	_ = poll_timers(ctx)
}

poll :: proc(ctx: ^Context) {
	if ctx.state_dirty {
		sync_pipeline_state(ctx, ctx.next_state)
		ctx.state_dirty = false
	}
	_ = poll_timers(ctx)
}

refresh :: proc(ctx: ^Context) {
	b := &ctx.backend
	ctx.current_program = 0
	ctx.current_vao = 0
	ctx.scratch_attrib_mask = 0
	ctx.active_tex_unit = -1
	max_units := int(ctx.limits.max_texture_units)
	for i in 0 ..< max_units {
		b.bind_sampler(b, i32(i), 0)
	}
	for i in 0 ..< len(ctx.texture_units) {
		ctx.texture_units[i] = {}
	}
	if ctx.empty_vao != 0 {
		bind_vao_cached(ctx, ctx.empty_vao)
	}
	if ctx.backend.kind == .OpenGL {
		b.enable(b, GL_PROGRAM_POINT_SIZE)
		b.enable(b, GL_TEXTURE_CUBE_MAP_SEAMLESS)
	}
	force_refresh_state(ctx)
}

get_error :: proc(ctx: ^Context) -> GL_Enum {
	return ctx.backend.get_error(&ctx.backend)
}

has_extension :: proc(ctx: ^Context, name: string) -> bool {
	if ctx == nil || len(name) == 0 {
		return false
	}
	return ctx.backend.has_extension(&ctx.backend, name)
}

set_profiling :: proc(ctx: ^Context, enabled: bool) {
	ctx.profiling_enabled = enabled
}

set_context_callbacks :: proc(ctx: ^Context, on_lost, on_restored: Context_Callback, user_data: rawptr = nil) {
	ctx.on_context_lost = on_lost
	ctx.on_context_restored = on_restored
	ctx.callback_user_data = user_data
}

notify_context_lost :: proc(ctx: ^Context) {
	ctx.context_lost = true
	timer_reset_without_delete(ctx)
	if ctx.backend.kind == .Mock {
		if ms := mock_state(ctx); ms != nil {
			ms.live_buffers = 0
			ms.live_textures = 0
			ms.live_samplers = 0
			ms.live_renderbuffers = 0
			ms.live_framebuffers = 0
			ms.live_vaos = 0
			ms.live_shaders = 0
			ms.live_programs = 0
			ms.live_syncs = 0
			ms.live_queries = 0
		}
	}
	if ctx.on_context_lost != nil {
		ctx.on_context_lost(ctx, ctx.callback_user_data)
	}
}

notify_context_restored :: proc(ctx: ^Context) {
	ctx.context_lost = false
	_ = ctx.backend.get_error(&ctx.backend)
	query_limits(ctx)

	ctx.empty_vao = ctx.backend.create_vao(&ctx.backend)
	ctx.scratch_vao = ctx.backend.create_vao(&ctx.backend)
	ctx.scratch_attrib_mask = 0

	restore_programs(ctx)
	restore_buffers_and_elements(ctx)
	restore_textures_and_samplers(ctx)
	restore_renderbuffers(ctx)
	restore_framebuffers(ctx)
	restore_vaos(ctx)
	restore_commands(ctx)
	restore_queries(ctx)

	refresh(ctx)
	if ctx.on_context_restored != nil {
		ctx.on_context_restored(ctx, ctx.callback_user_data)
	}
}

current_viewport :: proc(ctx: ^Context) -> Rect {
	vp := ctx.next_state.viewport
	if vp.use_full_fb {
		fw, fh := framebuffer_dimensions(ctx, ctx.next_state.framebuffer)
		return Rect{0, 0, fw, fh}
	}
	return Rect{vp.x, vp.y, vp.w, vp.h}
}

current_framebuffer_size :: proc(ctx: ^Context) -> (i32, i32) {
	return framebuffer_dimensions(ctx, ctx.next_state.framebuffer)
}

clear_depth_stencil :: proc(ctx: ^Context, fb: Maybe(Framebuffer_Handle), depth: f32, stencil: i32) {
	target_fb := ctx.next_state.framebuffer
	if v, has := fb.?; has {
		target_fb = v
	}
	target_state := ctx.next_state
	target_state.framebuffer = target_fb
	target_state.depth.mask = true
	target_state.stencil.mask_front = 0xFFFFFFFF
	target_state.stencil.mask_back = 0xFFFFFFFF
	sync_pipeline_state(ctx, target_state)
	ctx.backend.clear_buffer_fi(&ctx.backend, GL_DEPTH_STENCIL, 0, depth, stencil)
	ctx.state_dirty = true
}

framebuffer_invalidate :: proc(ctx: ^Context, fb: Framebuffer_Handle, color: bool = false, depth: bool = true, stencil: bool = true) {
	atts: [MAX_COLOR_ATTACHMENTS + 2]GL_Enum
	n := 0
	if fb.id == 0 {
		if color {
			atts[n] = GL_COLOR
			n += 1
		}
		if depth {
			atts[n] = GL_DEPTH
			n += 1
		}
		if stencil {
			atts[n] = GL_STENCIL
			n += 1
		}
	} else {
		res, ok := pool_get(&ctx.framebuffers, Handle(fb))
		if !ok {
			return
		}
		if color {
			for i in 0 ..< res.color_count {
				atts[n] = GL_Enum(u32(GL_COLOR_ATTACHMENT0) + u32(i))
				n += 1
			}
		}
		if depth && stencil && res.has_depth && res.has_stencil {
			atts[n] = GL_DEPTH_STENCIL_ATTACHMENT
			n += 1
		} else {
			if depth && res.has_depth {
				atts[n] = GL_DEPTH_ATTACHMENT
				n += 1
			}
			if stencil && res.has_stencil {
				atts[n] = GL_STENCIL_ATTACHMENT
				n += 1
			}
		}
	}
	if n == 0 {
		return
	}

	b := &ctx.backend
	fb_gl: u32 = 0
	if fb.id != 0 {
		if res, ok := pool_get(&ctx.framebuffers, Handle(fb)); ok {
			fb_gl = res.gl_id
		}
	}
	b.bind_framebuffer(b, GL_FRAMEBUFFER, fb_gl)
	b.invalidate_framebuffer(b, GL_FRAMEBUFFER, atts[:n])

	cur_fb_gl: u32 = 0
	if ctx.current_state.framebuffer.id != 0 {
		if cur_fb, ok := pool_get(&ctx.framebuffers, Handle(ctx.current_state.framebuffer)); ok {
			cur_fb_gl = cur_fb.gl_id
		}
	}
	b.bind_framebuffer(b, GL_FRAMEBUFFER, cur_fb_gl)
}

fence_create :: proc(ctx: ^Context) -> Sync_Id {
	return ctx.backend.fence_sync(&ctx.backend)
}

fence_is_signaled :: proc(ctx: ^Context, id: Sync_Id) -> bool {
	return ctx.backend.client_wait_sync(&ctx.backend, id, 0)
}

fence_wait :: proc(ctx: ^Context, id: Sync_Id, timeout_ns: u64 = 1_000_000_000) -> bool {
	return ctx.backend.client_wait_sync(&ctx.backend, id, timeout_ns)
}

fence_destroy :: proc(ctx: ^Context, id: Sync_Id) {
	ctx.backend.delete_sync(&ctx.backend, id)
}

query_create :: proc(ctx: ^Context, target: Query_Target = .Any_Samples_Passed) -> (Query_Handle, bool) {
	if target == .Time_Elapsed && !ctx.limits.timer_query {
		set_error(ctx, "timer queries are not supported by this backend")
		return {}, false
	}
	gl_id := ctx.backend.create_query(&ctx.backend)
	if gl_id == 0 {
		set_error(ctx, "failed to create GL query")
		return {}, false
	}
	res := Query_Resource{
		gl_id  = gl_id,
		target = target,
	}
	h := Query_Handle(pool_alloc(&ctx.queries, res))
	ctx.stats.query_count += 1
	return h, true
}

query_begin :: proc(ctx: ^Context, handle: Query_Handle) -> bool {
	res, ok := pool_get(&ctx.queries, Handle(handle))
	if !ok || res.active {
		return false
	}
	if res.target == .Time_Elapsed {
		if !ctx.limits.timer_query || ctx.timer.gpu_query_active {
			return false
		}
		ctx.timer.gpu_query_active = true
	}
	ctx.backend.begin_query(&ctx.backend, query_target_to_gl(res.target), res.gl_id)
	res.active = true
	return true
}

query_end :: proc(ctx: ^Context, handle: Query_Handle) -> bool {
	res, ok := pool_get(&ctx.queries, Handle(handle))
	if !ok || !res.active {
		return false
	}
	ctx.backend.end_query(&ctx.backend, query_target_to_gl(res.target))
	res.active = false
	if res.target == .Time_Elapsed {
		ctx.timer.gpu_query_active = false
	}
	return true
}

query_result_available :: proc(ctx: ^Context, handle: Query_Handle) -> bool {
	res, ok := pool_get(&ctx.queries, Handle(handle))
	if !ok || res.active {
		return false
	}
	return ctx.backend.get_query_result_available(&ctx.backend, res.gl_id)
}

query_result :: proc(ctx: ^Context, handle: Query_Handle) -> (u32, bool) {
	res, ok := pool_get(&ctx.queries, Handle(handle))
	if !ok || res.active {
		return 0, false
	}
	return ctx.backend.get_query_result(&ctx.backend, res.gl_id), true
}

query_result_u64 :: proc(ctx: ^Context, handle: Query_Handle) -> (u64, bool) {
	res, ok := pool_get(&ctx.queries, Handle(handle))
	if !ok || res.active {
		return 0, false
	}
	return ctx.backend.get_query_result_u64(&ctx.backend, res.gl_id), true
}

query_destroy :: proc(ctx: ^Context, handle: Query_Handle) {
	res, ok := pool_free(&ctx.queries, Handle(handle))
	if !ok {
		return
	}
	if res.active {
		ctx.backend.end_query(&ctx.backend, query_target_to_gl(res.target))
		if res.target == .Time_Elapsed {
			ctx.timer.gpu_query_active = false
		}
	}
	if res.gl_id != 0 {
		ctx.backend.delete_query(&ctx.backend, res.gl_id)
	}
	ctx.stats.query_count -= 1
}

timer_reset_without_delete :: proc(ctx: ^Context) {
	runtime.clear_dynamic_array(&ctx.timer.query_pool)
	runtime.clear_dynamic_array(&ctx.timer.pending_queries)
	runtime.clear_dynamic_array(&ctx.timer.pending_stats)
	ctx.timer.gpu_query_active = false
}

timer_alloc_query :: proc(ctx: ^Context) -> u32 {
	if len(ctx.timer.query_pool) > 0 {
		return pop(&ctx.timer.query_pool)
	}
	return ctx.backend.create_query(&ctx.backend)
}

timer_begin_gpu :: proc(ctx: ^Context) -> (u32, bool) {
	if !ctx.limits.timer_query || ctx.timer.gpu_query_active || ctx.context_lost {
		return 0, false
	}
	q := timer_alloc_query(ctx)
	if q == 0 {
		return 0, false
	}
	ctx.backend.begin_query(&ctx.backend, GL_TIME_ELAPSED, q)
	ctx.timer.gpu_query_active = true
	return q, true
}

timer_end_gpu :: proc(ctx: ^Context, q: u32, handle: Command_Handle, credit_cmd: bool) {
	if q == 0 || !ctx.timer.gpu_query_active {
		return
	}
	ctx.backend.end_query(&ctx.backend, GL_TIME_ELAPSED)
	ctx.timer.gpu_query_active = false
	idx := len(ctx.timer.pending_queries)
	append(&ctx.timer.pending_queries, q)
	if credit_cmd {
		append(&ctx.timer.pending_stats, Pending_Timer_Stat{
			cmd         = handle,
			start_query = idx,
			end_query   = idx + 1,
		})
	}
}

timer_push_scope_stat :: proc(ctx: ^Context, handle: Command_Handle, start_query, end_query: int) {
	if end_query <= start_query {
		return
	}
	append(&ctx.timer.pending_stats, Pending_Timer_Stat{
		cmd         = handle,
		start_query = start_query,
		end_query   = end_query,
	})
}

pending_timer_queries :: proc(ctx: ^Context) -> int {
	return len(ctx.timer.pending_queries)
}

poll_timers :: proc(ctx: ^Context) -> int {
	if ctx.context_lost {
		return 0
	}
	t := &ctx.timer
	n := len(t.pending_queries)
	if n == 0 {
		if len(t.pending_stats) > 0 {
			runtime.clear_dynamic_array(&t.pending_stats)
		}
		return 0
	}

	b := &ctx.backend
	disjoint := ctx.limits.timer_query && b.is_timer_disjoint(b)

	runtime.resize_dynamic_array(&t.time_sum_buf, n + 1)
	runtime.resize_dynamic_array(&t.query_ptr_buf, n + 1)
	t.time_sum_buf[0] = 0
	t.query_ptr_buf[0] = 0

	query_time: u64 = 0
	ptr := 0
	for i in 0 ..< n {
		q := t.pending_queries[i]
		if b.get_query_result_available(b, q) {
			ns := b.get_query_result_u64(b, q)
			if !disjoint {
				query_time += ns
			}
			append(&t.query_pool, q)
		} else {
			t.pending_queries[ptr] = q
			ptr += 1
		}
		t.time_sum_buf[i + 1] = query_time
		t.query_ptr_buf[i + 1] = ptr
	}
	runtime.resize_dynamic_array(&t.pending_queries, ptr)

	s_ptr := 0
	for i in 0 ..< len(t.pending_stats) {
		ps := t.pending_stats[i]
		start := ps.start_query
		end := ps.end_query
		if disjoint {
			ps.disjoint = true
		}
		ps.sum_ns += t.time_sum_buf[end] - t.time_sum_buf[start]
		start_ptr := t.query_ptr_buf[start]
		end_ptr := t.query_ptr_buf[end]
		if end_ptr == start_ptr {
			if !ps.disjoint {
				if cmd, ok := pool_get(&ctx.commands, Handle(ps.cmd)); ok {
					cmd.stats.gpu_time_ns += ps.sum_ns
					cmd.stats.gpu_samples += 1
				}
			}
		} else {
			ps.start_query = start_ptr
			ps.end_query = end_ptr
			t.pending_stats[s_ptr] = ps
			s_ptr += 1
		}
	}
	runtime.resize_dynamic_array(&t.pending_stats, s_ptr)

	for i in 0 ..< ctx.scope_depth {
		frame := &ctx.scope_stack[i]
		if !frame.profile_active {
			continue
		}
		start := frame.profile_query_start
		if start < 0 {
			start = 0
		}
		if start > n {
			start = n
		}
		if n > start {
			frame.profile_had_gpu = true
			if disjoint {
				frame.profile_disjoint = true
			}
			frame.profile_sum_ns += t.time_sum_buf[n] - t.time_sum_buf[start]
		}
		frame.profile_query_start = t.query_ptr_buf[start]
	}

	return len(t.pending_queries)
}

restore_queries :: proc(ctx: ^Context) {
	timer_reset_without_delete(ctx)
	b := &ctx.backend
	for &slot in ctx.queries.slots {
		if !slot.alive {
			continue
		}
		slot.item.gl_id = b.create_query(b)
		slot.item.active = false
	}
}

framebuffer_dimensions :: proc(ctx: ^Context, fb: Framebuffer_Handle) -> (i32, i32) {
	if fb.id == 0 {
		return ctx.width, ctx.height
	}
	if res, ok := pool_get(&ctx.framebuffers, Handle(fb)); ok {
		return res.width, res.height
	}
	return ctx.width, ctx.height
}

clear :: proc(ctx: ^Context, opts: Clear_Options) {
	target_fb := ctx.next_state.framebuffer
	if fb, has_fb := opts.framebuffer.?; has_fb {
		target_fb = fb
	}

	target_state := ctx.next_state
	target_state.framebuffer = target_fb
	if target_state.viewport.use_full_fb {
		fw, fh := framebuffer_dimensions(ctx, target_fb)
		target_state.viewport.x = 0
		target_state.viewport.y = 0
		target_state.viewport.w = fw
		target_state.viewport.h = fh
	}

	b := &ctx.backend
	mask: u32 = 0

	if c, has_c := opts.color.?; has_c {
		target_state.color_mask = {true, true, true, true}
		b.clear_color(b, c[0], c[1], c[2], c[3])
		mask |= GL_COLOR_BUFFER_BIT
	}
	if d, has_d := opts.depth.?; has_d {
		target_state.depth.mask = true
		b.clear_depth(b, d)
		mask |= GL_DEPTH_BUFFER_BIT
	}
	if s, has_s := opts.stencil.?; has_s {
		target_state.stencil.mask_front = 0xFFFFFFFF
		target_state.stencil.mask_back = 0xFFFFFFFF
		b.clear_stencil(b, s)
		mask |= GL_STENCIL_BUFFER_BIT
	}

	if mask == 0 {
		return
	}

	sync_pipeline_state(ctx, target_state)
	b.clear(b, mask)
	ctx.state_dirty = true
}

clear_color_attachment_f32 :: proc(ctx: ^Context, fb: Maybe(Framebuffer_Handle), attachment: i32, color: [4]f32) {
	target_fb := ctx.next_state.framebuffer
	if v, has := fb.?; has {
		target_fb = v
	}
	target_state := ctx.next_state
	target_state.framebuffer = target_fb
	target_state.color_mask = {true, true, true, true}
	sync_pipeline_state(ctx, target_state)
	c := color
	ctx.backend.clear_buffer_fv(&ctx.backend, GL_COLOR, attachment, c[:])
	ctx.state_dirty = true
}

clear_color_attachment_i32 :: proc(ctx: ^Context, fb: Maybe(Framebuffer_Handle), attachment: i32, color: [4]i32) {
	target_fb := ctx.next_state.framebuffer
	if v, has := fb.?; has {
		target_fb = v
	}
	target_state := ctx.next_state
	target_state.framebuffer = target_fb
	target_state.color_mask = {true, true, true, true}
	sync_pipeline_state(ctx, target_state)
	c := color
	ctx.backend.clear_buffer_iv(&ctx.backend, GL_COLOR, attachment, c[:])
	ctx.state_dirty = true
}

clear_color_attachment_u32 :: proc(ctx: ^Context, fb: Maybe(Framebuffer_Handle), attachment: i32, color: [4]u32) {
	target_fb := ctx.next_state.framebuffer
	if v, has := fb.?; has {
		target_fb = v
	}
	target_state := ctx.next_state
	target_state.framebuffer = target_fb
	target_state.color_mask = {true, true, true, true}
	sync_pipeline_state(ctx, target_state)
	c := color
	ctx.backend.clear_buffer_uiv(&ctx.backend, GL_COLOR, attachment, c[:])
	ctx.state_dirty = true
}

f32_to_f16_bits :: proc(v: f32) -> u16 {
	bits := transmute(u32)v
	sign := u16((bits >> 16) & 0x8000)
	exp := i32((bits >> 23) & 0xFF) - 127 + 15
	mant := bits & 0x7FFFFF
	if exp <= 0 {
		if exp < -10 {
			return sign
		}
		mant = (mant | 0x800000) >> u32(1 - exp)
		return sign | u16((mant + 0x1000) >> 13)
	}
	if exp >= 31 {
		if mant != 0 {
			return sign | 0x7E00
		}
		return sign | 0x7C00
	}
	return sign | u16(exp << 10) | u16((mant + 0x1000) >> 13)
}

Readback_Transfer :: struct {
	gl_format:    GL_Enum,
	gl_type:      GL_Enum,
	bpp:          i32,
	needs_repack: bool,
}

resolve_readback_transfer :: proc(ctx: ^Context, fmt: Texture_Format) -> Readback_Transfer {
	info := texture_format_info(fmt)
	if !ctx.limits.is_webgl2 {
		return Readback_Transfer{
			gl_format    = info.format,
			gl_type      = info.pixel_type,
			bpp          = info.bytes_per_pixel,
			needs_repack = false,
		}
	}
	webgl_direct := (info.format == GL_RGBA && (info.pixel_type == GL_UNSIGNED_BYTE || info.pixel_type == GL_FLOAT)) ||
		(info.format == GL_RGBA_INTEGER && (info.pixel_type == GL_INT || info.pixel_type == GL_UNSIGNED_INT))
	if webgl_direct {
		return Readback_Transfer{
			gl_format    = info.format,
			gl_type      = info.pixel_type,
			bpp          = info.bytes_per_pixel,
			needs_repack = false,
		}
	}
	if info.is_integer {
		xfer_type := info.pixel_type
		if xfer_type != GL_INT && xfer_type != GL_UNSIGNED_INT {
			xfer_type = (xfer_type == GL_BYTE || xfer_type == GL_SHORT) ? GL_INT : GL_UNSIGNED_INT
		}
		return Readback_Transfer{
			gl_format    = GL_RGBA_INTEGER,
			gl_type      = xfer_type,
			bpp          = 16,
			needs_repack = true,
		}
	}
	if info.is_float && (info.pixel_type == GL_FLOAT || info.pixel_type == GL_HALF_FLOAT) {
		return Readback_Transfer{
			gl_format    = GL_RGBA,
			gl_type      = GL_FLOAT,
			bpp          = 16,
			needs_repack = true,
		}
	}
	if !info.is_float && !info.is_depth && !info.is_stencil && !info.is_compressed {
		return Readback_Transfer{
			gl_format    = GL_RGBA,
			gl_type      = GL_UNSIGNED_BYTE,
			bpp          = 4,
			needs_repack = true,
		}
	}
	return Readback_Transfer{
		gl_format    = info.format,
		gl_type      = info.pixel_type,
		bpp          = info.bytes_per_pixel,
		needs_repack = false,
	}
}

repack_readback_pixels :: proc(fmt: Texture_Format, pixel_count: int, src: []byte, dst: []byte) {
	info := texture_format_info(fmt)
	ch := int(info.channels)
	if info.is_integer {
		if info.pixel_type == GL_UNSIGNED_BYTE {
			src_u32 := ([^][4]u32)(raw_data(src))[:pixel_count]
			for p in 0 ..< pixel_count {
				for c in 0 ..< ch {
					dst[p * ch + c] = u8(src_u32[p][c])
				}
			}
		} else if info.pixel_type == GL_UNSIGNED_SHORT {
			src_u32 := ([^][4]u32)(raw_data(src))[:pixel_count]
			out_u16 := ([^]u16)(raw_data(dst))[:pixel_count * ch]
			for p in 0 ..< pixel_count {
				for c in 0 ..< ch {
					out_u16[p * ch + c] = u16(src_u32[p][c])
				}
			}
		} else {
			stride := ch * 4
			for p in 0 ..< pixel_count {
				copy(dst[p * stride:p * stride + stride], src[p * 16:p * 16 + stride])
			}
		}
	} else if info.is_float {
		if info.pixel_type == GL_HALF_FLOAT {
			src_f32 := ([^][4]f32)(raw_data(src))[:pixel_count]
			out_u16 := ([^]u16)(raw_data(dst))[:pixel_count * ch]
			for p in 0 ..< pixel_count {
				for c in 0 ..< ch {
					out_u16[p * ch + c] = f32_to_f16_bits(src_f32[p][c])
				}
			}
		} else {
			stride := ch * 4
			for p in 0 ..< pixel_count {
				copy(dst[p * stride:p * stride + stride], src[p * 16:p * 16 + stride])
			}
		}
	} else {
		for p in 0 ..< pixel_count {
			copy(dst[p * ch:p * ch + ch], src[p * 4:p * 4 + ch])
		}
	}
}

read_pixels :: proc(ctx: ^Context, opts: Read_Options, dst: []byte) -> bool {
	target_fb := ctx.next_state.framebuffer
	if fb, has := opts.framebuffer.?; has {
		target_fb = fb
	}

	fw, fh := framebuffer_dimensions(ctx, target_fb)
	w := opts.width > 0 ? opts.width : fw - opts.x
	h := opts.height > 0 ? opts.height : fh - opts.y
	if w <= 0 || h <= 0 {
		return false
	}

	fmt_to_use := Texture_Format.RGBA8
	fb_gl_id: u32 = 0
	if target_fb.id != 0 {
		fb_res, ok := pool_get(&ctx.framebuffers, Handle(target_fb))
		if !ok {
			return false
		}
		att := opts.attachment
		if att < 0 || int(att) >= fb_res.color_count {
			set_error(ctx, "read_pixels attachment index out of range")
			return false
		}
		fb_gl_id = fb_res.gl_id
		if tex_res, tok := pool_get(&ctx.textures, Handle(fb_res.color_textures[att])); tok {
			fmt_to_use = tex_res.format
		} else if rb_res, rok := pool_get(&ctx.renderbuffers, Handle(fb_res.color_rbs[att])); rok {
			fmt_to_use = rb_res.format
		}
	}
	if f, has_f := opts.format.?; has_f {
		fmt_to_use = f
	}

	info := texture_format_info(fmt_to_use)
	needed := int(w) * int(h) * int(info.bytes_per_pixel)
	if len(dst) < needed {
		set_error(ctx, "read_pixels destination buffer too small")
		return false
	}

	b := &ctx.backend
	b.bind_framebuffer(b, GL_READ_FRAMEBUFFER, fb_gl_id)
	defer {
		cur_fb_id: u32 = 0
		if ctx.current_state.framebuffer.id != 0 {
			if cur_fb, ok := pool_get(&ctx.framebuffers, Handle(ctx.current_state.framebuffer)); ok {
				cur_fb_id = cur_fb.gl_id
			}
		}
		b.bind_framebuffer(b, GL_FRAMEBUFFER, cur_fb_id)
	}

	if fb_gl_id != 0 {
		b.read_buffer(b, GL_Enum(u32(GL_COLOR_ATTACHMENT0) + u32(opts.attachment)))
	} else {
		b.read_buffer(b, GL_BACK)
	}
	b.pixel_store_i(b, GL_PACK_ALIGNMENT, 1)

	xfer := resolve_readback_transfer(ctx, fmt_to_use)
	if !xfer.needs_repack {
		b.read_pixels(b, opts.x, opts.y, w, h, xfer.gl_format, xfer.gl_type, dst[:needed])
		return true
	}

	pixel_count := int(w) * int(h)
	tmp := make([]byte, pixel_count * int(xfer.bpp), ctx.allocator)
	defer delete(tmp, ctx.allocator)
	b.read_pixels(b, opts.x, opts.y, w, h, xfer.gl_format, xfer.gl_type, tmp)
	repack_readback_pixels(fmt_to_use, pixel_count, tmp, dst[:needed])
	return true
}

blit_framebuffer :: proc(ctx: ^Context, opts: Blit_Options) -> bool {
	src_gl: u32 = 0
	dst_gl: u32 = 0
	src_is_int := false

	if opts.src_fbo.id != 0 {
		res, ok := pool_get(&ctx.framebuffers, Handle(opts.src_fbo))
		if !ok {
			return false
		}
		src_gl = res.gl_id
		if res.color_count > 0 {
			if tex_res, tok := pool_get(&ctx.textures, Handle(res.color_textures[0])); tok {
				src_is_int = texture_format_info(tex_res.format).is_integer
			} else if rb_res, rok := pool_get(&ctx.renderbuffers, Handle(res.color_rbs[0])); rok {
				src_is_int = texture_format_info(rb_res.format).is_integer
			}
		}
	}
	if opts.dst_fbo.id != 0 {
		res, ok := pool_get(&ctx.framebuffers, Handle(opts.dst_fbo))
		if !ok {
			return false
		}
		dst_gl = res.gl_id
	}

	sw, sh := framebuffer_dimensions(ctx, opts.src_fbo)
	dw, dh := framebuffer_dimensions(ctx, opts.dst_fbo)

	sr := opts.src_rect
	if sr.w <= 0 || sr.h <= 0 {
		sr = Rect{0, 0, sw, sh}
	}
	dr := opts.dst_rect
	if dr.w <= 0 || dr.h <= 0 {
		dr = Rect{0, 0, dw, dh}
	}

	mask: u32 = 0
	if opts.color || (!opts.depth && !opts.stencil) {
		mask |= GL_COLOR_BUFFER_BIT
	}
	if opts.depth {
		mask |= GL_DEPTH_BUFFER_BIT
	}
	if opts.stencil {
		mask |= GL_STENCIL_BUFFER_BIT
	}

	flt := GL_NEAREST
	if opts.filter == .Linear && mask == GL_COLOR_BUFFER_BIT && !src_is_int {
		flt = GL_LINEAR
	}

	b := &ctx.backend
	had_scissor := ctx.current_state.scissor.enable
	if had_scissor {
		b.disable(b, GL_SCISSOR_TEST)
	}
	defer if had_scissor {
		b.enable(b, GL_SCISSOR_TEST)
	}

	b.bind_framebuffer(b, GL_READ_FRAMEBUFFER, src_gl)
	if src_gl != 0 {
		b.read_buffer(b, GL_COLOR_ATTACHMENT0)
	} else {
		b.read_buffer(b, GL_BACK)
	}
	b.bind_framebuffer(b, GL_DRAW_FRAMEBUFFER, dst_gl)
	b.blit_framebuffer(b, sr.x, sr.y, sr.x + sr.w, sr.y + sr.h, dr.x, dr.y, dr.x + dr.w, dr.y + dr.h, mask, flt)

	cur_fb_id: u32 = 0
	if ctx.current_state.framebuffer.id != 0 {
		if cur_fb, ok := pool_get(&ctx.framebuffers, Handle(ctx.current_state.framebuffer)); ok {
			cur_fb_id = cur_fb.gl_id
		}
	}
	b.bind_framebuffer(b, GL_FRAMEBUFFER, cur_fb_id)
	return true
}
