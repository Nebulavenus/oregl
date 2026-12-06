package oregl

import "base:runtime"
import "core:fmt"
import "core:math"
import "core:mem"
import "core:slice"
import "core:strings"
import "core:time"

Query_Resource :: struct {
	gl_id:     u32,
	target:    Query_Target,
	active:    bool,
	has_ended: bool,
	pending:   bool,
}

Fence_Resource :: struct {
	gl_sync: Sync_Id,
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
	prev_state:            Pipeline_State,
	prev_program:          int,
	prev_vert_src:         string,
	prev_frag_src:         string,
	prev_defines:          []Shader_Define,
	prev_attrib_locations: []Attrib_Location_Binding,
	prev_vao:              VAO_Handle,
	prev_elements:         Elements_Handle,
	prev_primitive:        Maybe(Primitive),
	prev_count:            Maybe(i32),
	prev_offset:           Maybe(i32),
	prev_instances:        Maybe(i32),
	uniform_start:         int,
	ubo_start:             int,
	attrib_start:          int,
	owned_uniform_start:   int,
	owned_ubo_start:       int,
	owned_attrib_start:    int,
	held_prog_idx:         int,
	profile_active:        bool,
	profile_cmd:           Command_Handle,
	profile_query_start:   int,
	profile_sum_ns:        u64,
	profile_disjoint:      bool,
	profile_had_gpu:       bool,
	profile_start_tick:    time.Tick,
}

Pass_Frame :: struct {
	prev_state:         Pipeline_State,
	framebuffer:        Framebuffer_Handle,
	resolve_fbo:        Framebuffer_Handle,
	resolve_attachment: i32,
	resolve_depth:      bool,
	resolve_filter:     Filter_Mode,
	invalidate_color:   bool,
	invalidate_depth:   bool,
	invalidate_stencil: bool,
	has_debug_group:    bool,
	entry_scope_depth:  int,
	ubo_start:          int,
	owned_ubo_start:    int,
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

	validation:            Validation_Mode,
	debug_callback:        Debug_Callback,
	debug_user_data:       rawptr,
	warn_missing_uniforms: bool,
	check_gl_errors_flag:  bool,
	gl_debug_output:       bool,
	tf_active:             bool,
	active_query_targets:  [3]bool,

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

	scope_stack:             [MAX_SCOPE_DEPTH]Scope_Frame,
	scope_depth:             int,
	pass_stack:              [MAX_PASS_DEPTH]Pass_Frame,
	pass_depth:              int,
	scoped_program:          int,
	scoped_vert_src:         string,
	scoped_frag_src:         string,
	scoped_defines:          []Shader_Define,
	scoped_attrib_locations: []Attrib_Location_Binding,
	scoped_vao:              VAO_Handle,
	scoped_elements:         Elements_Handle,
	scoped_primitive:        Maybe(Primitive),
	scoped_count:            Maybe(i32),
	scoped_offset:           Maybe(i32),
	scoped_instances:        Maybe(i32),
	scoped_uniforms:         [dynamic]Uniform_Binding,
	scoped_ubos:             [dynamic]UBO_Binding,
	scoped_attribs:          [dynamic]Attribute_Desc,
	scope_owned_uniforms:    [dynamic]Uniform_Binding,
	scope_owned_ubos:        [dynamic]UBO_Binding,
	scope_owned_attribs:     [dynamic]Attribute_Desc,

	buffers:           Pool(Buffer_Resource),
	elements:          Pool(Elements_Resource),
	textures:          Pool(Texture_Resource),
	samplers:          Pool(Sampler_Resource),
	renderbuffers:     Pool(Renderbuffer_Resource),
	framebuffers:      Pool(Framebuffer_Resource),
	framebuffer_cubes: Pool(Framebuffer_Cube_Resource),
	vaos:              Pool(VAO_Resource),
	commands:          Pool(Command_Resource),
	queries:           Pool(Query_Resource),
	fences:            Pool(Fence_Resource),
	programs:          [dynamic]Program_Entry,
	shader_includes:   map[string]string,
	include_gen:       u64,
	global_defines:    [dynamic]Shader_Define,
	global_define_gen: u64,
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
	src_fbo:        Framebuffer_Handle,
	dst_fbo:        Framebuffer_Handle,
	src_attachment: i32,
	dst_attachment: i32,
	src_rect:       Rect,
	dst_rect:       Rect,
	color:          bool,
	depth:          bool,
	stencil:        bool,
	flip_x:         bool,
	flip_y:         bool,
	filter:         Filter_Mode,
}

@(private="package")
effective_validation_mode :: proc(ctx: ^Context) -> Validation_Mode {
	if ctx == nil {
		return .Off
	}
	if ctx.validation != .Default {
		return ctx.validation
	}
	when ODIN_DEBUG {
		return .Assert
	} else {
		return .Strict
	}
}

@(private="package")
store_last_error :: proc(ctx: ^Context, msg: string) {
	if ctx == nil {
		return
	}
	next_err := len(msg) > 0 ? strings.clone(msg, ctx.allocator) : ""
	if len(ctx.last_error) > 0 {
		delete(ctx.last_error, ctx.allocator)
	}
	ctx.last_error = next_err
}

@(private="package")
report_issue :: proc(ctx: ^Context, severity: Debug_Severity, category: Debug_Category, msg: string, can_assert: bool = false) {
	if ctx == nil {
		return
	}
	mode := effective_validation_mode(ctx)
	if severity == .Error {
		store_last_error(ctx, msg)
		ctx.stats.error_count += 1
	} else if severity == .Warning {
		ctx.stats.warning_count += 1
	}
	if mode != .Off {
		if ctx.debug_callback != nil {
			ctx.debug_callback(ctx, severity, category, msg, ctx.debug_user_data)
		} else {
			when ODIN_DEBUG {
				if severity != .Info {
					fmt.eprintf("[oregl %v/%v] %s\n", severity, category, msg)
				}
			}
		}
	}
	if can_assert && severity == .Error && mode == .Assert {
		assert(false, msg)
	}
}

@(private="package")
report_misuse :: proc(ctx: ^Context, category: Debug_Category, msg: string) {
	report_issue(ctx, .Error, category, msg, true)
}

@(private="package")
report_warning :: proc(ctx: ^Context, category: Debug_Category, msg: string) {
	report_issue(ctx, .Warning, category, msg, false)
}

@(private="package")
set_error :: proc(ctx: ^Context, msg: string) {
	report_issue(ctx, .Error, .Validation, msg, false)
}

clear_error :: proc(ctx: ^Context) {
	if ctx == nil {
		return
	}
	if len(ctx.last_error) > 0 {
		delete(ctx.last_error, ctx.allocator)
		ctx.last_error = ""
	}
}

set_debug_callback :: proc(ctx: ^Context, cb: Debug_Callback, user_data: rawptr = nil) {
	if ctx == nil {
		return
	}
	ctx.debug_callback = cb
	ctx.debug_user_data = user_data
}

set_validation_mode :: proc(ctx: ^Context, mode: Validation_Mode) {
	if ctx == nil {
		return
	}
	ctx.validation = mode
}

gl_error_string :: proc(err: GL_Enum) -> string {
	switch err {
	case GL_NO_ERROR:                      return "GL_NO_ERROR"
	case GL_INVALID_ENUM:                  return "GL_INVALID_ENUM"
	case GL_INVALID_VALUE:                 return "GL_INVALID_VALUE"
	case GL_INVALID_OPERATION:             return "GL_INVALID_OPERATION"
	case GL_INVALID_FRAMEBUFFER_OPERATION: return "GL_INVALID_FRAMEBUFFER_OPERATION"
	case GL_OUT_OF_MEMORY:                 return "GL_OUT_OF_MEMORY"
	}
	return "GL_UNKNOWN_ERROR"
}

check_gl_errors :: proc(ctx: ^Context, site: string = "") -> GL_Enum {
	if ctx == nil || ctx.context_lost {
		return GL_NO_ERROR
	}
	first := GL_NO_ERROR
	for _ in 0 ..< 32 {
		err := ctx.backend.get_error(&ctx.backend)
		if err == GL_NO_ERROR {
			break
		}
		if first == GL_NO_ERROR {
			first = err
		}
		buf: [256]byte
		msg: string
		if len(site) > 0 {
			msg = fmt.bprintf(buf[:], "GL error %s (0x%X) at %s", gl_error_string(err), u32(err), site)
		} else {
			msg = fmt.bprintf(buf[:], "GL error %s (0x%X)", gl_error_string(err), u32(err))
		}
		report_issue(ctx, .Error, .GL_Driver, msg, false)
	}
	return first
}

flush :: proc(ctx: ^Context) {
	if ctx == nil || ctx.context_lost {
		return
	}
	if ctx.backend.flush != nil {
		ctx.backend.flush(&ctx.backend)
	}
}

finish :: proc(ctx: ^Context) {
	if ctx == nil || ctx.context_lost {
		return
	}
	if ctx.backend.finish != nil {
		ctx.backend.finish(&ctx.backend)
	}
}

push_debug_group :: proc(ctx: ^Context, label: string) {
	if ctx == nil || ctx.context_lost {
		return
	}
	if ctx.backend.push_debug_group != nil {
		ctx.backend.push_debug_group(&ctx.backend, label)
	}
}

pop_debug_group :: proc(ctx: ^Context) {
	if ctx == nil || ctx.context_lost {
		return
	}
	if ctx.backend.pop_debug_group != nil {
		ctx.backend.pop_debug_group(&ctx.backend)
	}
}

buffer_is_valid :: proc(ctx: ^Context, h: Buffer_Handle) -> bool {
	return ctx != nil && pool_is_valid(&ctx.buffers, Handle(h))
}

elements_is_valid :: proc(ctx: ^Context, h: Elements_Handle) -> bool {
	return ctx != nil && pool_is_valid(&ctx.elements, Handle(h))
}

texture_is_valid :: proc(ctx: ^Context, h: Texture_Handle) -> bool {
	return ctx != nil && pool_is_valid(&ctx.textures, Handle(h))
}

sampler_is_valid :: proc(ctx: ^Context, h: Sampler_Handle) -> bool {
	return ctx != nil && pool_is_valid(&ctx.samplers, Handle(h))
}

renderbuffer_is_valid :: proc(ctx: ^Context, h: Renderbuffer_Handle) -> bool {
	return ctx != nil && pool_is_valid(&ctx.renderbuffers, Handle(h))
}

framebuffer_is_valid :: proc(ctx: ^Context, h: Framebuffer_Handle) -> bool {
	return ctx != nil && pool_is_valid(&ctx.framebuffers, Handle(h))
}

framebuffer_cube_is_valid :: proc(ctx: ^Context, h: Framebuffer_Cube_Handle) -> bool {
	return ctx != nil && pool_is_valid(&ctx.framebuffer_cubes, Handle(h))
}

vao_is_valid :: proc(ctx: ^Context, h: VAO_Handle) -> bool {
	return ctx != nil && pool_is_valid(&ctx.vaos, Handle(h))
}

command_is_valid :: proc(ctx: ^Context, h: Command_Handle) -> bool {
	return ctx != nil && pool_is_valid(&ctx.commands, Handle(h))
}

query_is_valid :: proc(ctx: ^Context, h: Query_Handle) -> bool {
	return ctx != nil && pool_is_valid(&ctx.queries, Handle(h))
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
	ctx.validation = actual_opts.validation
	ctx.debug_callback = actual_opts.debug_callback
	ctx.debug_user_data = actual_opts.debug_user_data
	ctx.warn_missing_uniforms = actual_opts.warn_missing_uniforms
	ctx.check_gl_errors_flag = actual_opts.check_gl_errors
	ctx.gl_debug_output = actual_opts.gl_debug_output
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
	pool_init(&ctx.fences, allocator)
	ctx.programs = make([dynamic]Program_Entry, allocator)
	ctx.shader_includes = make(map[string]string, 8, allocator)
	ctx.global_defines = make([dynamic]Shader_Define, allocator)
	ctx.scoped_uniforms = make([dynamic]Uniform_Binding, allocator)
	ctx.scoped_ubos = make([dynamic]UBO_Binding, allocator)
	ctx.scoped_attribs = make([dynamic]Attribute_Desc, allocator)
	ctx.scope_owned_uniforms = make([dynamic]Uniform_Binding, allocator)
	ctx.scope_owned_ubos = make([dynamic]UBO_Binding, allocator)
	ctx.scope_owned_attribs = make([dynamic]Attribute_Desc, allocator)
	ctx.timer.query_pool = make([dynamic]u32, allocator)
	ctx.timer.pending_queries = make([dynamic]u32, allocator)
	ctx.timer.pending_stats = make([dynamic]Pending_Timer_Stat, allocator)
	ctx.timer.time_sum_buf = make([dynamic]u64, allocator)
	ctx.timer.query_ptr_buf = make([dynamic]int, allocator)

	ctx.empty_vao = ctx.backend.create_vao(&ctx.backend)
	ctx.scratch_vao = ctx.backend.create_vao(&ctx.backend)
	if ctx.empty_vao == 0 || ctx.scratch_vao == 0 {
		destroy(ctx)
		return nil, false
	}

	want_gl_dbg := ctx.gl_debug_output
	when ODIN_DEBUG {
		if !want_gl_dbg && effective_validation_mode(ctx) != .Off {
			want_gl_dbg = true
		}
	}
	if want_gl_dbg && ctx.backend.enable_debug_output != nil {
		_ = ctx.backend.enable_debug_output(&ctx.backend, ctx, true)
	}

	def_state := default_pipeline_state(ctx.width, ctx.height)
	ctx.next_state = def_state
	ctx.current_state = def_state
	refresh(ctx)

	return ctx, true
}

@(private="package")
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

@(private="package")
query_limits :: proc(ctx: ^Context) {
	free_limit_strings(ctx)
	b := &ctx.backend
	v_str := b.get_string(b, GL_VENDOR)
	r_str := b.get_string(b, GL_RENDERER)
	ver_str := b.get_string(b, GL_VERSION)
	glsl_str := b.get_string(b, GL_SHADING_LANGUAGE_VERSION)
	color_buffer_float := b.enable_extension(b, "EXT_color_buffer_float")
	color_buffer_half_float := b.enable_extension(b, "EXT_color_buffer_half_float") || color_buffer_float
	ctx.limits = Limits{
		max_texture_size                = b.get_integer(b, GL_MAX_TEXTURE_SIZE),
		max_cube_map_size               = b.get_integer(b, GL_MAX_CUBE_MAP_TEXTURE_SIZE),
		max_3d_texture_size             = b.get_integer(b, GL_MAX_3D_TEXTURE_SIZE),
		max_array_texture_layers        = b.get_integer(b, GL_MAX_ARRAY_TEXTURE_LAYERS),
		max_renderbuffer_size           = b.get_integer(b, GL_MAX_RENDERBUFFER_SIZE),
		max_texture_units               = min(b.get_integer(b, GL_MAX_TEXTURE_IMAGE_UNITS), i32(MAX_TEXTURE_UNITS)),
		max_combined_tex_units          = b.get_integer(b, GL_MAX_COMBINED_TEXTURE_IMAGE_UNITS),
		max_vertex_attribs              = min(b.get_integer(b, GL_MAX_VERTEX_ATTRIBS), i32(MAX_VERTEX_ATTRIBS)),
		max_draw_buffers                = min(b.get_integer(b, GL_MAX_DRAW_BUFFERS), i32(MAX_COLOR_ATTACHMENTS)),
		max_color_attachments           = min(b.get_integer(b, GL_MAX_COLOR_ATTACHMENTS), i32(MAX_COLOR_ATTACHMENTS)),
		max_ubo_bindings                = min(b.get_integer(b, GL_MAX_UNIFORM_BUFFER_BINDINGS), i32(MAX_UBO_BINDINGS)),
		max_uniform_block_size          = b.get_integer(b, GL_MAX_UNIFORM_BLOCK_SIZE),
		uniform_buffer_offset_alignment = b.get_integer(b, GL_UNIFORM_BUFFER_OFFSET_ALIGNMENT),
		max_samples                     = b.get_integer(b, GL_MAX_SAMPLES),
		max_tf_separate_attribs         = b.get_integer(b, GL_MAX_TRANSFORM_FEEDBACK_SEPARATE_ATTRIBS),
		max_viewport_dims               = b.get_integer2(b, GL_MAX_VIEWPORT_DIMS),
		max_varying_vectors             = b.get_integer(b, GL_MAX_VARYING_VECTORS),
		max_anisotropy                  = 1.0,
		color_buffer_float              = color_buffer_float,
		color_buffer_half_float         = color_buffer_half_float,
		float_blend                     = b.enable_extension(b, "EXT_float_blend"),
		texture_float_linear            = b.enable_extension(b, "OES_texture_float_linear"),
		compressed_texture_s3tc         = b.enable_extension(b, "WEBGL_compressed_texture_s3tc"),
		compressed_texture_etc          = b.enable_extension(b, "WEBGL_compressed_texture_etc"),
		compressed_texture_astc         = b.enable_extension(b, "WEBGL_compressed_texture_astc"),
		timer_query                     = b.enable_extension(b, "EXT_disjoint_timer_query_webgl2"),
		is_webgl2                       = b.kind == .WebGL2,
		vendor                          = len(v_str) > 0 ? strings.clone(v_str, ctx.allocator) : "",
		renderer                        = len(r_str) > 0 ? strings.clone(r_str, ctx.allocator) : "",
		version                         = len(ver_str) > 0 ? strings.clone(ver_str, ctx.allocator) : "",
		glsl_version                    = len(glsl_str) > 0 ? strings.clone(glsl_str, ctx.allocator) : "",
	}
	if b.enable_extension(b, "EXT_texture_filter_anisotropic") {
		aniso := b.get_float(b, GL_MAX_TEXTURE_MAX_ANISOTROPY_EXT)
		if !math.is_nan(aniso) && aniso >= 1.0 {
			ctx.limits.max_anisotropy = aniso
		}
	}
	if ctx.limits.max_texture_size <= 0 {
		ctx.limits.max_texture_size = 2048
	}
	if ctx.limits.max_cube_map_size <= 0 {
		ctx.limits.max_cube_map_size = ctx.limits.max_texture_size
	}
	if ctx.limits.max_3d_texture_size <= 0 {
		ctx.limits.max_3d_texture_size = 256
	}
	if ctx.limits.max_array_texture_layers <= 0 {
		ctx.limits.max_array_texture_layers = 256
	}
	if ctx.limits.max_renderbuffer_size <= 0 {
		ctx.limits.max_renderbuffer_size = ctx.limits.max_texture_size
	}
	if ctx.limits.max_texture_units <= 0 {
		ctx.limits.max_texture_units = 8
	}
	if ctx.limits.max_vertex_attribs <= 0 {
		ctx.limits.max_vertex_attribs = 16
	}
	if ctx.limits.max_draw_buffers <= 0 {
		ctx.limits.max_draw_buffers = 1
	}
	if ctx.limits.max_color_attachments <= 0 {
		ctx.limits.max_color_attachments = 1
	}
	if ctx.limits.max_ubo_bindings <= 0 {
		ctx.limits.max_ubo_bindings = 12
	}
	if ctx.limits.max_uniform_block_size <= 0 {
		ctx.limits.max_uniform_block_size = 16384
	}
	if ctx.limits.uniform_buffer_offset_alignment <= 0 {
		ctx.limits.uniform_buffer_offset_alignment = 256
	}
	if ctx.limits.max_tf_separate_attribs <= 0 {
		ctx.limits.max_tf_separate_attribs = 4
	}
	if ctx.limits.max_viewport_dims[0] <= 0 || ctx.limits.max_viewport_dims[1] <= 0 {
		ctx.limits.max_viewport_dims = {ctx.limits.max_texture_size, ctx.limits.max_texture_size}
	}
}

destroy :: proc(ctx: ^Context) {
	if ctx == nil {
		return
	}

	if ctx.pass_depth > 0 {
		report_warning(ctx, .Lifecycle, "oregl.destroy called with unclosed pass_begin frames")
		for ctx.pass_depth > 0 {
			pass_end(ctx)
		}
	}

	if ctx.scope_depth > 0 {
		report_warning(ctx, .Lifecycle, "oregl.destroy called with unclosed scope_begin frames")
		for ctx.scope_depth > 0 {
			scope_end(ctx)
		}
	}

	if ctx.backend.enable_debug_output != nil {
		_ = ctx.backend.enable_debug_output(&ctx.backend, ctx, false)
	}

	for i in 0 ..< len(ctx.fences.slots) {
		slot := &ctx.fences.slots[i]
		if slot.alive {
			h := Handle{id = u32(i + 1), gen = slot.gen}
			fence_destroy(ctx, handle_to_sync_id(h))
		}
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

	if !ctx.context_lost {
		if ctx.scratch_vao != 0 {
			ctx.backend.delete_vao(&ctx.backend, ctx.scratch_vao)
		}
		if ctx.empty_vao != 0 {
			ctx.backend.delete_vao(&ctx.backend, ctx.empty_vao)
		}
	}
	ctx.scratch_vao = 0
	ctx.empty_vao = 0

	pool_destroy(&ctx.fences)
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

	if !ctx.context_lost {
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
	}
	delete(ctx.timer.query_pool)
	delete(ctx.timer.pending_queries)
	delete(ctx.timer.pending_stats)
	delete(ctx.timer.time_sum_buf)
	delete(ctx.timer.query_ptr_buf)

	free_uniform_bindings(ctx, ctx.scope_owned_uniforms[:])
	free_ubo_bindings(ctx, ctx.scope_owned_ubos[:])
	free_attributes(ctx, ctx.scope_owned_attribs[:])
	delete(ctx.scope_owned_uniforms)
	delete(ctx.scope_owned_ubos)
	delete(ctx.scope_owned_attribs)
	delete(ctx.scoped_uniforms)
	delete(ctx.scoped_ubos)
	delete(ctx.scoped_attribs)
	for k, v in ctx.shader_includes {
		delete(k, ctx.allocator)
		delete(v, ctx.allocator)
	}
	delete(ctx.shader_includes)
	for d in ctx.global_defines {
		delete(d.name, ctx.allocator)
		delete(d.value, ctx.allocator)
	}
	delete(ctx.global_defines)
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
		report_misuse(ctx, .Validation, "resize requires positive width and height")
		return
	}
	ctx.width = width
	ctx.height = height
	if ctx.backend.set_drawing_buffer_size != nil {
		ctx.backend.set_drawing_buffer_size(&ctx.backend, width, height)
	}
	if ctx.next_state.framebuffer.id == 0 {
		if ctx.next_state.viewport.use_full_fb {
			ctx.next_state.viewport.x = 0
			ctx.next_state.viewport.y = 0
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

@(private="package")
record_draw_call :: proc(ctx: ^Context) {
	ctx.stats.draw_calls += 1
	ctx.stats.frame_draw_calls += 1
}

@(private="package")
record_state_change :: proc(ctx: ^Context) {
	ctx.stats.state_changes += 1
	ctx.stats.frame_state_changes += 1
}

begin_frame :: proc(ctx: ^Context, dt: f64) {
	if ctx == nil {
		return
	}
	if ctx.scope_depth > 0 || ctx.profile_scope_depth > 0 {
		report_misuse(ctx, .Lifecycle, "begin_frame called with unclosed scope_begin frames")
	}
	if ctx.tf_active {
		report_misuse(ctx, .Lifecycle, "begin_frame called while transform feedback is active")
	}
	for active in ctx.active_query_targets {
		if active {
			report_misuse(ctx, .Lifecycle, "begin_frame called with an active unended query")
			break
		}
	}
	ctx.stats.last_frame_draw_calls = ctx.stats.frame_draw_calls
	ctx.stats.last_frame_state_changes = ctx.stats.frame_state_changes
	ctx.stats.frame_draw_calls = 0
	ctx.stats.frame_state_changes = 0
	ctx.tick += 1
	ctx.time += dt
	if ctx.backend.kind == .WebGL2 && !ctx.context_lost {
		w, h := ctx.backend.drawing_buffer_size(&ctx.backend)
		if w > 0 && h > 0 && (w != ctx.width || h != ctx.height) {
			resize(ctx, w, h)
		}
	}
	_ = poll_timers(ctx)
	if ctx.check_gl_errors_flag {
		_ = check_gl_errors(ctx, "begin_frame")
	}
}

poll :: proc(ctx: ^Context) {
	if ctx == nil || ctx.context_lost {
		return
	}
	if ctx.state_dirty {
		_ = sync_pipeline_state(ctx, ctx.next_state)
		ctx.state_dirty = false
	}
	_ = poll_timers(ctx)
	if ctx.check_gl_errors_flag {
		_ = check_gl_errors(ctx, "poll")
	}
}

refresh :: proc(ctx: ^Context) {
	if ctx == nil || ctx.context_lost {
		return
	}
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
	b.bind_buffer(b, GL_PIXEL_PACK_BUFFER, 0)
	b.bind_buffer(b, GL_PIXEL_UNPACK_BUFFER, 0)
	b.pixel_store_i(b, GL_UNPACK_ALIGNMENT, 4)
	b.pixel_store_i(b, GL_PACK_ALIGNMENT, 4)
	b.pixel_store_i(b, GL_UNPACK_ROW_LENGTH, 0)
	b.pixel_store_i(b, GL_UNPACK_SKIP_ROWS, 0)
	b.pixel_store_i(b, GL_UNPACK_SKIP_PIXELS, 0)
	b.pixel_store_i(b, GL_PACK_ROW_LENGTH, 0)
	b.pixel_store_i(b, GL_PACK_SKIP_ROWS, 0)
	b.pixel_store_i(b, GL_PACK_SKIP_PIXELS, 0)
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
	if ctx == nil || ctx.context_lost {
		return
	}
	ctx.context_lost = true
	ctx.tf_active = false
	ctx.active_query_targets = {}
	timer_reset_without_delete(ctx)
	for i in 0 ..< ctx.scope_depth {
		ctx.scope_stack[i].profile_query_start = 0
		ctx.scope_stack[i].profile_had_gpu = false
		ctx.scope_stack[i].profile_sum_ns = 0
		ctx.scope_stack[i].profile_disjoint = true
	}
	ctx.empty_vao = 0
	ctx.scratch_vao = 0
	ctx.current_program = 0
	ctx.current_vao = 0
	for &slot in ctx.queries.slots {
		if slot.alive {
			slot.item.gl_id = 0
			slot.item.active = false
			slot.item.has_ended = false
			slot.item.pending = false
		}
	}
	for &slot in ctx.fences.slots {
		if slot.alive {
			slot.item.gl_sync = 0
		}
	}
	for &slot in ctx.buffers.slots {
		if slot.alive { slot.item.gl_id = 0 }
	}
	for &slot in ctx.elements.slots {
		if slot.alive { slot.item.gl_id = 0 }
	}
	for &slot in ctx.textures.slots {
		if slot.alive { slot.item.gl_id = 0 }
	}
	for &slot in ctx.samplers.slots {
		if slot.alive { slot.item.gl_id = 0 }
	}
	for &slot in ctx.renderbuffers.slots {
		if slot.alive { slot.item.gl_id = 0 }
	}
	for &slot in ctx.framebuffers.slots {
		if slot.alive { slot.item.gl_id = 0 }
	}
	for &slot in ctx.vaos.slots {
		if slot.alive {
			slot.item.gl_id = 0
			slot.item.bound_ebo_gl = 0
		}
	}
	for &p in ctx.programs {
		if p.alive { p.gl_id = 0 }
	}
	if ctx.backend.kind == .Mock {
		if ms := mock_state(ctx); ms != nil {
			mock_reset_live_objects(ms)
		}
	}
	if ctx.on_context_lost != nil {
		ctx.on_context_lost(ctx, ctx.callback_user_data)
	}
}

notify_context_restored :: proc(ctx: ^Context) {
	if ctx == nil {
		return
	}
	if !ctx.context_lost {
		report_warning(ctx, .Lifecycle, "notify_context_restored called while context was not lost")
		return
	}
	ctx.context_lost = false
	for _ in 0 ..< 32 {
		if ctx.backend.get_error(&ctx.backend) == GL_NO_ERROR {
			break
		}
	}
	query_limits(ctx)

	ctx.empty_vao = ctx.backend.create_vao(&ctx.backend)
	ctx.scratch_vao = ctx.backend.create_vao(&ctx.backend)
	ctx.scratch_attrib_mask = 0
	if ctx.empty_vao == 0 || ctx.scratch_vao == 0 {
		set_error(ctx, "failed to recreate internal VAOs during context restore")
		return
	}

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
	if ctx.context_lost {
		return
	}
	target_fb := ctx.next_state.framebuffer
	fb_changed := false
	if v, has := fb.?; has {
		if v.id != 0 && !pool_is_valid(&ctx.framebuffers, Handle(v)) {
			report_misuse(ctx, .Framebuffer, "clear_depth_stencil called with invalid Framebuffer_Handle")
			return
		}
		fb_changed = v != target_fb
		target_fb = v
	}
	target_state := ctx.next_state
	target_state.framebuffer = target_fb
	target_state.rasterizer_discard = false
	if fb_changed {
		target_state.scissor.use_full_fb = true
		fw, fh := framebuffer_dimensions(ctx, target_fb)
		target_state.scissor.box = Rect{0, 0, fw, fh}
	}
	target_state.depth.mask = true
	target_state.stencil.mask_front = 0xFFFFFFFF
	target_state.stencil.mask_back = 0xFFFFFFFF
	if !sync_pipeline_state(ctx, target_state) {
		return
	}
	ctx.backend.clear_buffer_fi(&ctx.backend, GL_DEPTH_STENCIL, 0, depth, stencil)
	ctx.state_dirty = true
}

framebuffer_invalidate :: proc(ctx: ^Context, fb: Framebuffer_Handle, color: bool = false, depth: bool = true, stencil: bool = true) {
	if ctx.context_lost {
		return
	}
	atts: [MAX_COLOR_ATTACHMENTS + 2]GL_Enum
	n := 0
	fb_gl: u32 = 0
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
			report_misuse(ctx, .Framebuffer, "framebuffer_invalidate called with invalid Framebuffer_Handle")
			return
		}
		fb_gl = res.gl_id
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

@(private="package")
handle_to_sync_id :: proc(h: Handle) -> Sync_Id {
	return Sync_Id((u64(h.gen) << 32) | u64(h.id))
}

@(private="package")
sync_id_to_handle :: proc(id: Sync_Id) -> Handle {
	return Handle{id = u32(u64(id) & 0xFFFFFFFF), gen = u32(u64(id) >> 32)}
}

fence_create :: proc(ctx: ^Context) -> Sync_Id {
	if ctx == nil || ctx.context_lost {
		return 0
	}
	gl_sync := ctx.backend.fence_sync(&ctx.backend)
	if gl_sync == 0 {
		set_error(ctx, "failed to create GL fence sync")
		return 0
	}
	h := pool_alloc(&ctx.fences, Fence_Resource{gl_sync = gl_sync})
	ctx.stats.fence_count += 1
	return handle_to_sync_id(h)
}

fence_is_signaled :: proc(ctx: ^Context, id: Sync_Id) -> bool {
	if ctx == nil || ctx.context_lost {
		return false
	}
	res, ok := pool_get(&ctx.fences, sync_id_to_handle(id))
	if !ok || res.gl_sync == 0 {
		report_misuse(ctx, .Resource, "fence_is_signaled called with invalid Sync_Id")
		return false
	}
	return ctx.backend.client_wait_sync(&ctx.backend, res.gl_sync, 0)
}

fence_wait :: proc(ctx: ^Context, id: Sync_Id, timeout_ns: u64 = 1_000_000_000) -> bool {
	if ctx == nil || ctx.context_lost {
		return false
	}
	res, ok := pool_get(&ctx.fences, sync_id_to_handle(id))
	if !ok || res.gl_sync == 0 {
		report_misuse(ctx, .Resource, "fence_wait called with invalid Sync_Id")
		return false
	}
	return ctx.backend.client_wait_sync(&ctx.backend, res.gl_sync, timeout_ns)
}

fence_destroy :: proc(ctx: ^Context, id: Sync_Id) {
	if ctx == nil || id == 0 {
		return
	}
	res, ok := pool_free(&ctx.fences, sync_id_to_handle(id))
	if !ok {
		report_misuse(ctx, .Resource, "fence_destroy called with invalid or already-destroyed Sync_Id")
		return
	}
	if res.gl_sync != 0 && !ctx.context_lost {
		ctx.backend.delete_sync(&ctx.backend, res.gl_sync)
	}
	ctx.stats.fence_count -= 1
}

@(private="package")
query_target_slot :: proc(target: Query_Target) -> int {
	switch target {
	case .Any_Samples_Passed, .Any_Samples_Passed_Conservative:
		return 0
	case .Transform_Feedback_Primitives_Written:
		return 1
	case .Time_Elapsed:
		return 2
	}
	return 0
}

query_create :: proc(ctx: ^Context, target: Query_Target = .Any_Samples_Passed) -> (Query_Handle, bool) {
	if ctx.context_lost {
		set_error(ctx, "query_create called while context is lost")
		return {}, false
	}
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
	if ctx.context_lost {
		return false
	}
	res, ok := pool_get(&ctx.queries, Handle(handle))
	if !ok {
		report_misuse(ctx, .Resource, "query_begin called with invalid Query_Handle")
		return false
	}
	if res.active {
		report_misuse(ctx, .Resource, "query_begin called on already-active query")
		return false
	}
	slot := query_target_slot(res.target)
	if ctx.active_query_targets[slot] {
		report_misuse(ctx, .Resource, "query_begin called while another query on the same target is active")
		return false
	}
	if res.target == .Time_Elapsed {
		if !ctx.limits.timer_query || ctx.timer.gpu_query_active {
			report_misuse(ctx, .Resource, "query_begin(Time_Elapsed) called while GPU timer query is active or unsupported")
			return false
		}
		ctx.timer.gpu_query_active = true
	}
	ctx.backend.begin_query(&ctx.backend, query_target_to_gl(res.target), res.gl_id)
	res.active = true
	res.has_ended = false
	res.pending = true
	ctx.active_query_targets[slot] = true
	return true
}

query_end :: proc(ctx: ^Context, handle: Query_Handle) -> bool {
	if ctx.context_lost {
		return false
	}
	res, ok := pool_get(&ctx.queries, Handle(handle))
	if !ok {
		report_misuse(ctx, .Resource, "query_end called with invalid Query_Handle")
		return false
	}
	if !res.active {
		report_misuse(ctx, .Resource, "query_end called on query that is not active")
		return false
	}
	ctx.backend.end_query(&ctx.backend, query_target_to_gl(res.target))
	res.active = false
	res.has_ended = true
	ctx.active_query_targets[query_target_slot(res.target)] = false
	if res.target == .Time_Elapsed {
		ctx.timer.gpu_query_active = false
	}
	return true
}

query_is_pending :: proc(ctx: ^Context, handle: Query_Handle) -> bool {
	if ctx == nil || ctx.context_lost {
		return false
	}
	res, ok := pool_get(&ctx.queries, Handle(handle))
	if !ok {
		return false
	}
	return res.pending
}

query_result_available :: proc(ctx: ^Context, handle: Query_Handle) -> bool {
	if ctx.context_lost {
		return false
	}
	res, ok := pool_get(&ctx.queries, Handle(handle))
	if !ok {
		report_misuse(ctx, .Resource, "query_result_available called with invalid Query_Handle")
		return false
	}
	if res.active || !res.has_ended {
		report_misuse(ctx, .Resource, "query_result_available called before query_begin/query_end completed")
		return false
	}
	return ctx.backend.get_query_result_available(&ctx.backend, res.gl_id)
}

query_result :: proc(ctx: ^Context, handle: Query_Handle) -> (u32, bool) {
	if ctx.context_lost {
		return 0, false
	}
	res, ok := pool_get(&ctx.queries, Handle(handle))
	if !ok {
		report_misuse(ctx, .Resource, "query_result called with invalid Query_Handle")
		return 0, false
	}
	if res.active || !res.has_ended {
		report_misuse(ctx, .Resource, "query_result called before query_begin/query_end completed")
		return 0, false
	}
	res.pending = false
	return ctx.backend.get_query_result(&ctx.backend, res.gl_id), true
}

query_result_u64 :: proc(ctx: ^Context, handle: Query_Handle) -> (u64, bool) {
	if ctx.context_lost {
		return 0, false
	}
	res, ok := pool_get(&ctx.queries, Handle(handle))
	if !ok {
		report_misuse(ctx, .Resource, "query_result_u64 called with invalid Query_Handle")
		return 0, false
	}
	if res.active || !res.has_ended {
		report_misuse(ctx, .Resource, "query_result_u64 called before query_begin/query_end completed")
		return 0, false
	}
	res.pending = false
	return ctx.backend.get_query_result_u64(&ctx.backend, res.gl_id), true
}

query_destroy :: proc(ctx: ^Context, handle: Query_Handle) {
	if handle.id == 0 {
		return
	}
	res, ok := pool_free(&ctx.queries, Handle(handle))
	if !ok {
		return
	}
	if res.active {
		if !ctx.context_lost {
			ctx.backend.end_query(&ctx.backend, query_target_to_gl(res.target))
		}
		ctx.active_query_targets[query_target_slot(res.target)] = false
		if res.target == .Time_Elapsed {
			ctx.timer.gpu_query_active = false
		}
	}
	if res.gl_id != 0 && !ctx.context_lost {
		ctx.backend.delete_query(&ctx.backend, res.gl_id)
	}
	ctx.stats.query_count -= 1
}

@(private="package")
timer_reset_without_delete :: proc(ctx: ^Context) {
	runtime.clear_dynamic_array(&ctx.timer.query_pool)
	runtime.clear_dynamic_array(&ctx.timer.pending_queries)
	runtime.clear_dynamic_array(&ctx.timer.pending_stats)
	ctx.timer.gpu_query_active = false
}

@(private="package")
timer_alloc_query :: proc(ctx: ^Context) -> u32 {
	if len(ctx.timer.query_pool) > 0 {
		return pop(&ctx.timer.query_pool)
	}
	return ctx.backend.create_query(&ctx.backend)
}

@(private="package")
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

@(private="package")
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
					cmd.stats.last_gpu_time_ns = ps.sum_ns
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

@(private="package")
restore_queries :: proc(ctx: ^Context) {
	timer_reset_without_delete(ctx)
	ctx.active_query_targets = {}
	b := &ctx.backend
	for &slot in ctx.queries.slots {
		if !slot.alive {
			continue
		}
		slot.item.gl_id = b.create_query(b)
		slot.item.active = false
		slot.item.has_ended = false
		slot.item.pending = false
	}
}

@(private="package")
framebuffer_dimensions :: proc(ctx: ^Context, fb: Framebuffer_Handle) -> (i32, i32) {
	if fb.id == 0 {
		return ctx.width, ctx.height
	}
	if res, ok := pool_get(&ctx.framebuffers, Handle(fb)); ok {
		return res.width, res.height
	}
	return ctx.width, ctx.height
}

@(private="package")
framebuffer_color_attachment_format :: proc(ctx: ^Context, fb: Framebuffer_Handle, attachment: i32) -> (Texture_Format, bool) {
	if fb.id == 0 {
		if attachment != 0 {
			return .RGBA8, false
		}
		return .RGBA8, true
	}
	fb_res, ok := pool_get(&ctx.framebuffers, Handle(fb))
	if !ok || attachment < 0 || int(attachment) >= fb_res.color_count {
		return .RGBA8, false
	}
	if tex_res, tok := pool_get(&ctx.textures, Handle(fb_res.color_textures[attachment])); tok {
		return tex_res.format, true
	}
	if rb_res, rok := pool_get(&ctx.renderbuffers, Handle(fb_res.color_rbs[attachment])); rok {
		return rb_res.format, true
	}
	return .RGBA8, false
}

clear :: proc(ctx: ^Context, opts: Clear_Options) {
	if ctx.context_lost {
		return
	}
	target_fb := ctx.next_state.framebuffer
	fb_changed := false
	if fb, has_fb := opts.framebuffer.?; has_fb {
		if fb.id != 0 && !pool_is_valid(&ctx.framebuffers, Handle(fb)) {
			report_misuse(ctx, .Framebuffer, "clear called with invalid Framebuffer_Handle")
			return
		}
		fb_changed = fb != target_fb
		target_fb = fb
	}

	target_state := ctx.next_state
	target_state.framebuffer = target_fb
	target_state.rasterizer_discard = false
	if fb_changed {
		target_state.scissor.use_full_fb = true
		fw, fh := framebuffer_dimensions(ctx, target_fb)
		target_state.scissor.box = Rect{0, 0, fw, fh}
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

	if !sync_pipeline_state(ctx, target_state) {
		return
	}
	b.clear(b, mask)
	ctx.state_dirty = true
}

@(private="package")
prepare_typed_clear_attachment :: proc(ctx: ^Context, fb: Maybe(Framebuffer_Handle), attachment: i32, want_kind: int) -> bool {
	if ctx.context_lost {
		return false
	}
	target_fb := ctx.next_state.framebuffer
	fb_changed := false
	if v, has := fb.?; has {
		if v.id != 0 && !pool_is_valid(&ctx.framebuffers, Handle(v)) {
			report_misuse(ctx, .Framebuffer, "clear_color_attachment called with invalid Framebuffer_Handle")
			return false
		}
		fb_changed = v != target_fb
		target_fb = v
	}
	att_fmt, att_ok := framebuffer_color_attachment_format(ctx, target_fb, attachment)
	if !att_ok {
		report_misuse(ctx, .Framebuffer, "clear_color_attachment index out of range")
		return false
	}
	info := texture_format_info(att_fmt)
	if want_kind == 0 && info.is_integer {
		report_misuse(ctx, .Framebuffer, "clear_color_attachment_f32 cannot clear integer color attachment")
		return false
	}
	if want_kind == 1 && (!info.is_integer || info.pixel_type != GL_INT) {
		report_misuse(ctx, .Framebuffer, "clear_color_attachment_i32 requires a signed integer color attachment")
		return false
	}
	if want_kind == 2 && (!info.is_integer || info.pixel_type == GL_INT) {
		report_misuse(ctx, .Framebuffer, "clear_color_attachment_u32 requires an unsigned integer color attachment")
		return false
	}
	target_state := ctx.next_state
	target_state.framebuffer = target_fb
	target_state.rasterizer_discard = false
	if fb_changed {
		target_state.scissor.use_full_fb = true
		fw, fh := framebuffer_dimensions(ctx, target_fb)
		target_state.scissor.box = Rect{0, 0, fw, fh}
	}
	target_state.color_mask = {true, true, true, true}
	return sync_pipeline_state(ctx, target_state)
}

clear_color_attachment_f32 :: proc(ctx: ^Context, fb: Maybe(Framebuffer_Handle), attachment: i32, color: [4]f32) {
	if !prepare_typed_clear_attachment(ctx, fb, attachment, 0) {
		return
	}
	c := color
	ctx.backend.clear_buffer_fv(&ctx.backend, GL_COLOR, attachment, c[:])
	ctx.state_dirty = true
}

clear_color_attachment_i32 :: proc(ctx: ^Context, fb: Maybe(Framebuffer_Handle), attachment: i32, color: [4]i32) {
	if !prepare_typed_clear_attachment(ctx, fb, attachment, 1) {
		return
	}
	c := color
	ctx.backend.clear_buffer_iv(&ctx.backend, GL_COLOR, attachment, c[:])
	ctx.state_dirty = true
}

clear_color_attachment_u32 :: proc(ctx: ^Context, fb: Maybe(Framebuffer_Handle), attachment: i32, color: [4]u32) {
	if !prepare_typed_clear_attachment(ctx, fb, attachment, 2) {
		return
	}
	c := color
	ctx.backend.clear_buffer_uiv(&ctx.backend, GL_COLOR, attachment, c[:])
	ctx.state_dirty = true
}

@(private="package")
apply_object_label :: proc(ctx: ^Context, identifier: GL_Enum, id: u32, label: string) {
	if ctx == nil || ctx.context_lost || id == 0 || len(label) == 0 || ctx.backend.object_label == nil {
		return
	}
	ctx.backend.object_label(&ctx.backend, identifier, id, label)
}

@(private="package")
replace_label :: proc(ctx: ^Context, dst: ^string, new_label: string) {
	if len(dst^) > 0 {
		delete(dst^, ctx.allocator)
		dst^ = ""
	}
	if len(new_label) > 0 {
		dst^ = strings.clone(new_label, ctx.allocator)
	}
}

@(private="package")
f32_to_f16_bits :: proc(v: f32) -> u16 {
	bits := transmute(u32)v
	sign := u16((bits >> 16) & 0x8000)
	raw_exp := (bits >> 23) & 0xFF
	mant := bits & 0x7FFFFF
	if raw_exp == 0xFF {
		if mant != 0 {
			return sign | 0x7E00
		}
		return sign | 0x7C00
	}
	exp := i32(raw_exp) - 127 + 15
	if exp <= 0 {
		if exp < -10 {
			return sign
		}
		mant = (mant | 0x800000) >> u32(1 - exp)
		return sign | u16((mant + 0x1000) >> 13)
	}
	if exp >= 31 {
		return sign | 0x7C00
	}
	rounded := (u32(exp) << 10) + ((mant + 0x1000) >> 13)
	if rounded >= 0x7C00 {
		return sign | 0x7C00
	}
	return sign | u16(rounded)
}

@(private="package")
Readback_Transfer :: struct {
	gl_format:    GL_Enum,
	gl_type:      GL_Enum,
	bpp:          i32,
	needs_repack: bool,
	valid:        bool,
}

@(private="package")
resolve_readback_transfer :: proc(ctx: ^Context, fmt: Texture_Format) -> Readback_Transfer {
	info := texture_format_info(fmt)
	if info.is_compressed {
		return Readback_Transfer{valid = false}
	}
	if !ctx.limits.is_webgl2 {
		return Readback_Transfer{
			gl_format    = info.format,
			gl_type      = info.pixel_type,
			bpp          = info.bytes_per_pixel,
			needs_repack = false,
			valid        = true,
		}
	}
	if info.is_depth || info.is_stencil || fmt == .R11F_G11F_B10F {
		return Readback_Transfer{valid = false}
	}
	webgl_direct := (info.format == GL_RGBA && (info.pixel_type == GL_UNSIGNED_BYTE || info.pixel_type == GL_FLOAT)) ||
		(info.format == GL_RGBA_INTEGER && (info.pixel_type == GL_INT || info.pixel_type == GL_UNSIGNED_INT))
	if webgl_direct {
		return Readback_Transfer{
			gl_format    = info.format,
			gl_type      = info.pixel_type,
			bpp          = info.bytes_per_pixel,
			needs_repack = false,
			valid        = true,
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
			valid        = true,
		}
	}
	if info.is_float && (info.pixel_type == GL_FLOAT || info.pixel_type == GL_HALF_FLOAT) {
		return Readback_Transfer{
			gl_format    = GL_RGBA,
			gl_type      = GL_FLOAT,
			bpp          = 16,
			needs_repack = true,
			valid        = true,
		}
	}
	if !info.is_float && !info.is_depth && !info.is_stencil && !info.is_compressed {
		return Readback_Transfer{
			gl_format    = GL_RGBA,
			gl_type      = GL_UNSIGNED_BYTE,
			bpp          = 4,
			needs_repack = true,
			valid        = true,
		}
	}
	return Readback_Transfer{valid = false}
}

@(private="package")
repack_readback_pixels :: proc(fmt: Texture_Format, pixel_count: int, src: []byte, dst: []byte) {
	info := texture_format_info(fmt)
	ch := int(info.channels)
	if info.is_integer {
		if info.pixel_type == GL_UNSIGNED_BYTE {
			for p in 0 ..< pixel_count {
				for c in 0 ..< ch {
					val: u32
					mem.copy_non_overlapping(&val, &src[p * 16 + c * 4], 4)
					dst[p * ch + c] = u8(val)
				}
			}
		} else if info.pixel_type == GL_UNSIGNED_SHORT {
			for p in 0 ..< pixel_count {
				for c in 0 ..< ch {
					val: u32
					mem.copy_non_overlapping(&val, &src[p * 16 + c * 4], 4)
					u16_val := u16(val)
					mem.copy_non_overlapping(&dst[(p * ch + c) * 2], &u16_val, 2)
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
			for p in 0 ..< pixel_count {
				for c in 0 ..< ch {
					fval: f32
					mem.copy_non_overlapping(&fval, &src[p * 16 + c * 4], 4)
					hval := f32_to_f16_bits(fval)
					mem.copy_non_overlapping(&dst[(p * ch + c) * 2], &hval, 2)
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
	if ctx.context_lost {
		set_error(ctx, "read_pixels called while context is lost")
		return false
	}
	target_fb := ctx.next_state.framebuffer
	if fb, has := opts.framebuffer.?; has {
		target_fb = fb
	}

	if opts.x < 0 || opts.y < 0 || opts.width < 0 || opts.height < 0 {
		report_misuse(ctx, .Framebuffer, "read_pixels requires non-negative x, y, width, and height")
		return false
	}

	fmt_to_use := Texture_Format.RGBA8
	fb_gl_id: u32 = 0
	fw, fh: i32
	if target_fb.id != 0 {
		fb_res, ok := pool_get(&ctx.framebuffers, Handle(target_fb))
		if !ok {
			report_misuse(ctx, .Framebuffer, "read_pixels called with invalid Framebuffer_Handle")
			return false
		}
		if fb_res.samples > 1 {
			report_misuse(ctx, .Framebuffer, "read_pixels cannot read directly from a multisampled framebuffer")
			return false
		}
		att := opts.attachment
		if att < 0 || int(att) >= fb_res.color_count {
			report_misuse(ctx, .Framebuffer, "read_pixels attachment index out of range")
			return false
		}
		fw = fb_res.width
		fh = fb_res.height
		fb_gl_id = fb_res.gl_id
		if tex_res, tok := pool_get(&ctx.textures, Handle(fb_res.color_textures[att])); tok {
			fmt_to_use = tex_res.format
		} else if rb_res, rok := pool_get(&ctx.renderbuffers, Handle(fb_res.color_rbs[att])); rok {
			if rb_res.samples > 1 {
				report_misuse(ctx, .Framebuffer, "read_pixels cannot read directly from a multisampled renderbuffer")
				return false
			}
			fmt_to_use = rb_res.format
		}
	} else {
		if opts.attachment != 0 {
			report_misuse(ctx, .Framebuffer, "read_pixels non-zero attachment is invalid on default framebuffer")
			return false
		}
		fw = ctx.width
		fh = ctx.height
	}

	w := opts.width > 0 ? opts.width : fw - opts.x
	h := opts.height > 0 ? opts.height : fh - opts.y
	if w <= 0 || h <= 0 || i64(opts.x) + i64(w) > i64(fw) || i64(opts.y) + i64(h) > i64(fh) {
		report_misuse(ctx, .Framebuffer, "read_pixels rectangle is empty or out of framebuffer bounds")
		return false
	}

	if f, has_f := opts.format.?; has_f {
		fmt_to_use = f
	}

	info := texture_format_info(fmt_to_use)
	if info.is_compressed {
		report_misuse(ctx, .Framebuffer, "read_pixels cannot read compressed texture formats")
		return false
	}
	xfer := resolve_readback_transfer(ctx, fmt_to_use)
	if !xfer.valid {
		report_misuse(ctx, .Framebuffer, "read_pixels format is not supported on this backend")
		return false
	}

	needed_i64 := i64(w) * i64(h) * i64(info.bytes_per_pixel)
	if needed_i64 <= 0 || needed_i64 > i64(max(int)) || i64(len(dst)) < needed_i64 {
		report_misuse(ctx, .Framebuffer, "read_pixels destination buffer too small")
		return false
	}
	needed := int(needed_i64)

	b := &ctx.backend
	b.bind_buffer(b, GL_PIXEL_PACK_BUFFER, 0)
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

	if !xfer.needs_repack {
		b.read_pixels(b, opts.x, opts.y, w, h, xfer.gl_format, xfer.gl_type, dst[:needed])
		return true
	}

	pixel_count_i64 := i64(w) * i64(h)
	tmp_bytes_i64 := pixel_count_i64 * i64(xfer.bpp)
	if tmp_bytes_i64 <= 0 || tmp_bytes_i64 > i64(max(int)) {
		set_error(ctx, "read_pixels staging buffer size overflow")
		return false
	}
	pixel_count := int(pixel_count_i64)
	tmp := make([]byte, int(tmp_bytes_i64), ctx.allocator)
	defer delete(tmp, ctx.allocator)
	b.read_pixels(b, opts.x, opts.y, w, h, xfer.gl_format, xfer.gl_type, tmp)
	repack_readback_pixels(fmt_to_use, pixel_count, tmp, dst[:needed])
	return true
}

read_pixels_slice :: proc(ctx: ^Context, opts: Read_Options, dst: []$T) -> bool {
	return read_pixels(ctx, opts, slice.to_bytes(dst))
}

blit_framebuffer :: proc(ctx: ^Context, opts: Blit_Options) -> bool {
	if ctx.context_lost {
		set_error(ctx, "blit_framebuffer called while context is lost")
		return false
	}
	src_gl: u32 = 0
	dst_gl: u32 = 0
	src_is_int := false
	dst_is_int := false
	src_samples: i32 = 0
	dst_samples: i32 = 0
	src_color_count := 1
	dst_color_count := 1
	sw, sh := ctx.width, ctx.height
	dw, dh := ctx.width, ctx.height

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
	want_color := (mask & GL_COLOR_BUFFER_BIT) != 0

	if opts.src_fbo.id != 0 {
		res, ok := pool_get(&ctx.framebuffers, Handle(opts.src_fbo))
		if !ok {
			report_misuse(ctx, .Framebuffer, "blit_framebuffer called with invalid src_fbo")
			return false
		}
		src_gl = res.gl_id
		sw = res.width
		sh = res.height
		src_samples = res.samples
		src_color_count = res.color_count
		if want_color {
			if opts.src_attachment < 0 || int(opts.src_attachment) >= res.color_count {
				report_misuse(ctx, .Framebuffer, "blit_framebuffer src_attachment out of range")
				return false
			}
			if fmt, fok := framebuffer_color_attachment_format(ctx, opts.src_fbo, opts.src_attachment); fok {
				src_is_int = texture_format_info(fmt).is_integer
			}
		}
	} else if want_color && opts.src_attachment != 0 {
		report_misuse(ctx, .Framebuffer, "blit_framebuffer non-zero src_attachment is invalid on default framebuffer")
		return false
	}

	if opts.dst_fbo.id != 0 {
		res, ok := pool_get(&ctx.framebuffers, Handle(opts.dst_fbo))
		if !ok {
			report_misuse(ctx, .Framebuffer, "blit_framebuffer called with invalid dst_fbo")
			return false
		}
		dst_gl = res.gl_id
		dw = res.width
		dh = res.height
		dst_samples = res.samples
		dst_color_count = res.color_count
		if want_color {
			if opts.dst_attachment < 0 || int(opts.dst_attachment) >= res.color_count {
				report_misuse(ctx, .Framebuffer, "blit_framebuffer dst_attachment out of range")
				return false
			}
			if fmt, fok := framebuffer_color_attachment_format(ctx, opts.dst_fbo, opts.dst_attachment); fok {
				dst_is_int = texture_format_info(fmt).is_integer
			}
		}
	} else if want_color && opts.dst_attachment != 0 {
		report_misuse(ctx, .Framebuffer, "blit_framebuffer non-zero dst_attachment is invalid on default framebuffer")
		return false
	}

	if want_color && src_is_int != dst_is_int {
		report_misuse(ctx, .Framebuffer, "blit_framebuffer cannot blit between integer and non-integer color attachments")
		return false
	}
	if dst_samples > 1 {
		report_misuse(ctx, .Framebuffer, "blit_framebuffer cannot blit into a multisampled destination framebuffer")
		return false
	}

	sr := opts.src_rect
	if sr.w == 0 && sr.h == 0 && sr.x == 0 && sr.y == 0 {
		sr = Rect{0, 0, sw, sh}
	} else if sr.w <= 0 || sr.h <= 0 {
		report_misuse(ctx, .Framebuffer, "blit_framebuffer src_rect requires positive width and height (use flip_x/flip_y for flipped blits)")
		return false
	}
	dr := opts.dst_rect
	if dr.w == 0 && dr.h == 0 && dr.x == 0 && dr.y == 0 {
		dr = Rect{0, 0, dw, dh}
	} else if dr.w <= 0 || dr.h <= 0 {
		report_misuse(ctx, .Framebuffer, "blit_framebuffer dst_rect requires positive width and height (use flip_x/flip_y for flipped blits)")
		return false
	}

	if src_samples > 1 && (sr.w != dr.w || sr.h != dr.h || opts.flip_x || opts.flip_y) {
		report_misuse(ctx, .Framebuffer, "blit_framebuffer MSAA resolve requires matching non-flipped source and destination dimensions")
		return false
	}

	if opts.filter != .Nearest && opts.filter != .Linear {
		report_misuse(ctx, .Framebuffer, "blit_framebuffer filter must be .Nearest or .Linear")
		return false
	}
	flt := GL_NEAREST
	if opts.filter == .Linear {
		if mask != GL_COLOR_BUFFER_BIT || src_is_int {
			report_misuse(ctx, .Framebuffer, "blit_framebuffer .Linear filter is invalid for depth, stencil, or integer attachments")
			return false
		}
		flt = GL_LINEAR
	}

	dx0 := opts.flip_x ? dr.x + dr.w : dr.x
	dx1 := opts.flip_x ? dr.x : dr.x + dr.w
	dy0 := opts.flip_y ? dr.y + dr.h : dr.y
	dy1 := opts.flip_y ? dr.y : dr.y + dr.h

	b := &ctx.backend
	had_scissor := ctx.current_state.scissor.enable
	if had_scissor {
		b.disable(b, GL_SCISSOR_TEST)
	}
	defer if had_scissor {
		b.enable(b, GL_SCISSOR_TEST)
	}

	b.bind_framebuffer(b, GL_READ_FRAMEBUFFER, src_gl)
	if want_color {
		if src_gl != 0 {
			b.read_buffer(b, GL_Enum(u32(GL_COLOR_ATTACHMENT0) + u32(opts.src_attachment)))
		} else {
			b.read_buffer(b, GL_BACK)
		}
	} else if src_gl != 0 && src_color_count == 0 {
		b.read_buffer(b, GL_NONE)
	}
	b.bind_framebuffer(b, GL_DRAW_FRAMEBUFFER, dst_gl)
	if want_color && dst_gl != 0 && dst_color_count > 0 {
		dst_buf := [1]GL_Enum{GL_Enum(u32(GL_COLOR_ATTACHMENT0) + u32(opts.dst_attachment))}
		b.draw_buffers(b, dst_buf[:], false)
	}
	b.blit_framebuffer(b, sr.x, sr.y, sr.x + sr.w, sr.y + sr.h, dx0, dy0, dx1, dy1, mask, flt)

	if want_color && dst_gl != 0 {
		if dst_res, dok := pool_get(&ctx.framebuffers, Handle(opts.dst_fbo)); dok && dst_res.color_count > 0 {
			b.draw_buffers(b, dst_res.draw_bufs[:dst_res.color_count], false)
		}
	}
	cur_fb_id: u32 = 0
	if ctx.current_state.framebuffer.id != 0 {
		if cur_fb, ok := pool_get(&ctx.framebuffers, Handle(ctx.current_state.framebuffer)); ok {
			cur_fb_id = cur_fb.gl_id
		}
	}
	b.bind_framebuffer(b, GL_FRAMEBUFFER, cur_fb_id)
	return true
}
