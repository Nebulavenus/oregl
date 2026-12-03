package oregl

import "base:runtime"
import "core:strings"

Mock_Backend_State :: struct {
	allocator:           runtime.Allocator,
	width:               i32,
	height:              i32,
	next_id:             u32,
	live_buffers:        int,
	live_textures:       int,
	live_samplers:       int,
	live_renderbuffers:  int,
	live_framebuffers:   int,
	live_vaos:           int,
	live_shaders:        int,
	live_programs:       int,
	live_syncs:          int,
	live_queries:        int,
	enable_calls:        int,
	disable_calls:       int,
	viewport_calls:      int,
	scissor_calls:       int,
	use_program_calls:   int,
	bind_fbo_calls:      int,
	bind_vao_calls:      int,
	bind_texture_calls:   int,
	bind_sampler_calls:   int,
	sampler_param_calls:  int,
	begin_query_calls:    int,
	end_query_calls:      int,
	uniform_calls:        int,
	draw_arrays_calls:   int,
	draw_elements_calls: int,
	draw_instanced_calls: int,
	clear_calls:         int,
	blit_calls:          int,
	copy_tex_calls:      int,
	compressed_tex_calls: int,
	pbo_read_calls:      int,
	pbo_unpack_calls:    int,
	invalidate_calls:    int,
	tf_begin_calls:      int,
	tf_end_calls:        int,
	vao_create_calls:    int,
	mock_sync_ready:      bool,
	mock_query_result:    u32,
	mock_query_result_u64: u64,
	mock_query_available: bool,
	mock_timer_supported: bool,
	mock_timer_disjoint:  bool,
	last_program:         u32,
	last_fbo:             u32,
	last_vao:             u32,
	last_sampler:         u32,
	last_viewport:       Rect,
	last_draw_mode:      GL_Enum,
	last_draw_count:     i32,
	last_draw_instances: i32,
	fail_next_compile:   bool,
	fail_next_link:      bool,
	fail_fbo_status:     bool,
	enabled_caps:        map[GL_Enum]bool,
}

mock_state :: proc(ctx: ^Context) -> ^Mock_Backend_State {
	if ctx.backend.kind != .Mock {
		return nil
	}
	return cast(^Mock_Backend_State)ctx.backend.data
}

create_mock_backend :: proc(opts: Init_Options, allocator: runtime.Allocator) -> GL_Backend {
	state := new(Mock_Backend_State, allocator)
	state.allocator = allocator
	state.width = opts.width > 0 ? opts.width : 800
	state.height = opts.height > 0 ? opts.height : 600
	state.next_id = 1
	state.mock_sync_ready = true
	state.mock_query_result = 1
	state.mock_query_result_u64 = 1000
	state.mock_query_available = true
	state.mock_timer_supported = true
	state.enabled_caps = make(map[GL_Enum]bool, 16, allocator)

	return GL_Backend{
		kind = .Mock,
		data = state,

		destroy_backend = proc(b: ^GL_Backend) {
			s := cast(^Mock_Backend_State)b.data
			if s != nil {
				delete(s.enabled_caps)
				free(s, s.allocator)
				b.data = nil
			}
		},

		get_error = proc(b: ^GL_Backend) -> GL_Enum {
			return GL_NO_ERROR
		},
		get_integer = proc(b: ^GL_Backend, pname: GL_Enum) -> i32 {
			switch pname {
			case GL_MAX_TEXTURE_SIZE:            return 4096
			case GL_MAX_CUBE_MAP_TEXTURE_SIZE:   return 4096
			case GL_MAX_3D_TEXTURE_SIZE:         return 512
			case GL_MAX_ARRAY_TEXTURE_LAYERS:    return 256
			case GL_MAX_RENDERBUFFER_SIZE:       return 4096
			case GL_MAX_TEXTURE_IMAGE_UNITS:     return 16
			case GL_MAX_COMBINED_TEXTURE_IMAGE_UNITS: return 32
			case GL_MAX_VERTEX_ATTRIBS:          return 16
			case GL_MAX_DRAW_BUFFERS:            return 8
			case GL_MAX_COLOR_ATTACHMENTS:       return 8
			case GL_MAX_UNIFORM_BUFFER_BINDINGS: return 16
			case GL_MAX_SAMPLES:                 return 4
			case GL_MAX_TRANSFORM_FEEDBACK_SEPARATE_ATTRIBS: return 4
			case GL_MAX_VARYING_VECTORS:         return 16
			}
			return 0
		},
		get_integer2 = proc(b: ^GL_Backend, pname: GL_Enum) -> [2]i32 {
			if pname == GL_MAX_VIEWPORT_DIMS {
				return {4096, 4096}
			}
			return {0, 0}
		},
		get_float = proc(b: ^GL_Backend, pname: GL_Enum) -> f32 {
			if pname == GL_MAX_TEXTURE_MAX_ANISOTROPY_EXT {
				return 16.0
			}
			return 0
		},
		get_string = proc(b: ^GL_Backend, pname: GL_Enum) -> string {
			switch pname {
			case GL_VENDOR:                   return "oregl"
			case GL_RENDERER:                 return "Mock Backend"
			case GL_VERSION:                  return "Mock 3.0"
			case GL_SHADING_LANGUAGE_VERSION: return "GLSL ES 3.00"
			}
			return ""
		},
		has_extension = proc(b: ^GL_Backend, name: string) -> bool {
			s := cast(^Mock_Backend_State)b.data
			if name == "EXT_disjoint_timer_query_webgl2" {
				return s.mock_timer_supported
			}
			if strings.has_prefix(name, "MISSING_") {
				return false
			}
			return true
		},
		enable_extension = proc(b: ^GL_Backend, name: string) -> bool {
			return b.has_extension(b, name)
		},
		drawing_buffer_size = proc(b: ^GL_Backend) -> (i32, i32) {
			s := cast(^Mock_Backend_State)b.data
			return s.width, s.height
		},
		set_drawing_buffer_size = proc(b: ^GL_Backend, w, h: i32) {
			s := cast(^Mock_Backend_State)b.data
			s.width = w
			s.height = h
		},

		enable = proc(b: ^GL_Backend, cap: GL_Enum) {
			s := cast(^Mock_Backend_State)b.data
			s.enable_calls += 1
			s.enabled_caps[cap] = true
		},
		disable = proc(b: ^GL_Backend, cap: GL_Enum) {
			s := cast(^Mock_Backend_State)b.data
			s.disable_calls += 1
			s.enabled_caps[cap] = false
		},
		viewport = proc(b: ^GL_Backend, x, y, w, h: i32) {
			s := cast(^Mock_Backend_State)b.data
			s.viewport_calls += 1
			s.last_viewport = Rect{x, y, w, h}
		},
		scissor = proc(b: ^GL_Backend, x, y, w, h: i32) {
			s := cast(^Mock_Backend_State)b.data
			s.scissor_calls += 1
		},
		depth_mask = proc(b: ^GL_Backend, flag: bool) {},
		depth_func = proc(b: ^GL_Backend, fn: GL_Enum) {},
		depth_range = proc(b: ^GL_Backend, near_val, far_val: f32) {},
		blend_func_separate = proc(b: ^GL_Backend, src_rgb, dst_rgb, src_a, dst_a: GL_Enum) {},
		blend_equation_separate = proc(b: ^GL_Backend, eq_rgb, eq_a: GL_Enum) {},
		blend_color = proc(b: ^GL_Backend, r, g, b_col, a: f32) {},
		stencil_mask_separate = proc(b: ^GL_Backend, face: GL_Enum, mask: u32) {},
		stencil_func_separate = proc(b: ^GL_Backend, face, fn: GL_Enum, ref: i32, mask: u32) {},
		stencil_op_separate = proc(b: ^GL_Backend, face, fail, zfail, zpass: GL_Enum) {},
		cull_face = proc(b: ^GL_Backend, face: GL_Enum) {},
		front_face = proc(b: ^GL_Backend, face: GL_Enum) {},
		polygon_offset = proc(b: ^GL_Backend, factor, units: f32) {},
		color_mask = proc(b: ^GL_Backend, r, g, b_col, a: bool) {},
		line_width = proc(b: ^GL_Backend, width: f32) {},
		sample_coverage = proc(b: ^GL_Backend, value: f32, invert: bool) {},

		clear_color = proc(b: ^GL_Backend, r, g, b_col, a: f32) {},
		clear_depth = proc(b: ^GL_Backend, d: f32) {},
		clear_stencil = proc(b: ^GL_Backend, s: i32) {},
		clear = proc(b: ^GL_Backend, mask: u32) {
			s := cast(^Mock_Backend_State)b.data
			s.clear_calls += 1
		},
		clear_buffer_fv = proc(b: ^GL_Backend, buffer: GL_Enum, drawbuffer: i32, values: []f32) {
			s := cast(^Mock_Backend_State)b.data
			s.clear_calls += 1
		},
		clear_buffer_iv = proc(b: ^GL_Backend, buffer: GL_Enum, drawbuffer: i32, values: []i32) {
			s := cast(^Mock_Backend_State)b.data
			s.clear_calls += 1
		},
		clear_buffer_uiv = proc(b: ^GL_Backend, buffer: GL_Enum, drawbuffer: i32, values: []u32) {
			s := cast(^Mock_Backend_State)b.data
			s.clear_calls += 1
		},
		clear_buffer_fi = proc(b: ^GL_Backend, buffer: GL_Enum, drawbuffer: i32, depth: f32, stencil: i32) {
			s := cast(^Mock_Backend_State)b.data
			s.clear_calls += 1
		},

		create_buffer = proc(b: ^GL_Backend) -> u32 {
			s := cast(^Mock_Backend_State)b.data
			id := s.next_id
			s.next_id += 1
			s.live_buffers += 1
			return id
		},
		delete_buffer = proc(b: ^GL_Backend, id: u32) {
			s := cast(^Mock_Backend_State)b.data
			if id != 0 {
				s.live_buffers -= 1
			}
		},
		bind_buffer = proc(b: ^GL_Backend, target: GL_Enum, id: u32) {},
		buffer_data = proc(b: ^GL_Backend, target: GL_Enum, size: int, data: rawptr, usage: GL_Enum) {},
		buffer_sub_data = proc(b: ^GL_Backend, target: GL_Enum, offset: uintptr, size: int, data: rawptr) {},
		copy_buffer_sub_data = proc(b: ^GL_Backend, read_target, write_target: GL_Enum, read_off, write_off, size: int) {},
		get_buffer_sub_data = proc(b: ^GL_Backend, target: GL_Enum, src_offset: int, dst: []byte) {},
		bind_buffer_base = proc(b: ^GL_Backend, target: GL_Enum, index: u32, buffer: u32) {},
		bind_buffer_range = proc(b: ^GL_Backend, target: GL_Enum, index: u32, buffer: u32, offset, size: int) {},

		create_texture = proc(b: ^GL_Backend) -> u32 {
			s := cast(^Mock_Backend_State)b.data
			id := s.next_id
			s.next_id += 1
			s.live_textures += 1
			return id
		},
		delete_texture = proc(b: ^GL_Backend, id: u32) {
			s := cast(^Mock_Backend_State)b.data
			if id != 0 {
				s.live_textures -= 1
			}
		},
		active_texture = proc(b: ^GL_Backend, unit: i32) {},
		bind_texture = proc(b: ^GL_Backend, target: GL_Enum, id: u32) {
			s := cast(^Mock_Backend_State)b.data
			s.bind_texture_calls += 1
		},
		tex_parameter_i = proc(b: ^GL_Backend, target, pname: GL_Enum, param: i32) {},
		tex_parameter_f = proc(b: ^GL_Backend, target, pname: GL_Enum, param: f32) {},
		pixel_store_i = proc(b: ^GL_Backend, pname: GL_Enum, param: i32) {},
		tex_storage_2d = proc(b: ^GL_Backend, target: GL_Enum, levels: i32, internal_fmt, fmt, pixel_type: GL_Enum, w, h: i32) {},
		tex_storage_3d = proc(b: ^GL_Backend, target: GL_Enum, levels: i32, internal_fmt, fmt, pixel_type: GL_Enum, w, h, d: i32) {},
		tex_image_2d = proc(b: ^GL_Backend, target: GL_Enum, level: i32, internal_fmt: GL_Enum, w, h: i32, fmt, pixel_type: GL_Enum, size: int, data: rawptr) {},
		tex_sub_image_2d = proc(b: ^GL_Backend, target: GL_Enum, level, x, y, w, h: i32, fmt, pixel_type: GL_Enum, size: int, data: rawptr) {},
		tex_image_3d = proc(b: ^GL_Backend, target: GL_Enum, level: i32, internal_fmt: GL_Enum, w, h, d: i32, fmt, pixel_type: GL_Enum, size: int, data: rawptr) {},
		tex_sub_image_3d = proc(b: ^GL_Backend, target: GL_Enum, level, x, y, z, w, h, d: i32, fmt, pixel_type: GL_Enum, size: int, data: rawptr) {},
		tex_sub_image_2d_pbo = proc(b: ^GL_Backend, target: GL_Enum, level, x, y, w, h: i32, fmt, pixel_type: GL_Enum, pbo_id: u32, byte_offset: uintptr) {
			(cast(^Mock_Backend_State)b.data).pbo_unpack_calls += 1
		},
		tex_sub_image_3d_pbo = proc(b: ^GL_Backend, target: GL_Enum, level, x, y, z, w, h, d: i32, fmt, pixel_type: GL_Enum, pbo_id: u32, byte_offset: uintptr) {
			(cast(^Mock_Backend_State)b.data).pbo_unpack_calls += 1
		},
		copy_tex_sub_image_2d = proc(b: ^GL_Backend, target: GL_Enum, level, xoffset, yoffset, x, y, w, h: i32) {
			(cast(^Mock_Backend_State)b.data).copy_tex_calls += 1
		},
		copy_tex_sub_image_3d = proc(b: ^GL_Backend, target: GL_Enum, level, xoffset, yoffset, zoffset, x, y, w, h: i32) {
			(cast(^Mock_Backend_State)b.data).copy_tex_calls += 1
		},
		compressed_tex_image_2d = proc(b: ^GL_Backend, target: GL_Enum, level: i32, internal_fmt: GL_Enum, w, h: i32, size: int, data: rawptr) {
			(cast(^Mock_Backend_State)b.data).compressed_tex_calls += 1
		},
		compressed_tex_sub_image_2d = proc(b: ^GL_Backend, target: GL_Enum, level, x, y, w, h: i32, fmt: GL_Enum, size: int, data: rawptr) {
			(cast(^Mock_Backend_State)b.data).compressed_tex_calls += 1
		},
		compressed_tex_image_3d = proc(b: ^GL_Backend, target: GL_Enum, level: i32, internal_fmt: GL_Enum, w, h, d: i32, size: int, data: rawptr) {
			(cast(^Mock_Backend_State)b.data).compressed_tex_calls += 1
		},
		compressed_tex_sub_image_3d = proc(b: ^GL_Backend, target: GL_Enum, level, x, y, z, w, h, d: i32, fmt: GL_Enum, size: int, data: rawptr) {
			(cast(^Mock_Backend_State)b.data).compressed_tex_calls += 1
		},
		compressed_tex_sub_image_2d_pbo = proc(b: ^GL_Backend, target: GL_Enum, level, x, y, w, h: i32, fmt: GL_Enum, size: int, pbo_id: u32, byte_offset: uintptr) {
			s := cast(^Mock_Backend_State)b.data
			s.compressed_tex_calls += 1
			s.pbo_unpack_calls += 1
		},
		compressed_tex_sub_image_3d_pbo = proc(b: ^GL_Backend, target: GL_Enum, level, x, y, z, w, h, d: i32, fmt: GL_Enum, size: int, pbo_id: u32, byte_offset: uintptr) {
			s := cast(^Mock_Backend_State)b.data
			s.compressed_tex_calls += 1
			s.pbo_unpack_calls += 1
		},
		generate_mipmap = proc(b: ^GL_Backend, target: GL_Enum) {},

		create_sampler = proc(b: ^GL_Backend) -> u32 {
			s := cast(^Mock_Backend_State)b.data
			id := s.next_id
			s.next_id += 1
			s.live_samplers += 1
			return id
		},
		delete_sampler = proc(b: ^GL_Backend, id: u32) {
			s := cast(^Mock_Backend_State)b.data
			if id != 0 {
				s.live_samplers -= 1
			}
		},
		bind_sampler = proc(b: ^GL_Backend, unit: i32, id: u32) {
			s := cast(^Mock_Backend_State)b.data
			s.bind_sampler_calls += 1
			s.last_sampler = id
		},
		sampler_parameter_i = proc(b: ^GL_Backend, id: u32, pname: GL_Enum, param: i32) {
			s := cast(^Mock_Backend_State)b.data
			s.sampler_param_calls += 1
		},
		sampler_parameter_f = proc(b: ^GL_Backend, id: u32, pname: GL_Enum, param: f32) {
			s := cast(^Mock_Backend_State)b.data
			s.sampler_param_calls += 1
		},

		create_renderbuffer = proc(b: ^GL_Backend) -> u32 {
			s := cast(^Mock_Backend_State)b.data
			id := s.next_id
			s.next_id += 1
			s.live_renderbuffers += 1
			return id
		},
		delete_renderbuffer = proc(b: ^GL_Backend, id: u32) {
			s := cast(^Mock_Backend_State)b.data
			if id != 0 {
				s.live_renderbuffers -= 1
			}
		},
		bind_renderbuffer = proc(b: ^GL_Backend, id: u32) {},
		renderbuffer_storage = proc(b: ^GL_Backend, internal_fmt: GL_Enum, w, h: i32) {},
		renderbuffer_storage_multisample = proc(b: ^GL_Backend, samples: i32, internal_fmt: GL_Enum, w, h: i32) {},

		create_framebuffer = proc(b: ^GL_Backend) -> u32 {
			s := cast(^Mock_Backend_State)b.data
			id := s.next_id
			s.next_id += 1
			s.live_framebuffers += 1
			return id
		},
		delete_framebuffer = proc(b: ^GL_Backend, id: u32) {
			s := cast(^Mock_Backend_State)b.data
			if id != 0 {
				s.live_framebuffers -= 1
			}
		},
		bind_framebuffer = proc(b: ^GL_Backend, target: GL_Enum, id: u32) {
			s := cast(^Mock_Backend_State)b.data
			s.bind_fbo_calls += 1
			s.last_fbo = id
		},
		framebuffer_texture_2d = proc(b: ^GL_Backend, target, attachment, tex_target: GL_Enum, tex: u32, level: i32) {},
		framebuffer_texture_layer = proc(b: ^GL_Backend, target, attachment: GL_Enum, tex: u32, level, layer: i32) {},
		framebuffer_renderbuffer = proc(b: ^GL_Backend, target, attachment: GL_Enum, rb: u32) {},
		check_framebuffer_status = proc(b: ^GL_Backend, target: GL_Enum) -> GL_Enum {
			s := cast(^Mock_Backend_State)b.data
			if s.fail_fbo_status {
				return GL_Enum(0x8CD6)
			}
			return GL_FRAMEBUFFER_COMPLETE
		},
		draw_buffers = proc(b: ^GL_Backend, buffers: []GL_Enum, is_default_fb: bool) {},
		read_buffer = proc(b: ^GL_Backend, src: GL_Enum) {},
		blit_framebuffer = proc(b: ^GL_Backend, sx0, sy0, sx1, sy1, dx0, dy0, dx1, dy1: i32, mask: u32, filter: GL_Enum) {
			s := cast(^Mock_Backend_State)b.data
			s.blit_calls += 1
		},
		invalidate_framebuffer = proc(b: ^GL_Backend, target: GL_Enum, attachments: []GL_Enum) {
			(cast(^Mock_Backend_State)b.data).invalidate_calls += 1
		},
		read_pixels = proc(b: ^GL_Backend, x, y, w, h: i32, fmt, pixel_type: GL_Enum, dst: []byte) {},
		read_pixels_pbo = proc(b: ^GL_Backend, pbo_id: u32, x, y, w, h: i32, fmt, pixel_type: GL_Enum) -> bool {
			(cast(^Mock_Backend_State)b.data).pbo_read_calls += 1
			return true
		},

		fence_sync = proc(b: ^GL_Backend) -> Sync_Id {
			s := cast(^Mock_Backend_State)b.data
			id := s.next_id
			s.next_id += 1
			s.live_syncs += 1
			return Sync_Id(id)
		},
		client_wait_sync = proc(b: ^GL_Backend, id: Sync_Id, timeout_ns: u64) -> bool {
			s := cast(^Mock_Backend_State)b.data
			return s.mock_sync_ready
		},
		delete_sync = proc(b: ^GL_Backend, id: Sync_Id) {
			s := cast(^Mock_Backend_State)b.data
			if id != 0 {
				s.live_syncs -= 1
			}
		},

		create_query = proc(b: ^GL_Backend) -> u32 {
			s := cast(^Mock_Backend_State)b.data
			id := s.next_id
			s.next_id += 1
			s.live_queries += 1
			return id
		},
		delete_query = proc(b: ^GL_Backend, id: u32) {
			s := cast(^Mock_Backend_State)b.data
			if id != 0 {
				s.live_queries -= 1
			}
		},
		begin_query = proc(b: ^GL_Backend, target: GL_Enum, id: u32) {
			s := cast(^Mock_Backend_State)b.data
			s.begin_query_calls += 1
		},
		end_query = proc(b: ^GL_Backend, target: GL_Enum) {
			s := cast(^Mock_Backend_State)b.data
			s.end_query_calls += 1
		},
		get_query_result_available = proc(b: ^GL_Backend, id: u32) -> bool {
			return (cast(^Mock_Backend_State)b.data).mock_query_available
		},
		get_query_result = proc(b: ^GL_Backend, id: u32) -> u32 {
			return (cast(^Mock_Backend_State)b.data).mock_query_result
		},
		get_query_result_u64 = proc(b: ^GL_Backend, id: u32) -> u64 {
			return (cast(^Mock_Backend_State)b.data).mock_query_result_u64
		},
		is_timer_disjoint = proc(b: ^GL_Backend) -> bool {
			return (cast(^Mock_Backend_State)b.data).mock_timer_disjoint
		},

		create_vao = proc(b: ^GL_Backend) -> u32 {
			s := cast(^Mock_Backend_State)b.data
			id := s.next_id
			s.next_id += 1
			s.live_vaos += 1
			s.vao_create_calls += 1
			return id
		},
		delete_vao = proc(b: ^GL_Backend, id: u32) {
			s := cast(^Mock_Backend_State)b.data
			if id != 0 {
				s.live_vaos -= 1
			}
		},
		bind_vao = proc(b: ^GL_Backend, id: u32) {
			s := cast(^Mock_Backend_State)b.data
			s.bind_vao_calls += 1
			s.last_vao = id
		},
		enable_vertex_attrib = proc(b: ^GL_Backend, loc: u32) {},
		disable_vertex_attrib = proc(b: ^GL_Backend, loc: u32) {},
		vertex_attrib_pointer = proc(b: ^GL_Backend, loc: u32, size: i32, typ: GL_Enum, norm: bool, stride: i32, offset: uintptr) {},
		vertex_attrib_i_pointer = proc(b: ^GL_Backend, loc: u32, size: i32, typ: GL_Enum, stride: i32, offset: uintptr) {},
		vertex_attrib_divisor = proc(b: ^GL_Backend, loc: u32, divisor: u32) {},
		vertex_attrib_4f = proc(b: ^GL_Backend, loc: u32, x, y, z, w: f32) {},

		create_shader = proc(b: ^GL_Backend, kind: GL_Enum) -> u32 {
			s := cast(^Mock_Backend_State)b.data
			id := s.next_id
			s.next_id += 1
			s.live_shaders += 1
			return id
		},
		delete_shader = proc(b: ^GL_Backend, id: u32) {
			s := cast(^Mock_Backend_State)b.data
			if id != 0 {
				s.live_shaders -= 1
			}
		},
		shader_source = proc(b: ^GL_Backend, id: u32, src: string) {},
		compile_shader = proc(b: ^GL_Backend, id: u32) -> (bool, string) {
			s := cast(^Mock_Backend_State)b.data
			if s.fail_next_compile {
				s.fail_next_compile = false
				return false, "mock shader compile error"
			}
			return true, ""
		},
		create_program = proc(b: ^GL_Backend) -> u32 {
			s := cast(^Mock_Backend_State)b.data
			id := s.next_id
			s.next_id += 1
			s.live_programs += 1
			return id
		},
		delete_program = proc(b: ^GL_Backend, id: u32) {
			s := cast(^Mock_Backend_State)b.data
			if id != 0 {
				s.live_programs -= 1
			}
		},
		attach_shader = proc(b: ^GL_Backend, prog, shader: u32) {},
		detach_shader = proc(b: ^GL_Backend, prog, shader: u32) {},
		bind_attrib_location = proc(b: ^GL_Backend, prog: u32, index: u32, name: string) {},
		transform_feedback_varyings = proc(b: ^GL_Backend, prog: u32, varyings: []string, mode: GL_Enum) {},
		link_program = proc(b: ^GL_Backend, prog: u32) -> (bool, string) {
			s := cast(^Mock_Backend_State)b.data
			if s.fail_next_link {
				s.fail_next_link = false
				return false, "mock program link error"
			}
			return true, ""
		},
		use_program = proc(b: ^GL_Backend, prog: u32) {
			s := cast(^Mock_Backend_State)b.data
			s.use_program_calls += 1
			s.last_program = prog
		},
		get_attrib_location = proc(b: ^GL_Backend, prog: u32, name: string) -> i32 {
			if strings.has_prefix(name, "missing_") {
				return -1
			}
			h := u32(0)
			for c in transmute([]u8)name {
				h = h * 31 + u32(c)
			}
			return i32(h % 8)
		},
		get_uniform_location = proc(b: ^GL_Backend, prog: u32, name: string) -> i32 {
			if strings.has_prefix(name, "missing_") {
				return -1
			}
			h := u32(1)
			for c in transmute([]u8)name {
				h = h * 31 + u32(c)
			}
			return i32(h % 256)
		},
		get_uniform_block_index = proc(b: ^GL_Backend, prog: u32, name: string) -> i32 {
			if strings.has_prefix(name, "missing_") {
				return -1
			}
			return 0
		},
		uniform_block_binding = proc(b: ^GL_Backend, prog: u32, block_index, binding: u32) {},

		uniform_1f = proc(b: ^GL_Backend, loc: i32, v0: f32) {
			(cast(^Mock_Backend_State)b.data).uniform_calls += 1
		},
		uniform_2f = proc(b: ^GL_Backend, loc: i32, v0, v1: f32) {
			(cast(^Mock_Backend_State)b.data).uniform_calls += 1
		},
		uniform_3f = proc(b: ^GL_Backend, loc: i32, v0, v1, v2: f32) {
			(cast(^Mock_Backend_State)b.data).uniform_calls += 1
		},
		uniform_4f = proc(b: ^GL_Backend, loc: i32, v0, v1, v2, v3: f32) {
			(cast(^Mock_Backend_State)b.data).uniform_calls += 1
		},
		uniform_1i = proc(b: ^GL_Backend, loc: i32, v0: i32) {
			(cast(^Mock_Backend_State)b.data).uniform_calls += 1
		},
		uniform_2i = proc(b: ^GL_Backend, loc: i32, v0, v1: i32) {
			(cast(^Mock_Backend_State)b.data).uniform_calls += 1
		},
		uniform_3i = proc(b: ^GL_Backend, loc: i32, v0, v1, v2: i32) {
			(cast(^Mock_Backend_State)b.data).uniform_calls += 1
		},
		uniform_4i = proc(b: ^GL_Backend, loc: i32, v0, v1, v2, v3: i32) {
			(cast(^Mock_Backend_State)b.data).uniform_calls += 1
		},
		uniform_1ui = proc(b: ^GL_Backend, loc: i32, v0: u32) {
			(cast(^Mock_Backend_State)b.data).uniform_calls += 1
		},
		uniform_2ui = proc(b: ^GL_Backend, loc: i32, v0, v1: u32) {
			(cast(^Mock_Backend_State)b.data).uniform_calls += 1
		},
		uniform_3ui = proc(b: ^GL_Backend, loc: i32, v0, v1, v2: u32) {
			(cast(^Mock_Backend_State)b.data).uniform_calls += 1
		},
		uniform_4ui = proc(b: ^GL_Backend, loc: i32, v0, v1, v2, v3: u32) {
			(cast(^Mock_Backend_State)b.data).uniform_calls += 1
		},
		uniform_1fv = proc(b: ^GL_Backend, loc: i32, v: []f32) {
			(cast(^Mock_Backend_State)b.data).uniform_calls += 1
		},
		uniform_2fv = proc(b: ^GL_Backend, loc: i32, v: [][2]f32) {
			(cast(^Mock_Backend_State)b.data).uniform_calls += 1
		},
		uniform_3fv = proc(b: ^GL_Backend, loc: i32, v: [][3]f32) {
			(cast(^Mock_Backend_State)b.data).uniform_calls += 1
		},
		uniform_4fv = proc(b: ^GL_Backend, loc: i32, v: [][4]f32) {
			(cast(^Mock_Backend_State)b.data).uniform_calls += 1
		},
		uniform_1iv = proc(b: ^GL_Backend, loc: i32, v: []i32) {
			(cast(^Mock_Backend_State)b.data).uniform_calls += 1
		},
		uniform_2iv = proc(b: ^GL_Backend, loc: i32, v: [][2]i32) {
			(cast(^Mock_Backend_State)b.data).uniform_calls += 1
		},
		uniform_3iv = proc(b: ^GL_Backend, loc: i32, v: [][3]i32) {
			(cast(^Mock_Backend_State)b.data).uniform_calls += 1
		},
		uniform_4iv = proc(b: ^GL_Backend, loc: i32, v: [][4]i32) {
			(cast(^Mock_Backend_State)b.data).uniform_calls += 1
		},
		uniform_1uiv = proc(b: ^GL_Backend, loc: i32, v: []u32) {
			(cast(^Mock_Backend_State)b.data).uniform_calls += 1
		},
		uniform_2uiv = proc(b: ^GL_Backend, loc: i32, v: [][2]u32) {
			(cast(^Mock_Backend_State)b.data).uniform_calls += 1
		},
		uniform_3uiv = proc(b: ^GL_Backend, loc: i32, v: [][3]u32) {
			(cast(^Mock_Backend_State)b.data).uniform_calls += 1
		},
		uniform_4uiv = proc(b: ^GL_Backend, loc: i32, v: [][4]u32) {
			(cast(^Mock_Backend_State)b.data).uniform_calls += 1
		},
		uniform_mat2 = proc(b: ^GL_Backend, loc: i32, m: matrix[2, 2]f32) {
			(cast(^Mock_Backend_State)b.data).uniform_calls += 1
		},
		uniform_mat3 = proc(b: ^GL_Backend, loc: i32, m: matrix[3, 3]f32) {
			(cast(^Mock_Backend_State)b.data).uniform_calls += 1
		},
		uniform_mat4 = proc(b: ^GL_Backend, loc: i32, m: matrix[4, 4]f32) {
			(cast(^Mock_Backend_State)b.data).uniform_calls += 1
		},
		uniform_mat2x3 = proc(b: ^GL_Backend, loc: i32, m: matrix[2, 3]f32) {
			(cast(^Mock_Backend_State)b.data).uniform_calls += 1
		},
		uniform_mat3x2 = proc(b: ^GL_Backend, loc: i32, m: matrix[3, 2]f32) {
			(cast(^Mock_Backend_State)b.data).uniform_calls += 1
		},
		uniform_mat2x4 = proc(b: ^GL_Backend, loc: i32, m: matrix[2, 4]f32) {
			(cast(^Mock_Backend_State)b.data).uniform_calls += 1
		},
		uniform_mat4x2 = proc(b: ^GL_Backend, loc: i32, m: matrix[4, 2]f32) {
			(cast(^Mock_Backend_State)b.data).uniform_calls += 1
		},
		uniform_mat3x4 = proc(b: ^GL_Backend, loc: i32, m: matrix[3, 4]f32) {
			(cast(^Mock_Backend_State)b.data).uniform_calls += 1
		},
		uniform_mat4x3 = proc(b: ^GL_Backend, loc: i32, m: matrix[4, 3]f32) {
			(cast(^Mock_Backend_State)b.data).uniform_calls += 1
		},
		uniform_mat2v = proc(b: ^GL_Backend, loc: i32, m: []matrix[2, 2]f32) {
			(cast(^Mock_Backend_State)b.data).uniform_calls += 1
		},
		uniform_mat3v = proc(b: ^GL_Backend, loc: i32, m: []matrix[3, 3]f32) {
			(cast(^Mock_Backend_State)b.data).uniform_calls += 1
		},
		uniform_mat4v = proc(b: ^GL_Backend, loc: i32, m: []matrix[4, 4]f32) {
			(cast(^Mock_Backend_State)b.data).uniform_calls += 1
		},

		begin_transform_feedback = proc(b: ^GL_Backend, mode: GL_Enum) {
			(cast(^Mock_Backend_State)b.data).tf_begin_calls += 1
		},
		end_transform_feedback = proc(b: ^GL_Backend) {
			(cast(^Mock_Backend_State)b.data).tf_end_calls += 1
		},

		draw_arrays = proc(b: ^GL_Backend, mode: GL_Enum, first, count: i32) {
			s := cast(^Mock_Backend_State)b.data
			s.draw_arrays_calls += 1
			s.last_draw_mode = mode
			s.last_draw_count = count
			s.last_draw_instances = 1
		},
		draw_elements = proc(b: ^GL_Backend, mode: GL_Enum, count: i32, index_type: GL_Enum, offset: uintptr) {
			s := cast(^Mock_Backend_State)b.data
			s.draw_elements_calls += 1
			s.last_draw_mode = mode
			s.last_draw_count = count
			s.last_draw_instances = 1
		},
		draw_arrays_instanced = proc(b: ^GL_Backend, mode: GL_Enum, first, count, instances: i32) {
			s := cast(^Mock_Backend_State)b.data
			s.draw_instanced_calls += 1
			s.last_draw_mode = mode
			s.last_draw_count = count
			s.last_draw_instances = instances
		},
		draw_elements_instanced = proc(b: ^GL_Backend, mode: GL_Enum, count: i32, index_type: GL_Enum, offset: uintptr, instances: i32) {
			s := cast(^Mock_Backend_State)b.data
			s.draw_instanced_calls += 1
			s.last_draw_mode = mode
			s.last_draw_count = count
			s.last_draw_instances = instances
		},
		finish = proc(b: ^GL_Backend) {},
		flush = proc(b: ^GL_Backend) {},
	}
}
