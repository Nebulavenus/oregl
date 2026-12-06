#+build !js
package oregl

import "base:intrinsics"
import "base:runtime"
import "core:strings"
import gl "vendor:OpenGL"

Desktop_GL_State :: struct {
	allocator:        runtime.Allocator,
	width:            i32,
	height:           i32,
	log_buf:          [2048]byte,
	debug_ctx:        ^Context,
	callback_context: runtime.Context,
}

@(private="package")
gl_is_compressed_internal_fmt :: proc(internal_fmt: GL_Enum) -> bool {
	switch internal_fmt {
	case GL_COMPRESSED_RGB8_ETC2, GL_COMPRESSED_RGBA8_ETC2_EAC,
	     GL_COMPRESSED_RGB_S3TC_DXT1_EXT, GL_COMPRESSED_RGBA_S3TC_DXT1_EXT,
	     GL_COMPRESSED_RGBA_S3TC_DXT5_EXT, GL_COMPRESSED_RGBA_ASTC_4x4_KHR:
		return true
	}
	return false
}

@(private="package")
gl_make_cstring :: proc(s: string, buf: []byte, alloc: runtime.Allocator) -> (cs: cstring, heap: bool) {
	if len(s) < len(buf) {
		if len(s) > 0 {
			copy(buf[:len(s)], s)
		}
		buf[len(s)] = 0
		return cstring(raw_data(buf)), false
	}
	return strings.clone_to_cstring(s, alloc), true
}

@(private="package")
gl_debug_message_proc :: proc "c" (
	source: u32,
	type: u32,
	id: u32,
	severity: u32,
	length: i32,
	message: cstring,
	userParam: rawptr,
) {
	if severity == gl.DEBUG_SEVERITY_NOTIFICATION || userParam == nil || message == nil {
		return
	}
	s := cast(^Desktop_GL_State)userParam
	if s.debug_ctx == nil {
		return
	}
	context = s.callback_context
	msg := length > 0 ? string((cast([^]u8)message)[:length]) : string(message)
	sev := Debug_Severity.Info
	if type == gl.DEBUG_TYPE_ERROR || type == gl.DEBUG_TYPE_UNDEFINED_BEHAVIOR {
		sev = .Error
	} else if severity == gl.DEBUG_SEVERITY_HIGH || severity == gl.DEBUG_SEVERITY_MEDIUM {
		sev = .Warning
	}
	report_issue(s.debug_ctx, sev, .GL_Driver, msg)
}

@(private="package")
gl_core_procs_loaded :: proc() -> bool {
	return gl.impl_CreateProgram != nil &&
	       gl.impl_CreateShader != nil &&
	       gl.impl_GenBuffers != nil &&
	       gl.impl_GenTextures != nil &&
	       gl.impl_GenVertexArrays != nil &&
	       gl.impl_GenFramebuffers != nil &&
	       gl.impl_GenRenderbuffers != nil &&
	       gl.impl_GenSamplers != nil &&
	       gl.impl_GenQueries != nil &&
	       gl.impl_FenceSync != nil &&
	       gl.impl_DrawArrays != nil &&
	       gl.impl_DrawElements != nil &&
	       gl.impl_UniformBlockBinding != nil &&
	       gl.impl_GetActiveUniform != nil &&
	       gl.impl_GetActiveUniformBlockiv != nil &&
	       gl.impl_BlitFramebuffer != nil &&
	       gl.impl_RenderbufferStorageMultisample != nil &&
	       gl.impl_TexImage3D != nil &&
	       gl.impl_BeginTransformFeedback != nil &&
	       gl.impl_CopyBufferSubData != nil
}

@(private="package")
create_platform_backend :: proc(opts: Init_Options, allocator: runtime.Allocator) -> (GL_Backend, bool) {
	if !gl_core_procs_loaded() {
		return {}, false
	}

	state := new(Desktop_GL_State, allocator)
	state.allocator = allocator
	state.width = opts.width > 0 ? opts.width : 800
	state.height = opts.height > 0 ? opts.height : 600

	gl.Enable(gl.PROGRAM_POINT_SIZE)
	gl.Enable(gl.TEXTURE_CUBE_MAP_SEAMLESS)

	b := GL_Backend{
		kind = .OpenGL,
		data = state,

		destroy_backend = proc(b: ^GL_Backend) {
			s := cast(^Desktop_GL_State)b.data
			if s != nil {
				if s.debug_ctx != nil && gl.impl_DebugMessageCallback != nil {
					gl.DebugMessageCallback(nil, nil)
					gl.Disable(gl.DEBUG_OUTPUT)
				}
				free(s, s.allocator)
				b.data = nil
			}
		},

		get_error = proc(b: ^GL_Backend) -> GL_Enum {
			return GL_Enum(gl.GetError())
		},
		get_integer = proc(b: ^GL_Backend, pname: GL_Enum) -> i32 {
			val: i32
			gl.GetIntegerv(u32(pname), &val)
			return val
		},
		get_integer2 = proc(b: ^GL_Backend, pname: GL_Enum) -> [2]i32 {
			val: [2]i32
			gl.GetIntegerv(u32(pname), &val[0])
			return val
		},
		get_float = proc(b: ^GL_Backend, pname: GL_Enum) -> f32 {
			val: f32
			gl.GetFloatv(u32(pname), &val)
			return val
		},
		get_string = proc(b: ^GL_Backend, pname: GL_Enum) -> string {
			if gl.impl_GetString == nil {
				return ""
			}
			cs := gl.GetString(u32(pname))
			if cs == nil {
				return ""
			}
			return string(cs)
		},
		has_extension = proc(b: ^GL_Backend, name: string) -> bool {
			if name == "EXT_color_buffer_float" || name == "EXT_color_buffer_half_float" ||
			   name == "EXT_float_blend" || name == "OES_texture_float_linear" {
				return true
			}
			if name == "EXT_disjoint_timer_query_webgl2" {
				return gl.impl_GetQueryObjectui64v != nil
			}
			if name == "WEBGL_compressed_texture_etc" {
				major, minor: i32
				gl.GetIntegerv(gl.MAJOR_VERSION, &major)
				gl.GetIntegerv(gl.MINOR_VERSION, &minor)
				if major > 4 || (major == 4 && minor >= 3) {
					return true
				}
			}
			if gl.impl_GetStringi == nil {
				return false
			}
			num_ext: i32
			gl.GetIntegerv(gl.NUM_EXTENSIONS, &num_ext)
			for i in 0 ..< num_ext {
				ext_c := gl.GetStringi(gl.EXTENSIONS, u32(i))
				if ext_c != nil {
					ext := string(ext_c)
					if ext == name {
						return true
					}
					if name == "EXT_texture_filter_anisotropic" &&
					   (ext == "GL_EXT_texture_filter_anisotropic" || ext == "GL_ARB_texture_filter_anisotropic") {
						return true
					}
					if name == "WEBGL_compressed_texture_s3tc" && ext == "GL_EXT_texture_compression_s3tc" {
						return true
					}
					if name == "WEBGL_compressed_texture_etc" && ext == "GL_ARB_ES3_compatibility" {
						return true
					}
					if name == "WEBGL_compressed_texture_astc" && ext == "GL_KHR_texture_compression_astc_ldr" {
						return true
					}
				}
			}
			return false
		},
		enable_extension = proc(b: ^GL_Backend, name: string) -> bool {
			return b.has_extension(b, name)
		},
		drawing_buffer_size = proc(b: ^GL_Backend) -> (i32, i32) {
			s := cast(^Desktop_GL_State)b.data
			return s.width, s.height
		},
		set_drawing_buffer_size = proc(b: ^GL_Backend, w, h: i32) {
			s := cast(^Desktop_GL_State)b.data
			s.width = w
			s.height = h
		},

		enable = proc(b: ^GL_Backend, cap: GL_Enum) {
			gl.Enable(u32(cap))
		},
		disable = proc(b: ^GL_Backend, cap: GL_Enum) {
			gl.Disable(u32(cap))
		},
		viewport = proc(b: ^GL_Backend, x, y, w, h: i32) {
			gl.Viewport(x, y, w, h)
		},
		scissor = proc(b: ^GL_Backend, x, y, w, h: i32) {
			gl.Scissor(x, y, w, h)
		},
		depth_mask = proc(b: ^GL_Backend, flag: bool) {
			gl.DepthMask(flag)
		},
		depth_func = proc(b: ^GL_Backend, fn: GL_Enum) {
			gl.DepthFunc(u32(fn))
		},
		depth_range = proc(b: ^GL_Backend, near_val, far_val: f32) {
			gl.DepthRange(f64(near_val), f64(far_val))
		},
		blend_func_separate = proc(b: ^GL_Backend, src_rgb, dst_rgb, src_a, dst_a: GL_Enum) {
			gl.BlendFuncSeparate(u32(src_rgb), u32(dst_rgb), u32(src_a), u32(dst_a))
		},
		blend_equation_separate = proc(b: ^GL_Backend, eq_rgb, eq_a: GL_Enum) {
			gl.BlendEquationSeparate(u32(eq_rgb), u32(eq_a))
		},
		blend_color = proc(b: ^GL_Backend, r, g, b_col, a: f32) {
			gl.BlendColor(r, g, b_col, a)
		},
		stencil_mask_separate = proc(b: ^GL_Backend, face: GL_Enum, mask: u32) {
			gl.StencilMaskSeparate(u32(face), mask)
		},
		stencil_func_separate = proc(b: ^GL_Backend, face, fn: GL_Enum, ref: i32, mask: u32) {
			gl.StencilFuncSeparate(u32(face), u32(fn), ref, mask)
		},
		stencil_op_separate = proc(b: ^GL_Backend, face, fail, zfail, zpass: GL_Enum) {
			gl.StencilOpSeparate(u32(face), u32(fail), u32(zfail), u32(zpass))
		},
		cull_face = proc(b: ^GL_Backend, face: GL_Enum) {
			gl.CullFace(u32(face))
		},
		front_face = proc(b: ^GL_Backend, face: GL_Enum) {
			gl.FrontFace(u32(face))
		},
		polygon_offset = proc(b: ^GL_Backend, factor, units: f32) {
			gl.PolygonOffset(factor, units)
		},
		color_mask = proc(b: ^GL_Backend, r, g, b_col, a: bool) {
			gl.ColorMask(r, g, b_col, a)
		},
		line_width = proc(b: ^GL_Backend, width: f32) {
			gl.LineWidth(width)
		},
		sample_coverage = proc(b: ^GL_Backend, value: f32, invert: bool) {
			gl.SampleCoverage(value, invert)
		},

		clear_color = proc(b: ^GL_Backend, r, g, b_col, a: f32) {
			gl.ClearColor(r, g, b_col, a)
		},
		clear_depth = proc(b: ^GL_Backend, d: f32) {
			gl.ClearDepth(f64(d))
		},
		clear_stencil = proc(b: ^GL_Backend, s: i32) {
			gl.ClearStencil(s)
		},
		clear = proc(b: ^GL_Backend, mask: u32) {
			gl.Clear(mask)
		},
		clear_buffer_fv = proc(b: ^GL_Backend, buffer: GL_Enum, drawbuffer: i32, values: []f32) {
			if len(values) > 0 {
				gl.ClearBufferfv(u32(buffer), drawbuffer, raw_data(values))
			}
		},
		clear_buffer_iv = proc(b: ^GL_Backend, buffer: GL_Enum, drawbuffer: i32, values: []i32) {
			if len(values) > 0 {
				gl.ClearBufferiv(u32(buffer), drawbuffer, raw_data(values))
			}
		},
		clear_buffer_uiv = proc(b: ^GL_Backend, buffer: GL_Enum, drawbuffer: i32, values: []u32) {
			if len(values) > 0 {
				gl.ClearBufferuiv(u32(buffer), drawbuffer, raw_data(values))
			}
		},
		clear_buffer_fi = proc(b: ^GL_Backend, buffer: GL_Enum, drawbuffer: i32, depth: f32, stencil: i32) {
			gl.ClearBufferfi(u32(buffer), drawbuffer, depth, stencil)
		},

		create_buffer = proc(b: ^GL_Backend) -> u32 {
			id: u32
			gl.GenBuffers(1, &id)
			return id
		},
		delete_buffer = proc(b: ^GL_Backend, id: u32) {
			v := id
			gl.DeleteBuffers(1, &v)
		},
		bind_buffer = proc(b: ^GL_Backend, target: GL_Enum, id: u32) {
			gl.BindBuffer(u32(target), id)
		},
		buffer_data = proc(b: ^GL_Backend, target: GL_Enum, size: int, data: rawptr, usage: GL_Enum) {
			gl.BufferData(u32(target), size, data, u32(usage))
		},
		buffer_sub_data = proc(b: ^GL_Backend, target: GL_Enum, offset: uintptr, size: int, data: rawptr) {
			gl.BufferSubData(u32(target), int(offset), size, data)
		},
		copy_buffer_sub_data = proc(b: ^GL_Backend, read_target, write_target: GL_Enum, read_off, write_off, size: int) {
			gl.CopyBufferSubData(u32(read_target), u32(write_target), read_off, write_off, size)
		},
		get_buffer_sub_data = proc(b: ^GL_Backend, target: GL_Enum, src_offset: int, dst: []byte) {
			if len(dst) > 0 {
				gl.GetBufferSubData(u32(target), src_offset, len(dst), raw_data(dst))
			}
		},
		bind_buffer_base = proc(b: ^GL_Backend, target: GL_Enum, index: u32, buffer: u32) {
			gl.BindBufferBase(u32(target), index, buffer)
		},
		bind_buffer_range = proc(b: ^GL_Backend, target: GL_Enum, index: u32, buffer: u32, offset, size: int) {
			gl.BindBufferRange(u32(target), index, buffer, offset, size)
		},

		create_texture = proc(b: ^GL_Backend) -> u32 {
			id: u32
			gl.GenTextures(1, &id)
			return id
		},
		delete_texture = proc(b: ^GL_Backend, id: u32) {
			v := id
			gl.DeleteTextures(1, &v)
		},
		active_texture = proc(b: ^GL_Backend, unit: i32) {
			gl.ActiveTexture(u32(GL_TEXTURE0) + u32(unit))
		},
		bind_texture = proc(b: ^GL_Backend, target: GL_Enum, id: u32) {
			gl.BindTexture(u32(target), id)
		},
		tex_parameter_i = proc(b: ^GL_Backend, target, pname: GL_Enum, param: i32) {
			gl.TexParameteri(u32(target), u32(pname), param)
		},
		tex_parameter_f = proc(b: ^GL_Backend, target, pname: GL_Enum, param: f32) {
			gl.TexParameterf(u32(target), u32(pname), param)
		},
		pixel_store_i = proc(b: ^GL_Backend, pname: GL_Enum, param: i32) {
			if pname == GL_UNPACK_FLIP_Y_WEBGL {
				return
			}
			gl.PixelStorei(u32(pname), param)
		},
		tex_storage_2d = proc(b: ^GL_Backend, target: GL_Enum, levels: i32, internal_fmt, fmt, pixel_type: GL_Enum, w, h: i32) {
			if gl.impl_TexStorage2D != nil {
				gl.TexStorage2D(u32(target), levels, u32(internal_fmt), w, h)
				return
			}
			if gl_is_compressed_internal_fmt(internal_fmt) {
				return
			}
			mw := w
			mh := h
			for lvl in 0 ..< levels {
				if target == GL_TEXTURE_CUBE_MAP {
					for face in u32(0) ..< 6 {
						gl.TexImage2D(u32(GL_TEXTURE_CUBE_MAP_POSITIVE_X) + face, lvl, i32(internal_fmt), mw, mh, 0, u32(fmt), u32(pixel_type), nil)
					}
				} else {
					gl.TexImage2D(u32(target), lvl, i32(internal_fmt), mw, mh, 0, u32(fmt), u32(pixel_type), nil)
				}
				mw = max(1, mw / 2)
				mh = max(1, mh / 2)
			}
			if levels > 0 {
				gl.TexParameteri(u32(target), u32(GL_TEXTURE_MAX_LEVEL), levels - 1)
			}
		},
		tex_storage_3d = proc(b: ^GL_Backend, target: GL_Enum, levels: i32, internal_fmt, fmt, pixel_type: GL_Enum, w, h, d: i32) {
			if gl.impl_TexStorage3D != nil {
				gl.TexStorage3D(u32(target), levels, u32(internal_fmt), w, h, d)
				return
			}
			if gl_is_compressed_internal_fmt(internal_fmt) {
				return
			}
			mw := w
			mh := h
			md := d
			for lvl in 0 ..< levels {
				gl.TexImage3D(u32(target), lvl, i32(internal_fmt), mw, mh, md, 0, u32(fmt), u32(pixel_type), nil)
				mw = max(1, mw / 2)
				mh = max(1, mh / 2)
				if target == GL_TEXTURE_3D {
					md = max(1, md / 2)
				}
			}
			if levels > 0 {
				gl.TexParameteri(u32(target), u32(GL_TEXTURE_MAX_LEVEL), levels - 1)
			}
		},
		tex_image_2d = proc(b: ^GL_Backend, target: GL_Enum, level: i32, internal_fmt: GL_Enum, w, h: i32, fmt, pixel_type: GL_Enum, size: int, data: rawptr) {
			gl.TexImage2D(u32(target), level, i32(internal_fmt), w, h, 0, u32(fmt), u32(pixel_type), data)
		},
		tex_sub_image_2d = proc(b: ^GL_Backend, target: GL_Enum, level, x, y, w, h: i32, fmt, pixel_type: GL_Enum, size: int, data: rawptr) {
			gl.TexSubImage2D(u32(target), level, x, y, w, h, u32(fmt), u32(pixel_type), data)
		},
		tex_image_3d = proc(b: ^GL_Backend, target: GL_Enum, level: i32, internal_fmt: GL_Enum, w, h, d: i32, fmt, pixel_type: GL_Enum, size: int, data: rawptr) {
			gl.TexImage3D(u32(target), level, i32(internal_fmt), w, h, d, 0, u32(fmt), u32(pixel_type), data)
		},
		tex_sub_image_3d = proc(b: ^GL_Backend, target: GL_Enum, level, x, y, z, w, h, d: i32, fmt, pixel_type: GL_Enum, size: int, data: rawptr) {
			gl.TexSubImage3D(u32(target), level, x, y, z, w, h, d, u32(fmt), u32(pixel_type), data)
		},
		tex_sub_image_2d_pbo = proc(b: ^GL_Backend, target: GL_Enum, level, x, y, w, h: i32, fmt, pixel_type: GL_Enum, pbo_id: u32, byte_offset: uintptr) {
			if pbo_id == 0 {
				return
			}
			gl.BindBuffer(gl.PIXEL_UNPACK_BUFFER, pbo_id)
			gl.TexSubImage2D(u32(target), level, x, y, w, h, u32(fmt), u32(pixel_type), rawptr(byte_offset))
			gl.BindBuffer(gl.PIXEL_UNPACK_BUFFER, 0)
		},
		tex_sub_image_3d_pbo = proc(b: ^GL_Backend, target: GL_Enum, level, x, y, z, w, h, d: i32, fmt, pixel_type: GL_Enum, pbo_id: u32, byte_offset: uintptr) {
			if pbo_id == 0 {
				return
			}
			gl.BindBuffer(gl.PIXEL_UNPACK_BUFFER, pbo_id)
			gl.TexSubImage3D(u32(target), level, x, y, z, w, h, d, u32(fmt), u32(pixel_type), rawptr(byte_offset))
			gl.BindBuffer(gl.PIXEL_UNPACK_BUFFER, 0)
		},
		copy_tex_sub_image_2d = proc(b: ^GL_Backend, target: GL_Enum, level, xoffset, yoffset, x, y, w, h: i32) {
			gl.CopyTexSubImage2D(u32(target), level, xoffset, yoffset, x, y, w, h)
		},
		copy_tex_sub_image_3d = proc(b: ^GL_Backend, target: GL_Enum, level, xoffset, yoffset, zoffset, x, y, w, h: i32) {
			gl.CopyTexSubImage3D(u32(target), level, xoffset, yoffset, zoffset, x, y, w, h)
		},
		compressed_tex_image_2d = proc(b: ^GL_Backend, target: GL_Enum, level: i32, internal_fmt: GL_Enum, w, h: i32, size: int, data: rawptr) {
			gl.CompressedTexImage2D(u32(target), level, u32(internal_fmt), w, h, 0, i32(size), data)
		},
		compressed_tex_sub_image_2d = proc(b: ^GL_Backend, target: GL_Enum, level, x, y, w, h: i32, fmt: GL_Enum, size: int, data: rawptr) {
			gl.CompressedTexSubImage2D(u32(target), level, x, y, w, h, u32(fmt), i32(size), data)
		},
		compressed_tex_image_3d = proc(b: ^GL_Backend, target: GL_Enum, level: i32, internal_fmt: GL_Enum, w, h, d: i32, size: int, data: rawptr) {
			gl.CompressedTexImage3D(u32(target), level, u32(internal_fmt), w, h, d, 0, i32(size), data)
		},
		compressed_tex_sub_image_3d = proc(b: ^GL_Backend, target: GL_Enum, level, x, y, z, w, h, d: i32, fmt: GL_Enum, size: int, data: rawptr) {
			gl.CompressedTexSubImage3D(u32(target), level, x, y, z, w, h, d, u32(fmt), i32(size), data)
		},
		compressed_tex_sub_image_2d_pbo = proc(b: ^GL_Backend, target: GL_Enum, level, x, y, w, h: i32, fmt: GL_Enum, size: int, pbo_id: u32, byte_offset: uintptr) {
			if pbo_id == 0 {
				return
			}
			gl.BindBuffer(gl.PIXEL_UNPACK_BUFFER, pbo_id)
			gl.CompressedTexSubImage2D(u32(target), level, x, y, w, h, u32(fmt), i32(size), rawptr(byte_offset))
			gl.BindBuffer(gl.PIXEL_UNPACK_BUFFER, 0)
		},
		compressed_tex_sub_image_3d_pbo = proc(b: ^GL_Backend, target: GL_Enum, level, x, y, z, w, h, d: i32, fmt: GL_Enum, size: int, pbo_id: u32, byte_offset: uintptr) {
			if pbo_id == 0 {
				return
			}
			gl.BindBuffer(gl.PIXEL_UNPACK_BUFFER, pbo_id)
			gl.CompressedTexSubImage3D(u32(target), level, x, y, z, w, h, d, u32(fmt), i32(size), rawptr(byte_offset))
			gl.BindBuffer(gl.PIXEL_UNPACK_BUFFER, 0)
		},
		generate_mipmap = proc(b: ^GL_Backend, target: GL_Enum) {
			gl.GenerateMipmap(u32(target))
		},

		create_sampler = proc(b: ^GL_Backend) -> u32 {
			id: u32
			gl.GenSamplers(1, &id)
			return id
		},
		delete_sampler = proc(b: ^GL_Backend, id: u32) {
			v := id
			gl.DeleteSamplers(1, &v)
		},
		bind_sampler = proc(b: ^GL_Backend, unit: i32, id: u32) {
			gl.BindSampler(u32(unit), id)
		},
		sampler_parameter_i = proc(b: ^GL_Backend, id: u32, pname: GL_Enum, param: i32) {
			gl.SamplerParameteri(id, u32(pname), param)
		},
		sampler_parameter_f = proc(b: ^GL_Backend, id: u32, pname: GL_Enum, param: f32) {
			gl.SamplerParameterf(id, u32(pname), param)
		},

		create_renderbuffer = proc(b: ^GL_Backend) -> u32 {
			id: u32
			gl.GenRenderbuffers(1, &id)
			return id
		},
		delete_renderbuffer = proc(b: ^GL_Backend, id: u32) {
			v := id
			gl.DeleteRenderbuffers(1, &v)
		},
		bind_renderbuffer = proc(b: ^GL_Backend, id: u32) {
			gl.BindRenderbuffer(gl.RENDERBUFFER, id)
		},
		renderbuffer_storage = proc(b: ^GL_Backend, internal_fmt: GL_Enum, w, h: i32) {
			gl.RenderbufferStorage(gl.RENDERBUFFER, u32(internal_fmt), w, h)
		},
		renderbuffer_storage_multisample = proc(b: ^GL_Backend, samples: i32, internal_fmt: GL_Enum, w, h: i32) {
			gl.RenderbufferStorageMultisample(gl.RENDERBUFFER, samples, u32(internal_fmt), w, h)
		},

		create_framebuffer = proc(b: ^GL_Backend) -> u32 {
			id: u32
			gl.GenFramebuffers(1, &id)
			return id
		},
		delete_framebuffer = proc(b: ^GL_Backend, id: u32) {
			v := id
			gl.DeleteFramebuffers(1, &v)
		},
		bind_framebuffer = proc(b: ^GL_Backend, target: GL_Enum, id: u32) {
			gl.BindFramebuffer(u32(target), id)
		},
		framebuffer_texture_2d = proc(b: ^GL_Backend, target, attachment, tex_target: GL_Enum, tex: u32, level: i32) {
			gl.FramebufferTexture2D(u32(target), u32(attachment), u32(tex_target), tex, level)
		},
		framebuffer_texture_layer = proc(b: ^GL_Backend, target, attachment: GL_Enum, tex: u32, level, layer: i32) {
			gl.FramebufferTextureLayer(u32(target), u32(attachment), tex, level, layer)
		},
		framebuffer_renderbuffer = proc(b: ^GL_Backend, target, attachment: GL_Enum, rb: u32) {
			gl.FramebufferRenderbuffer(u32(target), u32(attachment), gl.RENDERBUFFER, rb)
		},
		check_framebuffer_status = proc(b: ^GL_Backend, target: GL_Enum) -> GL_Enum {
			return GL_Enum(gl.CheckFramebufferStatus(u32(target)))
		},
		draw_buffers = proc(b: ^GL_Backend, buffers: []GL_Enum, is_default_fb: bool) {
			if is_default_fb {
				gl.DrawBuffer(gl.BACK)
				return
			}
			tmp: [MAX_COLOR_ATTACHMENTS]u32
			n := min(len(buffers), MAX_COLOR_ATTACHMENTS)
			for i in 0 ..< n {
				tmp[i] = u32(buffers[i])
			}
			gl.DrawBuffers(i32(n), &tmp[0])
		},
		read_buffer = proc(b: ^GL_Backend, src: GL_Enum) {
			gl.ReadBuffer(u32(src))
		},
		blit_framebuffer = proc(b: ^GL_Backend, sx0, sy0, sx1, sy1, dx0, dy0, dx1, dy1: i32, mask: u32, filter: GL_Enum) {
			gl.BlitFramebuffer(sx0, sy0, sx1, sy1, dx0, dy0, dx1, dy1, mask, u32(filter))
		},
		invalidate_framebuffer = proc(b: ^GL_Backend, target: GL_Enum, attachments: []GL_Enum) {
			if gl.impl_InvalidateFramebuffer == nil || len(attachments) == 0 {
				return
			}
			tmp: [MAX_COLOR_ATTACHMENTS + 2]u32
			n := min(len(attachments), len(tmp))
			for i in 0 ..< n {
				tmp[i] = u32(attachments[i])
			}
			gl.InvalidateFramebuffer(u32(target), i32(n), &tmp[0])
		},
		read_pixels = proc(b: ^GL_Backend, x, y, w, h: i32, fmt, pixel_type: GL_Enum, dst: []byte) {
			if len(dst) > 0 {
				gl.ReadPixels(x, y, w, h, u32(fmt), u32(pixel_type), raw_data(dst))
			}
		},
		read_pixels_pbo = proc(b: ^GL_Backend, pbo_id: u32, x, y, w, h: i32, fmt, pixel_type: GL_Enum) -> bool {
			if pbo_id == 0 {
				return false
			}
			gl.BindBuffer(gl.PIXEL_PACK_BUFFER, pbo_id)
			gl.ReadPixels(x, y, w, h, u32(fmt), u32(pixel_type), nil)
			gl.BindBuffer(gl.PIXEL_PACK_BUFFER, 0)
			return true
		},

		fence_sync = proc(b: ^GL_Backend) -> Sync_Id {
			s := gl.FenceSync(u32(GL_SYNC_GPU_COMMANDS_COMPLETE), 0)
			gl.Flush()
			return Sync_Id(uintptr(s))
		},
		client_wait_sync = proc(b: ^GL_Backend, id: Sync_Id, timeout_ns: u64) -> bool {
			if id == 0 {
				return true
			}
			res := gl.ClientWaitSync(gl.sync_t(uintptr(id)), GL_SYNC_FLUSH_COMMANDS_BIT, timeout_ns)
			return res == u32(GL_ALREADY_SIGNALED) || res == u32(GL_CONDITION_SATISFIED)
		},
		delete_sync = proc(b: ^GL_Backend, id: Sync_Id) {
			if id != 0 {
				gl.DeleteSync(gl.sync_t(uintptr(id)))
			}
		},

		create_query = proc(b: ^GL_Backend) -> u32 {
			id: u32
			gl.GenQueries(1, &id)
			return id
		},
		delete_query = proc(b: ^GL_Backend, id: u32) {
			if id != 0 {
				v := id
				gl.DeleteQueries(1, &v)
			}
		},
		begin_query = proc(b: ^GL_Backend, target: GL_Enum, id: u32) {
			t := target == GL_ANY_SAMPLES_PASSED_CONSERVATIVE ? GL_ANY_SAMPLES_PASSED : target
			gl.BeginQuery(u32(t), id)
		},
		end_query = proc(b: ^GL_Backend, target: GL_Enum) {
			t := target == GL_ANY_SAMPLES_PASSED_CONSERVATIVE ? GL_ANY_SAMPLES_PASSED : target
			gl.EndQuery(u32(t))
		},
		get_query_result_available = proc(b: ^GL_Backend, id: u32) -> bool {
			val: u32
			gl.GetQueryObjectuiv(id, u32(GL_QUERY_RESULT_AVAILABLE), &val)
			return val != 0
		},
		get_query_result = proc(b: ^GL_Backend, id: u32) -> u32 {
			val: u32
			gl.GetQueryObjectuiv(id, u32(GL_QUERY_RESULT), &val)
			return val
		},
		get_query_result_u64 = proc(b: ^GL_Backend, id: u32) -> u64 {
			if gl.impl_GetQueryObjectui64v != nil {
				val: u64
				gl.GetQueryObjectui64v(id, u32(GL_QUERY_RESULT), &val)
				return val
			}
			val32: u32
			gl.GetQueryObjectuiv(id, u32(GL_QUERY_RESULT), &val32)
			return u64(val32)
		},
		is_timer_disjoint = proc(b: ^GL_Backend) -> bool {
			return false
		},

		create_vao = proc(b: ^GL_Backend) -> u32 {
			id: u32
			gl.GenVertexArrays(1, &id)
			return id
		},
		delete_vao = proc(b: ^GL_Backend, id: u32) {
			v := id
			gl.DeleteVertexArrays(1, &v)
		},
		bind_vao = proc(b: ^GL_Backend, id: u32) {
			gl.BindVertexArray(id)
		},
		enable_vertex_attrib = proc(b: ^GL_Backend, loc: u32) {
			gl.EnableVertexAttribArray(loc)
		},
		disable_vertex_attrib = proc(b: ^GL_Backend, loc: u32) {
			gl.DisableVertexAttribArray(loc)
		},
		vertex_attrib_pointer = proc(b: ^GL_Backend, loc: u32, size: i32, typ: GL_Enum, norm: bool, stride: i32, offset: uintptr) {
			gl.VertexAttribPointer(loc, size, u32(typ), norm, stride, offset)
		},
		vertex_attrib_i_pointer = proc(b: ^GL_Backend, loc: u32, size: i32, typ: GL_Enum, stride: i32, offset: uintptr) {
			gl.VertexAttribIPointer(loc, size, u32(typ), stride, offset)
		},
		vertex_attrib_divisor = proc(b: ^GL_Backend, loc: u32, divisor: u32) {
			gl.VertexAttribDivisor(loc, divisor)
		},
		vertex_attrib_4f = proc(b: ^GL_Backend, loc: u32, x, y, z, w: f32) {
			gl.VertexAttrib4f(loc, x, y, z, w)
		},

		create_shader = proc(b: ^GL_Backend, kind: GL_Enum) -> u32 {
			return gl.CreateShader(u32(kind))
		},
		delete_shader = proc(b: ^GL_Backend, id: u32) {
			gl.DeleteShader(id)
		},
		shader_source = proc(b: ^GL_Backend, id: u32, src: string) {
			ptr := len(src) > 0 ? cstring(raw_data(src)) : cstring("")
			length := i32(len(src))
			gl.ShaderSource(id, 1, &ptr, &length)
		},
		compile_shader = proc(b: ^GL_Backend, id: u32) -> (bool, string) {
			s := cast(^Desktop_GL_State)b.data
			gl.CompileShader(id)
			status: i32
			gl.GetShaderiv(id, gl.COMPILE_STATUS, &status)
			if status == 0 {
				written: i32
				gl.GetShaderInfoLog(id, i32(len(s.log_buf)), &written, raw_data(s.log_buf[:]))
				return false, strings.trim_right_null(string(s.log_buf[:written]))
			}
			return true, ""
		},
		create_program = proc(b: ^GL_Backend) -> u32 {
			return gl.CreateProgram()
		},
		delete_program = proc(b: ^GL_Backend, id: u32) {
			gl.DeleteProgram(id)
		},
		attach_shader = proc(b: ^GL_Backend, prog, shader: u32) {
			gl.AttachShader(prog, shader)
		},
		detach_shader = proc(b: ^GL_Backend, prog, shader: u32) {
			gl.DetachShader(prog, shader)
		},
		bind_attrib_location = proc(b: ^GL_Backend, prog: u32, index: u32, name: string) {
			s := cast(^Desktop_GL_State)b.data
			buf: [256]byte
			cs, heap := gl_make_cstring(name, buf[:], s.allocator)
			defer if heap { delete(cs, s.allocator) }
			gl.BindAttribLocation(prog, index, cs)
		},
		transform_feedback_varyings = proc(b: ^GL_Backend, prog: u32, varyings: []string, mode: GL_Enum) {
			s := cast(^Desktop_GL_State)b.data
			cstrs := make([]cstring, len(varyings), s.allocator)
			defer {
				for cs in cstrs {
					delete(cs, s.allocator)
				}
				delete(cstrs, s.allocator)
			}
			for v, i in varyings {
				cstrs[i] = strings.clone_to_cstring(v, s.allocator)
			}
			gl.TransformFeedbackVaryings(prog, i32(len(cstrs)), raw_data(cstrs), u32(mode))
		},
		link_program = proc(b: ^GL_Backend, prog: u32) -> (bool, string) {
			s := cast(^Desktop_GL_State)b.data
			gl.LinkProgram(prog)
			status: i32
			gl.GetProgramiv(prog, gl.LINK_STATUS, &status)
			if status == 0 {
				written: i32
				gl.GetProgramInfoLog(prog, i32(len(s.log_buf)), &written, raw_data(s.log_buf[:]))
				return false, strings.trim_right_null(string(s.log_buf[:written]))
			}
			return true, ""
		},
		use_program = proc(b: ^GL_Backend, prog: u32) {
			gl.UseProgram(prog)
		},
		get_attrib_location = proc(b: ^GL_Backend, prog: u32, name: string) -> i32 {
			s := cast(^Desktop_GL_State)b.data
			buf: [256]byte
			cs, heap := gl_make_cstring(name, buf[:], s.allocator)
			defer if heap { delete(cs, s.allocator) }
			return gl.GetAttribLocation(prog, cs)
		},
		get_uniform_location = proc(b: ^GL_Backend, prog: u32, name: string) -> i32 {
			s := cast(^Desktop_GL_State)b.data
			buf: [256]byte
			cs, heap := gl_make_cstring(name, buf[:], s.allocator)
			defer if heap { delete(cs, s.allocator) }
			return gl.GetUniformLocation(prog, cs)
		},
		get_uniform_block_index = proc(b: ^GL_Backend, prog: u32, name: string) -> i32 {
			s := cast(^Desktop_GL_State)b.data
			buf: [256]byte
			cs, heap := gl_make_cstring(name, buf[:], s.allocator)
			defer if heap { delete(cs, s.allocator) }
			idx := gl.GetUniformBlockIndex(prog, cs)
			if idx == gl.INVALID_INDEX {
				return -1
			}
			return i32(idx)
		},
		uniform_block_binding = proc(b: ^GL_Backend, prog: u32, block_index, binding: u32) {
			gl.UniformBlockBinding(prog, block_index, binding)
		},
		get_program_active_uniform_count = proc(b: ^GL_Backend, prog: u32) -> i32 {
			if prog == 0 || gl.impl_GetProgramiv == nil {
				return 0
			}
			count: i32
			gl.GetProgramiv(prog, gl.ACTIVE_UNIFORMS, &count)
			return count
		},
		get_active_uniform = proc(b: ^GL_Backend, prog: u32, index: u32, name_buf: []byte) -> (name: string, gl_type: GL_Enum, size: i32, ok: bool) {
			if prog == 0 || len(name_buf) == 0 || gl.impl_GetActiveUniform == nil {
				return "", 0, 0, false
			}
			written: i32
			u_size: i32
			u_type: u32
			gl.GetActiveUniform(prog, index, i32(len(name_buf)), &written, &u_size, &u_type, raw_data(name_buf))
			if written <= 0 {
				return "", 0, 0, false
			}
			n := min(int(written), len(name_buf))
			return string(name_buf[:n]), GL_Enum(u_type), u_size, true
		},
		get_active_ubo_size = proc(b: ^GL_Backend, prog: u32, block_index: u32) -> i32 {
			if prog == 0 || gl.impl_GetActiveUniformBlockiv == nil {
				return 0
			}
			sz: i32
			gl.GetActiveUniformBlockiv(prog, block_index, u32(GL_UNIFORM_BLOCK_DATA_SIZE), &sz)
			return sz
		},
		get_active_ubo_members = proc(b: ^GL_Backend, prog: u32, block_index: u32, allocator: runtime.Allocator) -> ([]Active_UBO_Member, bool) {
			if prog == 0 || gl.impl_GetActiveUniformBlockiv == nil || gl.impl_GetActiveUniformsiv == nil || gl.impl_GetActiveUniform == nil {
				return nil, false
			}
			count: i32
			gl.GetActiveUniformBlockiv(prog, block_index, u32(GL_UNIFORM_BLOCK_ACTIVE_UNIFORMS), &count)
			if count <= 0 {
				return nil, true
			}
			raw_indices := make([]i32, count, allocator)
			defer delete(raw_indices, allocator)
			gl.GetActiveUniformBlockiv(prog, block_index, u32(GL_UNIFORM_BLOCK_ACTIVE_UNIFORM_INDICES), raw_data(raw_indices))

			indices := make([]u32, count, allocator)
			defer delete(indices, allocator)
			for i in 0 ..< int(count) {
				indices[i] = u32(raw_indices[i])
			}

			offsets := make([]i32, count, allocator)
			types := make([]i32, count, allocator)
			sizes := make([]i32, count, allocator)
			array_strides := make([]i32, count, allocator)
			matrix_strides := make([]i32, count, allocator)
			defer delete(offsets, allocator)
			defer delete(types, allocator)
			defer delete(sizes, allocator)
			defer delete(array_strides, allocator)
			defer delete(matrix_strides, allocator)

			gl.GetActiveUniformsiv(prog, count, raw_data(indices), u32(GL_UNIFORM_OFFSET), raw_data(offsets))
			gl.GetActiveUniformsiv(prog, count, raw_data(indices), u32(GL_UNIFORM_TYPE), raw_data(types))
			gl.GetActiveUniformsiv(prog, count, raw_data(indices), u32(GL_UNIFORM_SIZE), raw_data(sizes))
			gl.GetActiveUniformsiv(prog, count, raw_data(indices), u32(GL_UNIFORM_ARRAY_STRIDE), raw_data(array_strides))
			gl.GetActiveUniformsiv(prog, count, raw_data(indices), u32(GL_UNIFORM_MATRIX_STRIDE), raw_data(matrix_strides))

			out := make([]Active_UBO_Member, count, allocator)
			name_buf: [512]byte
			for i in 0 ..< int(count) {
				written: i32
				u_size: i32
				u_type: u32
				gl.GetActiveUniform(prog, indices[i], i32(len(name_buf)), &written, &u_size, &u_type, raw_data(name_buf[:]))
				n := clamp(int(written), 0, len(name_buf))
				out[i] = Active_UBO_Member{
					name          = strings.clone(string(name_buf[:n]), allocator),
					offset        = offsets[i],
					gl_type       = GL_Enum(types[i]),
					size          = sizes[i],
					array_stride  = array_strides[i],
					matrix_stride = matrix_strides[i],
				}
			}
			return out, true
		},

		uniform_1f = proc(b: ^GL_Backend, loc: i32, v0: f32) {
			gl.Uniform1f(loc, v0)
		},
		uniform_2f = proc(b: ^GL_Backend, loc: i32, v0, v1: f32) {
			gl.Uniform2f(loc, v0, v1)
		},
		uniform_3f = proc(b: ^GL_Backend, loc: i32, v0, v1, v2: f32) {
			gl.Uniform3f(loc, v0, v1, v2)
		},
		uniform_4f = proc(b: ^GL_Backend, loc: i32, v0, v1, v2, v3: f32) {
			gl.Uniform4f(loc, v0, v1, v2, v3)
		},
		uniform_1i = proc(b: ^GL_Backend, loc: i32, v0: i32) {
			gl.Uniform1i(loc, v0)
		},
		uniform_2i = proc(b: ^GL_Backend, loc: i32, v0, v1: i32) {
			gl.Uniform2i(loc, v0, v1)
		},
		uniform_3i = proc(b: ^GL_Backend, loc: i32, v0, v1, v2: i32) {
			gl.Uniform3i(loc, v0, v1, v2)
		},
		uniform_4i = proc(b: ^GL_Backend, loc: i32, v0, v1, v2, v3: i32) {
			gl.Uniform4i(loc, v0, v1, v2, v3)
		},
		uniform_1ui = proc(b: ^GL_Backend, loc: i32, v0: u32) {
			gl.Uniform1ui(loc, v0)
		},
		uniform_2ui = proc(b: ^GL_Backend, loc: i32, v0, v1: u32) {
			gl.Uniform2ui(loc, v0, v1)
		},
		uniform_3ui = proc(b: ^GL_Backend, loc: i32, v0, v1, v2: u32) {
			gl.Uniform3ui(loc, v0, v1, v2)
		},
		uniform_4ui = proc(b: ^GL_Backend, loc: i32, v0, v1, v2, v3: u32) {
			gl.Uniform4ui(loc, v0, v1, v2, v3)
		},
		uniform_1fv = proc(b: ^GL_Backend, loc: i32, v: []f32) {
			if len(v) > 0 {
				gl.Uniform1fv(loc, i32(len(v)), raw_data(v))
			}
		},
		uniform_2fv = proc(b: ^GL_Backend, loc: i32, v: [][2]f32) {
			if len(v) > 0 {
				gl.Uniform2fv(loc, i32(len(v)), &v[0][0])
			}
		},
		uniform_3fv = proc(b: ^GL_Backend, loc: i32, v: [][3]f32) {
			if len(v) > 0 {
				gl.Uniform3fv(loc, i32(len(v)), &v[0][0])
			}
		},
		uniform_4fv = proc(b: ^GL_Backend, loc: i32, v: [][4]f32) {
			if len(v) > 0 {
				gl.Uniform4fv(loc, i32(len(v)), &v[0][0])
			}
		},
		uniform_1iv = proc(b: ^GL_Backend, loc: i32, v: []i32) {
			if len(v) > 0 {
				gl.Uniform1iv(loc, i32(len(v)), raw_data(v))
			}
		},
		uniform_2iv = proc(b: ^GL_Backend, loc: i32, v: [][2]i32) {
			if len(v) > 0 {
				gl.Uniform2iv(loc, i32(len(v)), &v[0][0])
			}
		},
		uniform_3iv = proc(b: ^GL_Backend, loc: i32, v: [][3]i32) {
			if len(v) > 0 {
				gl.Uniform3iv(loc, i32(len(v)), &v[0][0])
			}
		},
		uniform_4iv = proc(b: ^GL_Backend, loc: i32, v: [][4]i32) {
			if len(v) > 0 {
				gl.Uniform4iv(loc, i32(len(v)), &v[0][0])
			}
		},
		uniform_1uiv = proc(b: ^GL_Backend, loc: i32, v: []u32) {
			if len(v) > 0 {
				gl.Uniform1uiv(loc, i32(len(v)), raw_data(v))
			}
		},
		uniform_2uiv = proc(b: ^GL_Backend, loc: i32, v: [][2]u32) {
			if len(v) > 0 {
				gl.Uniform2uiv(loc, i32(len(v)), &v[0][0])
			}
		},
		uniform_3uiv = proc(b: ^GL_Backend, loc: i32, v: [][3]u32) {
			if len(v) > 0 {
				gl.Uniform3uiv(loc, i32(len(v)), &v[0][0])
			}
		},
		uniform_4uiv = proc(b: ^GL_Backend, loc: i32, v: [][4]u32) {
			if len(v) > 0 {
				gl.Uniform4uiv(loc, i32(len(v)), &v[0][0])
			}
		},
		uniform_mat2 = proc(b: ^GL_Backend, loc: i32, m: matrix[2, 2]f32) {
			arr := intrinsics.matrix_flatten(m)
			gl.UniformMatrix2fv(loc, 1, false, &arr[0])
		},
		uniform_mat3 = proc(b: ^GL_Backend, loc: i32, m: matrix[3, 3]f32) {
			arr := intrinsics.matrix_flatten(m)
			gl.UniformMatrix3fv(loc, 1, false, &arr[0])
		},
		uniform_mat4 = proc(b: ^GL_Backend, loc: i32, m: matrix[4, 4]f32) {
			arr := intrinsics.matrix_flatten(m)
			gl.UniformMatrix4fv(loc, 1, false, &arr[0])
		},
		uniform_mat2x3 = proc(b: ^GL_Backend, loc: i32, m: matrix[2, 3]f32) {
			arr := intrinsics.matrix_flatten(m)
			gl.UniformMatrix3x2fv(loc, 1, false, &arr[0])
		},
		uniform_mat3x2 = proc(b: ^GL_Backend, loc: i32, m: matrix[3, 2]f32) {
			arr := intrinsics.matrix_flatten(m)
			gl.UniformMatrix2x3fv(loc, 1, false, &arr[0])
		},
		uniform_mat2x4 = proc(b: ^GL_Backend, loc: i32, m: matrix[2, 4]f32) {
			arr := intrinsics.matrix_flatten(m)
			gl.UniformMatrix4x2fv(loc, 1, false, &arr[0])
		},
		uniform_mat4x2 = proc(b: ^GL_Backend, loc: i32, m: matrix[4, 2]f32) {
			arr := intrinsics.matrix_flatten(m)
			gl.UniformMatrix2x4fv(loc, 1, false, &arr[0])
		},
		uniform_mat3x4 = proc(b: ^GL_Backend, loc: i32, m: matrix[3, 4]f32) {
			arr := intrinsics.matrix_flatten(m)
			gl.UniformMatrix4x3fv(loc, 1, false, &arr[0])
		},
		uniform_mat4x3 = proc(b: ^GL_Backend, loc: i32, m: matrix[4, 3]f32) {
			arr := intrinsics.matrix_flatten(m)
			gl.UniformMatrix3x4fv(loc, 1, false, &arr[0])
		},
		uniform_mat2v = proc(b: ^GL_Backend, loc: i32, m: []matrix[2, 2]f32) {
			if len(m) > 0 {
				gl.UniformMatrix2fv(loc, i32(len(m)), false, cast([^]f32)raw_data(m))
			}
		},
		uniform_mat3v = proc(b: ^GL_Backend, loc: i32, m: []matrix[3, 3]f32) {
			if len(m) > 0 {
				gl.UniformMatrix3fv(loc, i32(len(m)), false, cast([^]f32)raw_data(m))
			}
		},
		uniform_mat4v = proc(b: ^GL_Backend, loc: i32, m: []matrix[4, 4]f32) {
			if len(m) > 0 {
				gl.UniformMatrix4fv(loc, i32(len(m)), false, cast([^]f32)raw_data(m))
			}
		},

		begin_transform_feedback = proc(b: ^GL_Backend, mode: GL_Enum) {
			gl.BeginTransformFeedback(u32(mode))
		},
		end_transform_feedback = proc(b: ^GL_Backend) {
			gl.EndTransformFeedback()
		},

		draw_arrays = proc(b: ^GL_Backend, mode: GL_Enum, first, count: i32) {
			gl.DrawArrays(u32(mode), first, count)
		},
		draw_elements = proc(b: ^GL_Backend, mode: GL_Enum, count: i32, index_type: GL_Enum, offset: uintptr) {
			gl.DrawElements(u32(mode), count, u32(index_type), rawptr(offset))
		},
		draw_arrays_instanced = proc(b: ^GL_Backend, mode: GL_Enum, first, count, instances: i32) {
			gl.DrawArraysInstanced(u32(mode), first, count, instances)
		},
		draw_elements_instanced = proc(b: ^GL_Backend, mode: GL_Enum, count: i32, index_type: GL_Enum, offset: uintptr, instances: i32) {
			gl.DrawElementsInstanced(u32(mode), count, u32(index_type), rawptr(offset), instances)
		},
		finish = proc(b: ^GL_Backend) {
			gl.Finish()
		},
		flush = proc(b: ^GL_Backend) {
			gl.Flush()
		},
		push_debug_group = proc(b: ^GL_Backend, label: string) {
			if gl.impl_PushDebugGroup == nil {
				return
			}
			s := cast(^Desktop_GL_State)b.data
			buf: [256]byte
			cs, heap := gl_make_cstring(label, buf[:], s.allocator)
			defer if heap { delete(cs, s.allocator) }
			gl.PushDebugGroup(gl.DEBUG_SOURCE_APPLICATION, 0, i32(len(label)), cs)
		},
		pop_debug_group = proc(b: ^GL_Backend) {
			if gl.impl_PopDebugGroup == nil {
				return
			}
			gl.PopDebugGroup()
		},
		object_label = proc(b: ^GL_Backend, identifier: GL_Enum, id: u32, label: string) {
			if id == 0 || len(label) == 0 || gl.impl_ObjectLabel == nil {
				return
			}
			s := cast(^Desktop_GL_State)b.data
			buf: [256]byte
			cs, heap := gl_make_cstring(label, buf[:], s.allocator)
			defer if heap { delete(cs, s.allocator) }
			gl.ObjectLabel(u32(identifier), id, i32(len(label)), cs)
		},
		enable_debug_output = proc(b: ^GL_Backend, ctx: ^Context, enable: bool) -> bool {
			if gl.impl_DebugMessageCallback == nil {
				return false
			}
			s := cast(^Desktop_GL_State)b.data
			if s == nil {
				return false
			}
			if enable {
				s.debug_ctx = ctx
				s.callback_context = context
				gl.Enable(gl.DEBUG_OUTPUT)
				gl.Enable(gl.DEBUG_OUTPUT_SYNCHRONOUS)
				gl.DebugMessageCallback(gl_debug_message_proc, s)
				return true
			}
			gl.DebugMessageCallback(nil, nil)
			gl.Disable(gl.DEBUG_OUTPUT)
			s.debug_ctx = nil
			return true
		},
	}

	return b, true
}
