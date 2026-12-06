package oregl

import "base:runtime"
import "core:strings"

Mock_Active_Uniform :: struct {
	name:    string,
	gl_type: GL_Enum,
	size:    i32,
}

Mock_Shader_Stage :: enum {
	Any,
	Vertex,
	Fragment,
}

Mock_Backend_State :: struct {
	allocator:               runtime.Allocator,
	width:                   i32,
	height:                  i32,
	next_id:                 u32,
	live_buffers:            int,
	live_textures:           int,
	live_samplers:           int,
	live_renderbuffers:      int,
	live_framebuffers:       int,
	live_vaos:               int,
	live_shaders:            int,
	live_programs:           int,
	live_syncs:              int,
	live_queries:            int,
	live_buffer_ids:         map[u32]bool,
	live_texture_ids:        map[u32]bool,
	live_sampler_ids:        map[u32]bool,
	live_renderbuffer_ids:   map[u32]bool,
	live_framebuffer_ids:    map[u32]bool,
	live_vao_ids:            map[u32]bool,
	live_shader_ids:         map[u32]bool,
	shader_kinds:            map[u32]GL_Enum,
	live_program_ids:        map[u32]bool,
	live_sync_ids:           map[Sync_Id]bool,
	live_query_ids:          map[u32]bool,
	double_delete_count:     int,
	error_queue:             [dynamic]GL_Enum,
	tf_active:               bool,
	active_query_targets:    map[GL_Enum]bool,
	attrib_name_map:         map[string]i32,
	uniform_name_map:        map[string]i32,
	ubo_name_map:            map[string]i32,
	ubo_block_sizes:         map[i32]i32,
	ubo_block_members:       map[i32][dynamic]Active_UBO_Member,
	last_ubo_bindings:       map[u32]u32,
	mock_active_uniforms:    [dynamic]Mock_Active_Uniform,
	enable_calls:            int,
	disable_calls:           int,
	viewport_calls:          int,
	scissor_calls:           int,
	use_program_calls:       int,
	bind_fbo_calls:          int,
	bind_vao_calls:          int,
	bind_texture_calls:      int,
	bind_sampler_calls:      int,
	sampler_param_calls:     int,
	begin_query_calls:       int,
	end_query_calls:         int,
	uniform_calls:           int,
	draw_arrays_calls:       int,
	draw_elements_calls:     int,
	draw_instanced_calls:    int,
	clear_calls:             int,
	blit_calls:              int,
	copy_tex_calls:          int,
	compressed_tex_calls:    int,
	pbo_read_calls:          int,
	pbo_unpack_calls:        int,
	invalidate_calls:        int,
	tf_begin_calls:          int,
	tf_end_calls:            int,
	vao_create_calls:        int,
	debug_group_pushes:      int,
	debug_group_depth:       int,
	label_calls:             int,
	mock_sync_ready:         bool,
	mock_query_result:       u32,
	mock_query_result_u64:   u64,
	mock_query_available:    bool,
	mock_timer_supported:    bool,
	mock_timer_disjoint:     bool,
	mock_color_buffer_float:      bool,
	mock_color_buffer_half_float: bool,
	mock_float_blend:             bool,
	mock_texture_float_linear:    bool,
	mock_compressed_s3tc:         bool,
	mock_compressed_etc:          bool,
	mock_compressed_astc:         bool,
	mock_max_anisotropy:          f32,
	last_program:            u32,
	last_fbo:                u32,
	last_vao:                u32,
	last_sampler:            u32,
	last_viewport:           Rect,
	last_draw_mode:          GL_Enum,
	last_draw_count:         i32,
	last_draw_instances:     i32,
	fail_next_compile:       bool,
	fail_next_compile_stage: Mock_Shader_Stage,
	mock_compile_error_log:  string,
	fail_next_link:          bool,
	fail_fbo_status:         bool,
	enabled_caps:            map[GL_Enum]bool,
}

mock_state :: proc(ctx: ^Context) -> ^Mock_Backend_State {
	if ctx.backend.kind != .Mock {
		return nil
	}
	return cast(^Mock_Backend_State)ctx.backend.data
}

mock_push_error :: proc(s: ^Mock_Backend_State, err: GL_Enum) {
	if s == nil || err == GL_NO_ERROR {
		return
	}
	append(&s.error_queue, err)
}

@(private="package")
mock_reset_live_objects :: proc(s: ^Mock_Backend_State) {
	if s == nil {
		return
	}
	runtime.clear_map(&s.live_buffer_ids)
	runtime.clear_map(&s.live_texture_ids)
	runtime.clear_map(&s.live_sampler_ids)
	runtime.clear_map(&s.live_renderbuffer_ids)
	runtime.clear_map(&s.live_framebuffer_ids)
	runtime.clear_map(&s.live_vao_ids)
	runtime.clear_map(&s.live_shader_ids)
	runtime.clear_map(&s.shader_kinds)
	runtime.clear_map(&s.live_program_ids)
	runtime.clear_map(&s.live_sync_ids)
	runtime.clear_map(&s.live_query_ids)
	runtime.clear_map(&s.active_query_targets)
	s.live_buffers = 0
	s.live_textures = 0
	s.live_samplers = 0
	s.live_renderbuffers = 0
	s.live_framebuffers = 0
	s.live_vaos = 0
	s.live_shaders = 0
	s.live_programs = 0
	s.live_syncs = 0
	s.live_queries = 0
	s.tf_active = false
}

mock_register_active_uniform :: proc(ctx: ^Context, name: string, gl_type: GL_Enum, size: i32 = 1) {
	s := mock_state(ctx)
	if s == nil || len(name) == 0 {
		return
	}
	append(&s.mock_active_uniforms, Mock_Active_Uniform{
		name    = strings.clone(name, s.allocator),
		gl_type = gl_type,
		size    = max(size, i32(1)),
	})
}

mock_clear_active_uniforms :: proc(ctx: ^Context) {
	s := mock_state(ctx)
	if s == nil {
		return
	}
	for u in s.mock_active_uniforms {
		delete(u.name, s.allocator)
	}
	runtime.clear_dynamic_array(&s.mock_active_uniforms)
}

mock_set_ubo_block_size :: proc(ctx: ^Context, block_name: string, data_size: i32) {
	s := mock_state(ctx)
	if s == nil || len(block_name) == 0 {
		return
	}
	idx, found := s.ubo_name_map[block_name]
	if !found {
		idx = i32(len(s.ubo_name_map))
		s.ubo_name_map[strings.clone(block_name, s.allocator)] = idx
	}
	s.ubo_block_sizes[idx] = data_size
}

mock_register_ubo_member :: proc(
	ctx: ^Context,
	block_name: string,
	member_name: string,
	offset: i32,
	gl_type: GL_Enum = GL_FLOAT,
	size: i32 = 1,
	array_stride: i32 = 0,
	matrix_stride: i32 = 0,
) {
	s := mock_state(ctx)
	if s == nil || len(block_name) == 0 || len(member_name) == 0 {
		return
	}
	idx, found := s.ubo_name_map[block_name]
	if !found {
		idx = i32(len(s.ubo_name_map))
		s.ubo_name_map[strings.clone(block_name, s.allocator)] = idx
	}
	list := s.ubo_block_members[idx]
	if list == nil {
		list = make([dynamic]Active_UBO_Member, s.allocator)
	}
	append(&list, Active_UBO_Member{
		name          = strings.clone(member_name, s.allocator),
		offset        = offset,
		gl_type       = gl_type,
		size          = max(size, i32(1)),
		array_stride  = array_stride,
		matrix_stride = matrix_stride,
	})
	s.ubo_block_members[idx] = list
}

mock_clear_ubo_members :: proc(ctx: ^Context) {
	s := mock_state(ctx)
	if s == nil {
		return
	}
	for _, list in s.ubo_block_members {
		for m in list {
			delete(m.name, s.allocator)
		}
		delete(list)
	}
	runtime.clear_map(&s.ubo_block_members)
}

@(private="package")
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
	state.mock_color_buffer_float = true
	state.mock_color_buffer_half_float = true
	state.mock_float_blend = true
	state.mock_texture_float_linear = true
	state.mock_compressed_s3tc = true
	state.mock_compressed_etc = true
	state.mock_compressed_astc = true
	state.mock_max_anisotropy = 16.0
	state.live_buffer_ids = make(map[u32]bool, 16, allocator)
	state.live_texture_ids = make(map[u32]bool, 16, allocator)
	state.live_sampler_ids = make(map[u32]bool, 8, allocator)
	state.live_renderbuffer_ids = make(map[u32]bool, 8, allocator)
	state.live_framebuffer_ids = make(map[u32]bool, 8, allocator)
	state.live_vao_ids = make(map[u32]bool, 16, allocator)
	state.live_shader_ids = make(map[u32]bool, 8, allocator)
	state.shader_kinds = make(map[u32]GL_Enum, 8, allocator)
	state.live_program_ids = make(map[u32]bool, 8, allocator)
	state.live_sync_ids = make(map[Sync_Id]bool, 8, allocator)
	state.live_query_ids = make(map[u32]bool, 8, allocator)
	state.error_queue = make([dynamic]GL_Enum, allocator)
	state.active_query_targets = make(map[GL_Enum]bool, 4, allocator)
	state.attrib_name_map = make(map[string]i32, 16, allocator)
	state.uniform_name_map = make(map[string]i32, 32, allocator)
	state.ubo_name_map = make(map[string]i32, 8, allocator)
	state.ubo_block_sizes = make(map[i32]i32, 8, allocator)
	state.ubo_block_members = make(map[i32][dynamic]Active_UBO_Member, 8, allocator)
	state.last_ubo_bindings = make(map[u32]u32, 8, allocator)
	state.mock_active_uniforms = make([dynamic]Mock_Active_Uniform, allocator)
	state.enabled_caps = make(map[GL_Enum]bool, 16, allocator)

	return GL_Backend{
		kind = .Mock,
		data = state,

		destroy_backend = proc(b: ^GL_Backend) {
			s := cast(^Mock_Backend_State)b.data
			if s != nil {
				delete(s.live_buffer_ids)
				delete(s.live_texture_ids)
				delete(s.live_sampler_ids)
				delete(s.live_renderbuffer_ids)
				delete(s.live_framebuffer_ids)
				delete(s.live_vao_ids)
				delete(s.live_shader_ids)
				delete(s.shader_kinds)
				delete(s.live_program_ids)
				delete(s.live_sync_ids)
				delete(s.live_query_ids)
				delete(s.error_queue)
				delete(s.active_query_targets)
				for k in s.attrib_name_map {
					delete(k, s.allocator)
				}
				delete(s.attrib_name_map)
				for k in s.uniform_name_map {
					delete(k, s.allocator)
				}
				delete(s.uniform_name_map)
				for k in s.ubo_name_map {
					delete(k, s.allocator)
				}
				delete(s.ubo_name_map)
				delete(s.ubo_block_sizes)
				for _, list in s.ubo_block_members {
					for m in list {
						delete(m.name, s.allocator)
					}
					delete(list)
				}
				delete(s.ubo_block_members)
				delete(s.last_ubo_bindings)
				for u in s.mock_active_uniforms {
					delete(u.name, s.allocator)
				}
				delete(s.mock_active_uniforms)
				delete(s.enabled_caps)
				free(s, s.allocator)
				b.data = nil
			}
		},

		get_error = proc(b: ^GL_Backend) -> GL_Enum {
			s := cast(^Mock_Backend_State)b.data
			if len(s.error_queue) == 0 {
				return GL_NO_ERROR
			}
			err := s.error_queue[0]
			ordered_remove(&s.error_queue, 0)
			return err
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
			case GL_MAX_UNIFORM_BLOCK_SIZE:      return 65536
			case GL_UNIFORM_BUFFER_OFFSET_ALIGNMENT: return 256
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
			s := cast(^Mock_Backend_State)b.data
			if pname == GL_MAX_TEXTURE_MAX_ANISOTROPY_EXT {
				return s.mock_max_anisotropy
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
			if name == "EXT_color_buffer_float" {
				return s.mock_color_buffer_float
			}
			if name == "EXT_color_buffer_half_float" {
				return s.mock_color_buffer_half_float
			}
			if name == "EXT_float_blend" {
				return s.mock_float_blend
			}
			if name == "OES_texture_float_linear" {
				return s.mock_texture_float_linear
			}
			if name == "WEBGL_compressed_texture_s3tc" {
				return s.mock_compressed_s3tc
			}
			if name == "WEBGL_compressed_texture_etc" {
				return s.mock_compressed_etc
			}
			if name == "WEBGL_compressed_texture_astc" {
				return s.mock_compressed_astc
			}
			if name == "EXT_texture_filter_anisotropic" {
				return s.mock_max_anisotropy > 1.0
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
			s.live_buffer_ids[id] = true
			s.live_buffers = len(s.live_buffer_ids)
			return id
		},
		delete_buffer = proc(b: ^GL_Backend, id: u32) {
			s := cast(^Mock_Backend_State)b.data
			if id != 0 {
				if _, ok := s.live_buffer_ids[id]; ok {
					delete_key(&s.live_buffer_ids, id)
					s.live_buffers = len(s.live_buffer_ids)
				} else {
					s.double_delete_count += 1
					mock_push_error(s, GL_INVALID_VALUE)
				}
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
			s.live_texture_ids[id] = true
			s.live_textures = len(s.live_texture_ids)
			return id
		},
		delete_texture = proc(b: ^GL_Backend, id: u32) {
			s := cast(^Mock_Backend_State)b.data
			if id != 0 {
				if _, ok := s.live_texture_ids[id]; ok {
					delete_key(&s.live_texture_ids, id)
					s.live_textures = len(s.live_texture_ids)
				} else {
					s.double_delete_count += 1
					mock_push_error(s, GL_INVALID_VALUE)
				}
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
			s := cast(^Mock_Backend_State)b.data
			if pbo_id == 0 {
				mock_push_error(s, GL_INVALID_OPERATION)
				return
			}
			s.pbo_unpack_calls += 1
		},
		tex_sub_image_3d_pbo = proc(b: ^GL_Backend, target: GL_Enum, level, x, y, z, w, h, d: i32, fmt, pixel_type: GL_Enum, pbo_id: u32, byte_offset: uintptr) {
			s := cast(^Mock_Backend_State)b.data
			if pbo_id == 0 {
				mock_push_error(s, GL_INVALID_OPERATION)
				return
			}
			s.pbo_unpack_calls += 1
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
			if pbo_id == 0 {
				mock_push_error(s, GL_INVALID_OPERATION)
				return
			}
			s.compressed_tex_calls += 1
			s.pbo_unpack_calls += 1
		},
		compressed_tex_sub_image_3d_pbo = proc(b: ^GL_Backend, target: GL_Enum, level, x, y, z, w, h, d: i32, fmt: GL_Enum, size: int, pbo_id: u32, byte_offset: uintptr) {
			s := cast(^Mock_Backend_State)b.data
			if pbo_id == 0 {
				mock_push_error(s, GL_INVALID_OPERATION)
				return
			}
			s.compressed_tex_calls += 1
			s.pbo_unpack_calls += 1
		},
		generate_mipmap = proc(b: ^GL_Backend, target: GL_Enum) {},

		create_sampler = proc(b: ^GL_Backend) -> u32 {
			s := cast(^Mock_Backend_State)b.data
			id := s.next_id
			s.next_id += 1
			s.live_sampler_ids[id] = true
			s.live_samplers = len(s.live_sampler_ids)
			return id
		},
		delete_sampler = proc(b: ^GL_Backend, id: u32) {
			s := cast(^Mock_Backend_State)b.data
			if id != 0 {
				if _, ok := s.live_sampler_ids[id]; ok {
					delete_key(&s.live_sampler_ids, id)
					s.live_samplers = len(s.live_sampler_ids)
				} else {
					s.double_delete_count += 1
					mock_push_error(s, GL_INVALID_VALUE)
				}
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
			s.live_renderbuffer_ids[id] = true
			s.live_renderbuffers = len(s.live_renderbuffer_ids)
			return id
		},
		delete_renderbuffer = proc(b: ^GL_Backend, id: u32) {
			s := cast(^Mock_Backend_State)b.data
			if id != 0 {
				if _, ok := s.live_renderbuffer_ids[id]; ok {
					delete_key(&s.live_renderbuffer_ids, id)
					s.live_renderbuffers = len(s.live_renderbuffer_ids)
				} else {
					s.double_delete_count += 1
					mock_push_error(s, GL_INVALID_VALUE)
				}
			}
		},
		bind_renderbuffer = proc(b: ^GL_Backend, id: u32) {},
		renderbuffer_storage = proc(b: ^GL_Backend, internal_fmt: GL_Enum, w, h: i32) {},
		renderbuffer_storage_multisample = proc(b: ^GL_Backend, samples: i32, internal_fmt: GL_Enum, w, h: i32) {},

		create_framebuffer = proc(b: ^GL_Backend) -> u32 {
			s := cast(^Mock_Backend_State)b.data
			id := s.next_id
			s.next_id += 1
			s.live_framebuffer_ids[id] = true
			s.live_framebuffers = len(s.live_framebuffer_ids)
			return id
		},
		delete_framebuffer = proc(b: ^GL_Backend, id: u32) {
			s := cast(^Mock_Backend_State)b.data
			if id != 0 {
				if _, ok := s.live_framebuffer_ids[id]; ok {
					delete_key(&s.live_framebuffer_ids, id)
					s.live_framebuffers = len(s.live_framebuffer_ids)
				} else {
					s.double_delete_count += 1
					mock_push_error(s, GL_INVALID_VALUE)
				}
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
			s := cast(^Mock_Backend_State)b.data
			if pbo_id == 0 {
				mock_push_error(s, GL_INVALID_OPERATION)
				return false
			}
			s.pbo_read_calls += 1
			return true
		},

		fence_sync = proc(b: ^GL_Backend) -> Sync_Id {
			s := cast(^Mock_Backend_State)b.data
			id := Sync_Id(s.next_id)
			s.next_id += 1
			s.live_sync_ids[id] = true
			s.live_syncs = len(s.live_sync_ids)
			return id
		},
		client_wait_sync = proc(b: ^GL_Backend, id: Sync_Id, timeout_ns: u64) -> bool {
			s := cast(^Mock_Backend_State)b.data
			return s.mock_sync_ready
		},
		delete_sync = proc(b: ^GL_Backend, id: Sync_Id) {
			s := cast(^Mock_Backend_State)b.data
			if id != 0 {
				if _, ok := s.live_sync_ids[id]; ok {
					delete_key(&s.live_sync_ids, id)
					s.live_syncs = len(s.live_sync_ids)
				} else {
					s.double_delete_count += 1
					mock_push_error(s, GL_INVALID_VALUE)
				}
			}
		},

		create_query = proc(b: ^GL_Backend) -> u32 {
			s := cast(^Mock_Backend_State)b.data
			id := s.next_id
			s.next_id += 1
			s.live_query_ids[id] = true
			s.live_queries = len(s.live_query_ids)
			return id
		},
		delete_query = proc(b: ^GL_Backend, id: u32) {
			s := cast(^Mock_Backend_State)b.data
			if id != 0 {
				if _, ok := s.live_query_ids[id]; ok {
					delete_key(&s.live_query_ids, id)
					s.live_queries = len(s.live_query_ids)
				} else {
					s.double_delete_count += 1
					mock_push_error(s, GL_INVALID_VALUE)
				}
			}
		},
		begin_query = proc(b: ^GL_Backend, target: GL_Enum, id: u32) {
			s := cast(^Mock_Backend_State)b.data
			if s.active_query_targets[target] {
				mock_push_error(s, GL_INVALID_OPERATION)
			}
			s.active_query_targets[target] = true
			s.begin_query_calls += 1
		},
		end_query = proc(b: ^GL_Backend, target: GL_Enum) {
			s := cast(^Mock_Backend_State)b.data
			if !s.active_query_targets[target] {
				mock_push_error(s, GL_INVALID_OPERATION)
			}
			s.active_query_targets[target] = false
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
			s.live_vao_ids[id] = true
			s.live_vaos = len(s.live_vao_ids)
			s.vao_create_calls += 1
			return id
		},
		delete_vao = proc(b: ^GL_Backend, id: u32) {
			s := cast(^Mock_Backend_State)b.data
			if id != 0 {
				if _, ok := s.live_vao_ids[id]; ok {
					delete_key(&s.live_vao_ids, id)
					s.live_vaos = len(s.live_vao_ids)
				} else {
					s.double_delete_count += 1
					mock_push_error(s, GL_INVALID_VALUE)
				}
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
			s.live_shader_ids[id] = true
			s.shader_kinds[id] = kind
			s.live_shaders = len(s.live_shader_ids)
			return id
		},
		delete_shader = proc(b: ^GL_Backend, id: u32) {
			s := cast(^Mock_Backend_State)b.data
			if id != 0 {
				if _, ok := s.live_shader_ids[id]; ok {
					delete_key(&s.live_shader_ids, id)
					delete_key(&s.shader_kinds, id)
					s.live_shaders = len(s.live_shader_ids)
				} else {
					s.double_delete_count += 1
					mock_push_error(s, GL_INVALID_VALUE)
				}
			}
		},
		shader_source = proc(b: ^GL_Backend, id: u32, src: string) {},
		compile_shader = proc(b: ^GL_Backend, id: u32) -> (bool, string) {
			s := cast(^Mock_Backend_State)b.data
			if s.fail_next_compile {
				kind := s.shader_kinds[id]
				stage_match := s.fail_next_compile_stage == .Any ||
					(s.fail_next_compile_stage == .Vertex && kind == GL_VERTEX_SHADER) ||
					(s.fail_next_compile_stage == .Fragment && kind == GL_FRAGMENT_SHADER)
				if stage_match {
					s.fail_next_compile = false
					s.fail_next_compile_stage = .Any
					if len(s.mock_compile_error_log) > 0 {
						return false, s.mock_compile_error_log
					}
					return false, "mock shader compile error"
				}
			}
			return true, ""
		},
		create_program = proc(b: ^GL_Backend) -> u32 {
			s := cast(^Mock_Backend_State)b.data
			id := s.next_id
			s.next_id += 1
			s.live_program_ids[id] = true
			s.live_programs = len(s.live_program_ids)
			return id
		},
		delete_program = proc(b: ^GL_Backend, id: u32) {
			s := cast(^Mock_Backend_State)b.data
			if id != 0 {
				if _, ok := s.live_program_ids[id]; ok {
					delete_key(&s.live_program_ids, id)
					s.live_programs = len(s.live_program_ids)
				} else {
					s.double_delete_count += 1
					mock_push_error(s, GL_INVALID_VALUE)
				}
			}
		},
		attach_shader = proc(b: ^GL_Backend, prog, shader: u32) {},
		detach_shader = proc(b: ^GL_Backend, prog, shader: u32) {},
		bind_attrib_location = proc(b: ^GL_Backend, prog: u32, index: u32, name: string) {
			s := cast(^Mock_Backend_State)b.data
			if _, ok := s.attrib_name_map[name]; !ok {
				s.attrib_name_map[strings.clone(name, s.allocator)] = i32(index)
			} else {
				s.attrib_name_map[name] = i32(index)
			}
		},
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
			s := cast(^Mock_Backend_State)b.data
			if idx, ok := s.attrib_name_map[name]; ok {
				return idx
			}
			idx := i32(len(s.attrib_name_map) % MAX_VERTEX_ATTRIBS)
			s.attrib_name_map[strings.clone(name, s.allocator)] = idx
			return idx
		},
		get_uniform_location = proc(b: ^GL_Backend, prog: u32, name: string) -> i32 {
			if strings.has_prefix(name, "missing_") {
				return -1
			}
			s := cast(^Mock_Backend_State)b.data
			if idx, ok := s.uniform_name_map[name]; ok {
				return idx
			}
			idx := i32(len(s.uniform_name_map))
			s.uniform_name_map[strings.clone(name, s.allocator)] = idx
			return idx
		},
		get_uniform_block_index = proc(b: ^GL_Backend, prog: u32, name: string) -> i32 {
			if strings.has_prefix(name, "missing_") {
				return -1
			}
			s := cast(^Mock_Backend_State)b.data
			if idx, ok := s.ubo_name_map[name]; ok {
				return idx
			}
			idx := i32(len(s.ubo_name_map))
			s.ubo_name_map[strings.clone(name, s.allocator)] = idx
			return idx
		},
		uniform_block_binding = proc(b: ^GL_Backend, prog: u32, block_index, binding: u32) {
			s := cast(^Mock_Backend_State)b.data
			s.last_ubo_bindings[block_index] = binding
		},
		get_program_active_uniform_count = proc(b: ^GL_Backend, prog: u32) -> i32 {
			s := cast(^Mock_Backend_State)b.data
			return i32(len(s.mock_active_uniforms))
		},
		get_active_uniform = proc(b: ^GL_Backend, prog: u32, index: u32, name_buf: []byte) -> (name: string, gl_type: GL_Enum, size: i32, ok: bool) {
			s := cast(^Mock_Backend_State)b.data
			if int(index) >= len(s.mock_active_uniforms) || len(name_buf) == 0 {
				return "", 0, 0, false
			}
			u := s.mock_active_uniforms[index]
			n := min(len(u.name), len(name_buf))
			copy(name_buf[:n], u.name[:n])
			return string(name_buf[:n]), u.gl_type, u.size, true
		},
		get_active_ubo_size = proc(b: ^GL_Backend, prog: u32, block_index: u32) -> i32 {
			s := cast(^Mock_Backend_State)b.data
			if sz, ok := s.ubo_block_sizes[i32(block_index)]; ok {
				return sz
			}
			return 0
		},
		get_active_ubo_members = proc(b: ^GL_Backend, prog: u32, block_index: u32, allocator: runtime.Allocator) -> ([]Active_UBO_Member, bool) {
			s := cast(^Mock_Backend_State)b.data
			list, found := s.ubo_block_members[i32(block_index)]
			if !found || len(list) == 0 {
				return nil, true
			}
			out := make([]Active_UBO_Member, len(list), allocator)
			for m, i in list {
				out[i] = Active_UBO_Member{
					name          = strings.clone(m.name, allocator),
					offset        = m.offset,
					gl_type       = m.gl_type,
					size          = m.size,
					array_stride  = m.array_stride,
					matrix_stride = m.matrix_stride,
				}
			}
			return out, true
		},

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
			s := cast(^Mock_Backend_State)b.data
			if s.tf_active {
				mock_push_error(s, GL_INVALID_OPERATION)
			}
			s.tf_active = true
			s.tf_begin_calls += 1
		},
		end_transform_feedback = proc(b: ^GL_Backend) {
			s := cast(^Mock_Backend_State)b.data
			if !s.tf_active {
				mock_push_error(s, GL_INVALID_OPERATION)
			}
			s.tf_active = false
			s.tf_end_calls += 1
		},

		draw_arrays = proc(b: ^GL_Backend, mode: GL_Enum, first, count: i32) {
			s := cast(^Mock_Backend_State)b.data
			if first < 0 || count < 0 {
				mock_push_error(s, GL_INVALID_VALUE)
			}
			s.draw_arrays_calls += 1
			s.last_draw_mode = mode
			s.last_draw_count = count
			s.last_draw_instances = 1
		},
		draw_elements = proc(b: ^GL_Backend, mode: GL_Enum, count: i32, index_type: GL_Enum, offset: uintptr) {
			s := cast(^Mock_Backend_State)b.data
			if count < 0 {
				mock_push_error(s, GL_INVALID_VALUE)
			}
			s.draw_elements_calls += 1
			s.last_draw_mode = mode
			s.last_draw_count = count
			s.last_draw_instances = 1
		},
		draw_arrays_instanced = proc(b: ^GL_Backend, mode: GL_Enum, first, count, instances: i32) {
			s := cast(^Mock_Backend_State)b.data
			if first < 0 || count < 0 || instances < 0 {
				mock_push_error(s, GL_INVALID_VALUE)
			}
			s.draw_instanced_calls += 1
			s.last_draw_mode = mode
			s.last_draw_count = count
			s.last_draw_instances = instances
		},
		draw_elements_instanced = proc(b: ^GL_Backend, mode: GL_Enum, count: i32, index_type: GL_Enum, offset: uintptr, instances: i32) {
			s := cast(^Mock_Backend_State)b.data
			if count < 0 || instances < 0 {
				mock_push_error(s, GL_INVALID_VALUE)
			}
			s.draw_instanced_calls += 1
			s.last_draw_mode = mode
			s.last_draw_count = count
			s.last_draw_instances = instances
		},
		finish = proc(b: ^GL_Backend) {},
		flush = proc(b: ^GL_Backend) {},
		push_debug_group = proc(b: ^GL_Backend, label: string) {
			s := cast(^Mock_Backend_State)b.data
			s.debug_group_pushes += 1
			s.debug_group_depth += 1
		},
		pop_debug_group = proc(b: ^GL_Backend) {
			s := cast(^Mock_Backend_State)b.data
			if s.debug_group_depth > 0 {
				s.debug_group_depth -= 1
			}
		},
		object_label = proc(b: ^GL_Backend, identifier: GL_Enum, id: u32, label: string) {
			if id == 0 || len(label) == 0 {
				return
			}
			s := cast(^Mock_Backend_State)b.data
			s.label_calls += 1
		},
		enable_debug_output = proc(b: ^GL_Backend, ctx: ^Context, enable: bool) -> bool {
			return false
		},
	}
}
