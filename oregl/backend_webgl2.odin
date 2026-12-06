#+build js
package oregl

import "base:runtime"
import "core:strings"
import webgl "vendor:wasm/WebGL"

foreign import webgl2_raw "webgl2"

@(default_calling_convention = "contextless")
foreign webgl2_raw {
	@(link_name = "GetSyncParameter")
	_wgl2_get_sync_parameter :: proc(sync: webgl.Sync, pname: webgl.Enum) -> webgl.Enum ---
	@(link_name = "GetQueryParameter")
	_wgl2_get_query_parameter :: proc(query: webgl.Query, pname: webgl.Enum) -> u32 ---
}

WebGL2_State :: struct {
	allocator:     runtime.Allocator,
	log_buf:       [2048]byte,
	has_timer_ext: bool,
}

@(private="package")
create_platform_backend :: proc(opts: Init_Options, allocator: runtime.Allocator) -> (GL_Backend, bool) {
	canvas_id := opts.canvas_id
	if len(canvas_id) == 0 {
		canvas_id = "canvas"
	}

	attrs := webgl.ContextAttributes{}
	if v, has := opts.alpha.?; has && !v {
		attrs += {.disableAlpha}
	}
	if v, has := opts.antialias.?; has && !v {
		attrs += {.disableAntialias}
	}
	if v, has := opts.depth.?; has && !v {
		attrs += {.disableDepth}
	}
	if opts.stencil {
		attrs += {.stencil}
	}
	if opts.preserve_drawing {
		attrs += {.preserveDrawingBuffer}
	}

	if !webgl.CreateCurrentContextById(canvas_id, attrs) {
		return {}, false
	}

	if !webgl.IsWebGL2Supported() {
		return {}, false
	}

	state := new(WebGL2_State, allocator)
	state.allocator = allocator

	b := GL_Backend{
		kind = .WebGL2,
		data = state,

		destroy_backend = proc(b: ^GL_Backend) {
			s := cast(^WebGL2_State)b.data
			if s != nil {
				free(s, s.allocator)
				b.data = nil
			}
		},

		get_error = proc(b: ^GL_Backend) -> GL_Enum {
			return GL_Enum(webgl.GetError())
		},
		get_integer = proc(b: ^GL_Backend, pname: GL_Enum) -> i32 {
			return webgl.GetParameter(webgl.Enum(pname))
		},
		get_integer2 = proc(b: ^GL_Backend, pname: GL_Enum) -> [2]i32 {
			v0, v1, v2, v3: i32
			webgl.GetParameter4i(webgl.Enum(pname), &v0, &v1, &v2, &v3)
			return {v0, v1}
		},
		get_float = proc(b: ^GL_Backend, pname: GL_Enum) -> f32 {
			return f32(webgl.GetParameter(webgl.Enum(pname)))
		},
		get_string = proc(b: ^GL_Backend, pname: GL_Enum) -> string {
			switch pname {
			case GL_VERSION:
				return "WebGL 2.0"
			case GL_SHADING_LANGUAGE_VERSION:
				return "WebGL GLSL ES 3.00"
			}
			return ""
		},
		has_extension = proc(b: ^GL_Backend, name: string) -> bool {
			return webgl.IsExtensionSupported(name)
		},
		enable_extension = proc(b: ^GL_Backend, name: string) -> bool {
			if !webgl.IsExtensionSupported(name) {
				return false
			}
			webgl.GetExtension(name)
			if name == "EXT_disjoint_timer_query_webgl2" {
				s := cast(^WebGL2_State)b.data
				if s != nil {
					s.has_timer_ext = true
				}
			}
			return true
		},
		drawing_buffer_size = proc(b: ^GL_Backend) -> (i32, i32) {
			return webgl.DrawingBufferWidth(), webgl.DrawingBufferHeight()
		},
		set_drawing_buffer_size = proc(b: ^GL_Backend, w, h: i32) {},

		enable = proc(b: ^GL_Backend, cap: GL_Enum) {
			webgl.Enable(webgl.Enum(cap))
		},
		disable = proc(b: ^GL_Backend, cap: GL_Enum) {
			webgl.Disable(webgl.Enum(cap))
		},
		viewport = proc(b: ^GL_Backend, x, y, w, h: i32) {
			webgl.Viewport(x, y, w, h)
		},
		scissor = proc(b: ^GL_Backend, x, y, w, h: i32) {
			webgl.Scissor(x, y, w, h)
		},
		depth_mask = proc(b: ^GL_Backend, flag: bool) {
			webgl.DepthMask(flag)
		},
		depth_func = proc(b: ^GL_Backend, fn: GL_Enum) {
			webgl.DepthFunc(webgl.Enum(fn))
		},
		depth_range = proc(b: ^GL_Backend, near_val, far_val: f32) {
			webgl.DepthRange(near_val, far_val)
		},
		blend_func_separate = proc(b: ^GL_Backend, src_rgb, dst_rgb, src_a, dst_a: GL_Enum) {
			webgl.BlendFuncSeparate(webgl.Enum(src_rgb), webgl.Enum(dst_rgb), webgl.Enum(src_a), webgl.Enum(dst_a))
		},
		blend_equation_separate = proc(b: ^GL_Backend, eq_rgb, eq_a: GL_Enum) {
			webgl.BlendEquationSeparate(webgl.Enum(eq_rgb), webgl.Enum(eq_a))
		},
		blend_color = proc(b: ^GL_Backend, r, g, b_col, a: f32) {
			webgl.BlendColor(r, g, b_col, a)
		},
		stencil_mask_separate = proc(b: ^GL_Backend, face: GL_Enum, mask: u32) {
			webgl.StencilMaskSeparate(webgl.Enum(face), mask)
		},
		stencil_func_separate = proc(b: ^GL_Backend, face, fn: GL_Enum, ref: i32, mask: u32) {
			webgl.StencilFuncSeparate(webgl.Enum(face), webgl.Enum(fn), ref, mask)
		},
		stencil_op_separate = proc(b: ^GL_Backend, face, fail, zfail, zpass: GL_Enum) {
			webgl.StencilOpSeparate(webgl.Enum(face), webgl.Enum(fail), webgl.Enum(zfail), webgl.Enum(zpass))
		},
		cull_face = proc(b: ^GL_Backend, face: GL_Enum) {
			webgl.CullFace(webgl.Enum(face))
		},
		front_face = proc(b: ^GL_Backend, face: GL_Enum) {
			webgl.FrontFace(webgl.Enum(face))
		},
		polygon_offset = proc(b: ^GL_Backend, factor, units: f32) {
			webgl.PolygonOffset(factor, units)
		},
		color_mask = proc(b: ^GL_Backend, r, g, b_col, a: bool) {
			webgl.ColorMask(r, g, b_col, a)
		},
		line_width = proc(b: ^GL_Backend, width: f32) {
			webgl.LineWidth(width)
		},
		sample_coverage = proc(b: ^GL_Backend, value: f32, invert: bool) {
			webgl.SampleCoverage(value, invert)
		},

		clear_color = proc(b: ^GL_Backend, r, g, b_col, a: f32) {
			webgl.ClearColor(r, g, b_col, a)
		},
		clear_depth = proc(b: ^GL_Backend, d: f32) {
			webgl.ClearDepth(d)
		},
		clear_stencil = proc(b: ^GL_Backend, s: i32) {
			webgl.ClearStencil(s)
		},
		clear = proc(b: ^GL_Backend, mask: u32) {
			webgl.Clear(mask)
		},
		clear_buffer_fv = proc(b: ^GL_Backend, buffer: GL_Enum, drawbuffer: i32, values: []f32) {
			if len(values) > 0 {
				webgl.ClearBufferfv(webgl.Enum(buffer), drawbuffer, values)
			}
		},
		clear_buffer_iv = proc(b: ^GL_Backend, buffer: GL_Enum, drawbuffer: i32, values: []i32) {
			if len(values) > 0 {
				webgl.ClearBufferiv(webgl.Enum(buffer), drawbuffer, values)
			}
		},
		clear_buffer_uiv = proc(b: ^GL_Backend, buffer: GL_Enum, drawbuffer: i32, values: []u32) {
			if len(values) > 0 {
				webgl.ClearBufferuiv(webgl.Enum(buffer), drawbuffer, values)
			}
		},
		clear_buffer_fi = proc(b: ^GL_Backend, buffer: GL_Enum, drawbuffer: i32, depth: f32, stencil: i32) {
			webgl.ClearBufferfi(webgl.Enum(buffer), drawbuffer, depth, stencil)
		},

		create_buffer = proc(b: ^GL_Backend) -> u32 {
			return u32(webgl.CreateBuffer())
		},
		delete_buffer = proc(b: ^GL_Backend, id: u32) {
			webgl.DeleteBuffer(webgl.Buffer(id))
		},
		bind_buffer = proc(b: ^GL_Backend, target: GL_Enum, id: u32) {
			webgl.BindBuffer(webgl.Enum(target), webgl.Buffer(id))
		},
		buffer_data = proc(b: ^GL_Backend, target: GL_Enum, size: int, data: rawptr, usage: GL_Enum) {
			webgl.BufferData(webgl.Enum(target), size, data, webgl.Enum(usage))
		},
		buffer_sub_data = proc(b: ^GL_Backend, target: GL_Enum, offset: uintptr, size: int, data: rawptr) {
			webgl.BufferSubData(webgl.Enum(target), offset, size, data)
		},
		copy_buffer_sub_data = proc(b: ^GL_Backend, read_target, write_target: GL_Enum, read_off, write_off, size: int) {
			webgl.CopyBufferSubData(webgl.Enum(read_target), webgl.Enum(write_target), read_off, write_off, size)
		},
		get_buffer_sub_data = proc(b: ^GL_Backend, target: GL_Enum, src_offset: int, dst: []byte) {
			if len(dst) > 0 {
				webgl.GetBufferSubData(webgl.Enum(target), src_offset, dst, 0, len(dst))
			}
		},
		bind_buffer_base = proc(b: ^GL_Backend, target: GL_Enum, index: u32, buffer: u32) {
			webgl.BindBufferBase(webgl.Enum(target), i32(index), webgl.Buffer(buffer))
		},
		bind_buffer_range = proc(b: ^GL_Backend, target: GL_Enum, index: u32, buffer: u32, offset, size: int) {
			webgl.BindBufferRange(webgl.Enum(target), i32(index), webgl.Buffer(buffer), offset, size)
		},

		create_texture = proc(b: ^GL_Backend) -> u32 {
			return u32(webgl.CreateTexture())
		},
		delete_texture = proc(b: ^GL_Backend, id: u32) {
			webgl.DeleteTexture(webgl.Texture(id))
		},
		active_texture = proc(b: ^GL_Backend, unit: i32) {
			webgl.ActiveTexture(webgl.Enum(u32(GL_TEXTURE0) + u32(unit)))
		},
		bind_texture = proc(b: ^GL_Backend, target: GL_Enum, id: u32) {
			webgl.BindTexture(webgl.Enum(target), webgl.Texture(id))
		},
		tex_parameter_i = proc(b: ^GL_Backend, target, pname: GL_Enum, param: i32) {
			webgl.TexParameteri(webgl.Enum(target), webgl.Enum(pname), param)
		},
		tex_parameter_f = proc(b: ^GL_Backend, target, pname: GL_Enum, param: f32) {
			webgl.TexParameterf(webgl.Enum(target), webgl.Enum(pname), param)
		},
		pixel_store_i = proc(b: ^GL_Backend, pname: GL_Enum, param: i32) {
			webgl.PixelStorei(webgl.Enum(pname), param)
		},
		tex_storage_2d = proc(b: ^GL_Backend, target: GL_Enum, levels: i32, internal_fmt, fmt, pixel_type: GL_Enum, w, h: i32) {
			webgl.TexStorage2D(webgl.Enum(target), levels, webgl.Enum(internal_fmt), w, h)
		},
		tex_storage_3d = proc(b: ^GL_Backend, target: GL_Enum, levels: i32, internal_fmt, fmt, pixel_type: GL_Enum, w, h, d: i32) {
			webgl.TexStorage3D(webgl.Enum(target), levels, webgl.Enum(internal_fmt), w, h, d)
		},
		tex_image_2d = proc(b: ^GL_Backend, target: GL_Enum, level: i32, internal_fmt: GL_Enum, w, h: i32, fmt, pixel_type: GL_Enum, size: int, data: rawptr) {
			webgl.TexImage2D(webgl.Enum(target), level, webgl.Enum(internal_fmt), w, h, 0, webgl.Enum(fmt), webgl.Enum(pixel_type), size, data)
		},
		tex_sub_image_2d = proc(b: ^GL_Backend, target: GL_Enum, level, x, y, w, h: i32, fmt, pixel_type: GL_Enum, size: int, data: rawptr) {
			webgl.TexSubImage2D(webgl.Enum(target), level, x, y, w, h, webgl.Enum(fmt), webgl.Enum(pixel_type), size, data)
		},
		tex_image_3d = proc(b: ^GL_Backend, target: GL_Enum, level: i32, internal_fmt: GL_Enum, w, h, d: i32, fmt, pixel_type: GL_Enum, size: int, data: rawptr) {
			webgl.TexImage3D(webgl.Enum(target), level, webgl.Enum(internal_fmt), w, h, d, 0, webgl.Enum(fmt), webgl.Enum(pixel_type), size, data)
		},
		tex_sub_image_3d = proc(b: ^GL_Backend, target: GL_Enum, level, x, y, z, w, h, d: i32, fmt, pixel_type: GL_Enum, size: int, data: rawptr) {
			webgl.TexSubImage3D(webgl.Enum(target), level, x, y, z, w, h, d, webgl.Enum(fmt), webgl.Enum(pixel_type), size, data)
		},
		tex_sub_image_2d_pbo = proc(b: ^GL_Backend, target: GL_Enum, level, x, y, w, h: i32, fmt, pixel_type: GL_Enum, pbo_id: u32, byte_offset: uintptr) {
			if pbo_id == 0 {
				return
			}
			webgl.BindBuffer(webgl.PIXEL_UNPACK_BUFFER, webgl.Buffer(pbo_id))
			webgl.TexSubImage2D(webgl.Enum(target), level, x, y, w, h, webgl.Enum(fmt), webgl.Enum(pixel_type), 0, rawptr(byte_offset))
			webgl.BindBuffer(webgl.PIXEL_UNPACK_BUFFER, 0)
		},
		tex_sub_image_3d_pbo = proc(b: ^GL_Backend, target: GL_Enum, level, x, y, z, w, h, d: i32, fmt, pixel_type: GL_Enum, pbo_id: u32, byte_offset: uintptr) {
			if pbo_id == 0 {
				return
			}
			webgl.BindBuffer(webgl.PIXEL_UNPACK_BUFFER, webgl.Buffer(pbo_id))
			webgl.TexSubImage3D(webgl.Enum(target), level, x, y, z, w, h, d, webgl.Enum(fmt), webgl.Enum(pixel_type), 0, rawptr(byte_offset))
			webgl.BindBuffer(webgl.PIXEL_UNPACK_BUFFER, 0)
		},
		copy_tex_sub_image_2d = proc(b: ^GL_Backend, target: GL_Enum, level, xoffset, yoffset, x, y, w, h: i32) {
			webgl.CopyTexSubImage2D(webgl.Enum(target), level, xoffset, yoffset, x, y, w, h)
		},
		copy_tex_sub_image_3d = proc(b: ^GL_Backend, target: GL_Enum, level, xoffset, yoffset, zoffset, x, y, w, h: i32) {
			webgl.CopyTexSubImage3D(webgl.Enum(target), level, xoffset, yoffset, zoffset, x, y, w, h)
		},
		compressed_tex_image_2d = proc(b: ^GL_Backend, target: GL_Enum, level: i32, internal_fmt: GL_Enum, w, h: i32, size: int, data: rawptr) {
			webgl.CompressedTexImage2D(webgl.Enum(target), level, webgl.Enum(internal_fmt), w, h, 0, size, data)
		},
		compressed_tex_sub_image_2d = proc(b: ^GL_Backend, target: GL_Enum, level, x, y, w, h: i32, fmt: GL_Enum, size: int, data: rawptr) {
			webgl.CompressedTexSubImage2D(webgl.Enum(target), level, x, y, w, h, webgl.Enum(fmt), size, data)
		},
		compressed_tex_image_3d = proc(b: ^GL_Backend, target: GL_Enum, level: i32, internal_fmt: GL_Enum, w, h, d: i32, size: int, data: rawptr) {
			webgl.CompressedTexImage3D(webgl.Enum(target), level, webgl.Enum(internal_fmt), w, h, d, 0, size, data)
		},
		compressed_tex_sub_image_3d = proc(b: ^GL_Backend, target: GL_Enum, level, x, y, z, w, h, d: i32, fmt: GL_Enum, size: int, data: rawptr) {
			if x == 0 && y == 0 && z == 0 {
				webgl.CompressedTexImage3D(webgl.Enum(target), level, webgl.Enum(fmt), w, h, d, 0, size, data)
			}
		},
		compressed_tex_sub_image_2d_pbo = proc(b: ^GL_Backend, target: GL_Enum, level, x, y, w, h: i32, fmt: GL_Enum, size: int, pbo_id: u32, byte_offset: uintptr) {
			if pbo_id == 0 {
				return
			}
			webgl.BindBuffer(webgl.PIXEL_UNPACK_BUFFER, webgl.Buffer(pbo_id))
			webgl.CompressedTexSubImage2D(webgl.Enum(target), level, x, y, w, h, webgl.Enum(fmt), size, rawptr(byte_offset))
			webgl.BindBuffer(webgl.PIXEL_UNPACK_BUFFER, 0)
		},
		compressed_tex_sub_image_3d_pbo = proc(b: ^GL_Backend, target: GL_Enum, level, x, y, z, w, h, d: i32, fmt: GL_Enum, size: int, pbo_id: u32, byte_offset: uintptr) {
			if pbo_id == 0 {
				return
			}
			if x == 0 && y == 0 && z == 0 {
				webgl.BindBuffer(webgl.PIXEL_UNPACK_BUFFER, webgl.Buffer(pbo_id))
				webgl.CompressedTexImage3D(webgl.Enum(target), level, webgl.Enum(fmt), w, h, d, 0, size, rawptr(byte_offset))
				webgl.BindBuffer(webgl.PIXEL_UNPACK_BUFFER, 0)
			}
		},
		generate_mipmap = proc(b: ^GL_Backend, target: GL_Enum) {
			webgl.GenerateMipmap(webgl.Enum(target))
		},

		create_sampler = proc(b: ^GL_Backend) -> u32 {
			return u32(webgl.CreateSampler())
		},
		delete_sampler = proc(b: ^GL_Backend, id: u32) {
			webgl.DeleteSampler(webgl.Sampler(id))
		},
		bind_sampler = proc(b: ^GL_Backend, unit: i32, id: u32) {
			webgl.BindSampler(webgl.Enum(unit), webgl.Sampler(id))
		},
		sampler_parameter_i = proc(b: ^GL_Backend, id: u32, pname: GL_Enum, param: i32) {
			webgl.SamplerParameteri(webgl.Sampler(id), webgl.Enum(pname), param)
		},
		sampler_parameter_f = proc(b: ^GL_Backend, id: u32, pname: GL_Enum, param: f32) {
			webgl.SamplerParameterf(webgl.Sampler(id), webgl.Enum(pname), param)
		},

		create_renderbuffer = proc(b: ^GL_Backend) -> u32 {
			return u32(webgl.CreateRenderbuffer())
		},
		delete_renderbuffer = proc(b: ^GL_Backend, id: u32) {
			webgl.DeleteRenderbuffer(webgl.Renderbuffer(id))
		},
		bind_renderbuffer = proc(b: ^GL_Backend, id: u32) {
			webgl.BindRenderbuffer(webgl.RENDERBUFFER, webgl.Renderbuffer(id))
		},
		renderbuffer_storage = proc(b: ^GL_Backend, internal_fmt: GL_Enum, w, h: i32) {
			webgl.RenderbufferStorage(webgl.RENDERBUFFER, webgl.Enum(internal_fmt), w, h)
		},
		renderbuffer_storage_multisample = proc(b: ^GL_Backend, samples: i32, internal_fmt: GL_Enum, w, h: i32) {
			webgl.RenderbufferStorageMultisample(webgl.RENDERBUFFER, samples, webgl.Enum(internal_fmt), w, h)
		},

		create_framebuffer = proc(b: ^GL_Backend) -> u32 {
			return u32(webgl.CreateFramebuffer())
		},
		delete_framebuffer = proc(b: ^GL_Backend, id: u32) {
			webgl.DeleteFramebuffer(webgl.Framebuffer(id))
		},
		bind_framebuffer = proc(b: ^GL_Backend, target: GL_Enum, id: u32) {
			webgl.BindFramebuffer(webgl.Enum(target), webgl.Framebuffer(id))
		},
		framebuffer_texture_2d = proc(b: ^GL_Backend, target, attachment, tex_target: GL_Enum, tex: u32, level: i32) {
			webgl.FramebufferTexture2D(webgl.Enum(target), webgl.Enum(attachment), webgl.Enum(tex_target), webgl.Texture(tex), level)
		},
		framebuffer_texture_layer = proc(b: ^GL_Backend, target, attachment: GL_Enum, tex: u32, level, layer: i32) {
			webgl.FramebufferTextureLayer(webgl.Enum(target), webgl.Enum(attachment), webgl.Texture(tex), level, layer)
		},
		framebuffer_renderbuffer = proc(b: ^GL_Backend, target, attachment: GL_Enum, rb: u32) {
			webgl.FramebufferRenderbuffer(webgl.Enum(target), webgl.Enum(attachment), webgl.RENDERBUFFER, webgl.Renderbuffer(rb))
		},
		check_framebuffer_status = proc(b: ^GL_Backend, target: GL_Enum) -> GL_Enum {
			return GL_Enum(webgl.CheckFramebufferStatus(webgl.Enum(target)))
		},
		draw_buffers = proc(b: ^GL_Backend, buffers: []GL_Enum, is_default_fb: bool) {
			if is_default_fb {
				back := [1]webgl.Enum{webgl.BACK}
				webgl.DrawBuffers(back[:])
				return
			}
			tmp: [MAX_COLOR_ATTACHMENTS]webgl.Enum
			n := min(len(buffers), MAX_COLOR_ATTACHMENTS)
			for i in 0 ..< n {
				tmp[i] = webgl.Enum(buffers[i])
			}
			webgl.DrawBuffers(tmp[:n])
		},
		read_buffer = proc(b: ^GL_Backend, src: GL_Enum) {
			webgl.ReadBuffer(webgl.Enum(src))
		},
		blit_framebuffer = proc(b: ^GL_Backend, sx0, sy0, sx1, sy1, dx0, dy0, dx1, dy1: i32, mask: u32, filter: GL_Enum) {
			webgl.BlitFramebuffer(sx0, sy0, sx1, sy1, dx0, dy0, dx1, dy1, mask, webgl.Enum(filter))
		},
		invalidate_framebuffer = proc(b: ^GL_Backend, target: GL_Enum, attachments: []GL_Enum) {
			if len(attachments) == 0 {
				return
			}
			tmp: [MAX_COLOR_ATTACHMENTS + 2]webgl.Enum
			n := min(len(attachments), len(tmp))
			for i in 0 ..< n {
				tmp[i] = webgl.Enum(attachments[i])
			}
			webgl.InvalidateFramebuffer(webgl.Enum(target), tmp[:n])
		},
		read_pixels = proc(b: ^GL_Backend, x, y, w, h: i32, fmt, pixel_type: GL_Enum, dst: []byte) {
			if len(dst) > 0 {
				webgl.ReadnPixels(x, y, w, h, webgl.Enum(fmt), webgl.Enum(pixel_type), len(dst), raw_data(dst))
			}
		},
		read_pixels_pbo = proc(b: ^GL_Backend, pbo_id: u32, x, y, w, h: i32, fmt, pixel_type: GL_Enum) -> bool {
			if pbo_id == 0 {
				return false
			}
			webgl.BindBuffer(webgl.PIXEL_PACK_BUFFER, webgl.Buffer(pbo_id))
			webgl.ReadnPixels(x, y, w, h, webgl.Enum(fmt), webgl.Enum(pixel_type), 0, nil)
			webgl.BindBuffer(webgl.PIXEL_PACK_BUFFER, 0)
			return true
		},

		fence_sync = proc(b: ^GL_Backend) -> Sync_Id {
			s := webgl.FenceSync(webgl.Enum(GL_SYNC_GPU_COMMANDS_COMPLETE), 0)
			webgl.Flush()
			return Sync_Id(u32(s))
		},
		client_wait_sync = proc(b: ^GL_Backend, id: Sync_Id, timeout_ns: u64) -> bool {
			if id == 0 {
				return true
			}
			sync := webgl.Sync(u32(id))
			webgl.ClientWaitSync(sync, 0, 0)
			status := _wgl2_get_sync_parameter(sync, webgl.SYNC_STATUS)
			return status == webgl.SIGNALED
		},
		delete_sync = proc(b: ^GL_Backend, id: Sync_Id) {
			if id != 0 {
				webgl.DeleteSync(webgl.Sync(u32(id)))
			}
		},

		create_query = proc(b: ^GL_Backend) -> u32 {
			return u32(webgl.CreateQuery())
		},
		delete_query = proc(b: ^GL_Backend, id: u32) {
			if id != 0 {
				webgl.DeleteQuery(webgl.Query(id))
			}
		},
		begin_query = proc(b: ^GL_Backend, target: GL_Enum, id: u32) {
			webgl.BeginQuery(webgl.Enum(target), webgl.Query(id))
		},
		end_query = proc(b: ^GL_Backend, target: GL_Enum) {
			webgl.EndQuery(webgl.Enum(target))
		},
		get_query_result_available = proc(b: ^GL_Backend, id: u32) -> bool {
			return _wgl2_get_query_parameter(webgl.Query(id), webgl.Enum(GL_QUERY_RESULT_AVAILABLE)) != 0
		},
		get_query_result = proc(b: ^GL_Backend, id: u32) -> u32 {
			return _wgl2_get_query_parameter(webgl.Query(id), webgl.Enum(GL_QUERY_RESULT))
		},
		get_query_result_u64 = proc(b: ^GL_Backend, id: u32) -> u64 {
			return u64(_wgl2_get_query_parameter(webgl.Query(id), webgl.Enum(GL_QUERY_RESULT)))
		},
		is_timer_disjoint = proc(b: ^GL_Backend) -> bool {
			s := cast(^WebGL2_State)b.data
			if s == nil || !s.has_timer_ext {
				return false
			}
			return webgl.GetParameter(webgl.Enum(GL_GPU_DISJOINT_EXT)) != 0
		},

		create_vao = proc(b: ^GL_Backend) -> u32 {
			return u32(webgl.CreateVertexArray())
		},
		delete_vao = proc(b: ^GL_Backend, id: u32) {
			webgl.DeleteVertexArray(webgl.VertexArrayObject(id))
		},
		bind_vao = proc(b: ^GL_Backend, id: u32) {
			webgl.BindVertexArray(webgl.VertexArrayObject(id))
		},
		enable_vertex_attrib = proc(b: ^GL_Backend, loc: u32) {
			webgl.EnableVertexAttribArray(i32(loc))
		},
		disable_vertex_attrib = proc(b: ^GL_Backend, loc: u32) {
			webgl.DisableVertexAttribArray(i32(loc))
		},
		vertex_attrib_pointer = proc(b: ^GL_Backend, loc: u32, size: i32, typ: GL_Enum, norm: bool, stride: i32, offset: uintptr) {
			webgl.VertexAttribPointer(i32(loc), int(size), webgl.Enum(typ), norm, int(stride), offset)
		},
		vertex_attrib_i_pointer = proc(b: ^GL_Backend, loc: u32, size: i32, typ: GL_Enum, stride: i32, offset: uintptr) {
			webgl.VertexAttribIPointer(i32(loc), int(size), webgl.Enum(typ), int(stride), offset)
		},
		vertex_attrib_divisor = proc(b: ^GL_Backend, loc: u32, divisor: u32) {
			webgl.VertexAttribDivisor(loc, divisor)
		},
		vertex_attrib_4f = proc(b: ^GL_Backend, loc: u32, x, y, z, w: f32) {
			webgl.VertexAttrib4f(i32(loc), x, y, z, w)
		},

		create_shader = proc(b: ^GL_Backend, kind: GL_Enum) -> u32 {
			return u32(webgl.CreateShader(webgl.Enum(kind)))
		},
		delete_shader = proc(b: ^GL_Backend, id: u32) {
			webgl.DeleteShader(webgl.Shader(id))
		},
		shader_source = proc(b: ^GL_Backend, id: u32, src: string) {
			srcs := [1]string{src}
			webgl.ShaderSource(webgl.Shader(id), srcs[:])
		},
		compile_shader = proc(b: ^GL_Backend, id: u32) -> (bool, string) {
			s := cast(^WebGL2_State)b.data
			sh := webgl.Shader(id)
			webgl.CompileShader(sh)
			if webgl.GetShaderiv(sh, webgl.COMPILE_STATUS) == 0 {
				msg := webgl.GetShaderInfoLog(sh, s.log_buf[:])
				return false, strings.trim_right_null(msg)
			}
			return true, ""
		},
		create_program = proc(b: ^GL_Backend) -> u32 {
			return u32(webgl.CreateProgram())
		},
		delete_program = proc(b: ^GL_Backend, id: u32) {
			webgl.DeleteProgram(webgl.Program(id))
		},
		attach_shader = proc(b: ^GL_Backend, prog, shader: u32) {
			webgl.AttachShader(webgl.Program(prog), webgl.Shader(shader))
		},
		detach_shader = proc(b: ^GL_Backend, prog, shader: u32) {
			webgl.DetachShader(webgl.Program(prog), webgl.Shader(shader))
		},
		bind_attrib_location = proc(b: ^GL_Backend, prog: u32, index: u32, name: string) {
			webgl.BindAttribLocation(webgl.Program(prog), i32(index), name)
		},
		transform_feedback_varyings = proc(b: ^GL_Backend, prog: u32, varyings: []string, mode: GL_Enum) {
			webgl.TransformFeedbackVaryings(webgl.Program(prog), varyings, webgl.Enum(mode))
		},
		link_program = proc(b: ^GL_Backend, prog: u32) -> (bool, string) {
			s := cast(^WebGL2_State)b.data
			p := webgl.Program(prog)
			webgl.LinkProgram(p)
			if webgl.GetProgramParameter(p, webgl.LINK_STATUS) == 0 {
				msg := webgl.GetProgramInfoLog(p, s.log_buf[:])
				return false, strings.trim_right_null(msg)
			}
			return true, ""
		},
		use_program = proc(b: ^GL_Backend, prog: u32) {
			webgl.UseProgram(webgl.Program(prog))
		},
		get_attrib_location = proc(b: ^GL_Backend, prog: u32, name: string) -> i32 {
			return webgl.GetAttribLocation(webgl.Program(prog), name)
		},
		get_uniform_location = proc(b: ^GL_Backend, prog: u32, name: string) -> i32 {
			return webgl.GetUniformLocation(webgl.Program(prog), name)
		},
		get_uniform_block_index = proc(b: ^GL_Backend, prog: u32, name: string) -> i32 {
			idx := webgl.GetUniformBlockIndex(webgl.Program(prog), name)
			if u32(idx) == 0xFFFFFFFF {
				return -1
			}
			return idx
		},
		uniform_block_binding = proc(b: ^GL_Backend, prog: u32, block_index, binding: u32) {
			webgl.UniformBlockBinding(webgl.Program(prog), i32(block_index), i32(binding))
		},
		get_program_active_uniform_count = proc(b: ^GL_Backend, prog: u32) -> i32 {
			if prog == 0 {
				return 0
			}
			return webgl.GetProgramParameter(webgl.Program(prog), webgl.ACTIVE_UNIFORMS)
		},
		get_active_uniform = proc(b: ^GL_Backend, prog: u32, index: u32, name_buf: []byte) -> (name: string, gl_type: GL_Enum, size: i32, ok: bool) {
			if prog == 0 || len(name_buf) == 0 {
				return "", 0, 0, false
			}
			info := webgl.GetActiveUniformBuf(webgl.Program(prog), index, name_buf)
			if len(info.name) == 0 {
				return "", 0, 0, false
			}
			return info.name, GL_Enum(info.type), i32(info.size), true
		},
		get_active_ubo_size = proc(b: ^GL_Backend, prog: u32, block_index: u32) -> i32 {
			if prog == 0 {
				return 0
			}
			sz: i32
			webgl.GetActiveUniformBlockParameter(webgl.Program(prog), i32(block_index), webgl.Enum(GL_UNIFORM_BLOCK_DATA_SIZE), &sz)
			return sz
		},
		get_active_ubo_members = proc(b: ^GL_Backend, prog: u32, block_index: u32, allocator: runtime.Allocator) -> ([]Active_UBO_Member, bool) {
			if prog == 0 {
				return nil, false
			}
			count: i32
			webgl.GetActiveUniformBlockParameter(webgl.Program(prog), i32(block_index), webgl.Enum(GL_UNIFORM_BLOCK_ACTIVE_UNIFORMS), &count)
			if count <= 0 {
				return nil, true
			}
			raw_indices := make([]i32, count, allocator)
			defer delete(raw_indices, allocator)
			webgl.GetActiveUniformBlockParameter(webgl.Program(prog), i32(block_index), webgl.Enum(GL_UNIFORM_BLOCK_ACTIVE_UNIFORM_INDICES), raw_data(raw_indices))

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

			webgl.GetActiveUniforms(webgl.Program(prog), indices, webgl.Enum(GL_UNIFORM_OFFSET), raw_data(offsets))
			webgl.GetActiveUniforms(webgl.Program(prog), indices, webgl.Enum(GL_UNIFORM_TYPE), raw_data(types))
			webgl.GetActiveUniforms(webgl.Program(prog), indices, webgl.Enum(GL_UNIFORM_SIZE), raw_data(sizes))
			webgl.GetActiveUniforms(webgl.Program(prog), indices, webgl.Enum(GL_UNIFORM_ARRAY_STRIDE), raw_data(array_strides))
			webgl.GetActiveUniforms(webgl.Program(prog), indices, webgl.Enum(GL_UNIFORM_MATRIX_STRIDE), raw_data(matrix_strides))

			out := make([]Active_UBO_Member, count, allocator)
			name_buf: [512]byte
			for i in 0 ..< int(count) {
				info := webgl.GetActiveUniformBuf(webgl.Program(prog), indices[i], name_buf[:])
				out[i] = Active_UBO_Member{
					name          = strings.clone(info.name, allocator),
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
			webgl.Uniform1f(loc, v0)
		},
		uniform_2f = proc(b: ^GL_Backend, loc: i32, v0, v1: f32) {
			webgl.Uniform2f(loc, v0, v1)
		},
		uniform_3f = proc(b: ^GL_Backend, loc: i32, v0, v1, v2: f32) {
			webgl.Uniform3f(loc, v0, v1, v2)
		},
		uniform_4f = proc(b: ^GL_Backend, loc: i32, v0, v1, v2, v3: f32) {
			webgl.Uniform4f(loc, v0, v1, v2, v3)
		},
		uniform_1i = proc(b: ^GL_Backend, loc: i32, v0: i32) {
			webgl.Uniform1i(loc, v0)
		},
		uniform_2i = proc(b: ^GL_Backend, loc: i32, v0, v1: i32) {
			webgl.Uniform2i(loc, v0, v1)
		},
		uniform_3i = proc(b: ^GL_Backend, loc: i32, v0, v1, v2: i32) {
			webgl.Uniform3i(loc, v0, v1, v2)
		},
		uniform_4i = proc(b: ^GL_Backend, loc: i32, v0, v1, v2, v3: i32) {
			webgl.Uniform4i(loc, v0, v1, v2, v3)
		},
		uniform_1ui = proc(b: ^GL_Backend, loc: i32, v0: u32) {
			webgl.Uniform1ui(loc, v0)
		},
		uniform_2ui = proc(b: ^GL_Backend, loc: i32, v0, v1: u32) {
			webgl.Uniform2ui(loc, v0, v1)
		},
		uniform_3ui = proc(b: ^GL_Backend, loc: i32, v0, v1, v2: u32) {
			webgl.Uniform3ui(loc, v0, v1, v2)
		},
		uniform_4ui = proc(b: ^GL_Backend, loc: i32, v0, v1, v2, v3: u32) {
			webgl.Uniform4ui(loc, v0, v1, v2, v3)
		},
		uniform_1fv = proc(b: ^GL_Backend, loc: i32, v: []f32) {
			if len(v) > 0 {
				webgl.Uniform1fv(loc, v)
			}
		},
		uniform_2fv = proc(b: ^GL_Backend, loc: i32, v: [][2]f32) {
			if len(v) > 0 {
				webgl.Uniform2fv(loc, v)
			}
		},
		uniform_3fv = proc(b: ^GL_Backend, loc: i32, v: [][3]f32) {
			if len(v) > 0 {
				webgl.Uniform3fv(loc, v)
			}
		},
		uniform_4fv = proc(b: ^GL_Backend, loc: i32, v: [][4]f32) {
			if len(v) > 0 {
				webgl.Uniform4fv(loc, v)
			}
		},
		uniform_1iv = proc(b: ^GL_Backend, loc: i32, v: []i32) {
			if len(v) > 0 {
				webgl.Uniform1iv(loc, v)
			}
		},
		uniform_2iv = proc(b: ^GL_Backend, loc: i32, v: [][2]i32) {
			if len(v) > 0 {
				webgl.Uniform2iv(loc, v)
			}
		},
		uniform_3iv = proc(b: ^GL_Backend, loc: i32, v: [][3]i32) {
			if len(v) > 0 {
				webgl.Uniform3iv(loc, v)
			}
		},
		uniform_4iv = proc(b: ^GL_Backend, loc: i32, v: [][4]i32) {
			if len(v) > 0 {
				webgl.Uniform4iv(loc, v)
			}
		},
		uniform_1uiv = proc(b: ^GL_Backend, loc: i32, v: []u32) {
			for val, i in v {
				webgl.Uniform1ui(loc + i32(i), val)
			}
		},
		uniform_2uiv = proc(b: ^GL_Backend, loc: i32, v: [][2]u32) {
			for val, i in v {
				webgl.Uniform2ui(loc + i32(i), val[0], val[1])
			}
		},
		uniform_3uiv = proc(b: ^GL_Backend, loc: i32, v: [][3]u32) {
			for val, i in v {
				webgl.Uniform3ui(loc + i32(i), val[0], val[1], val[2])
			}
		},
		uniform_4uiv = proc(b: ^GL_Backend, loc: i32, v: [][4]u32) {
			for val, i in v {
				webgl.Uniform4ui(loc + i32(i), val[0], val[1], val[2], val[3])
			}
		},
		uniform_mat2 = proc(b: ^GL_Backend, loc: i32, m: matrix[2, 2]f32) {
			webgl.UniformMatrix2fv(loc, m)
		},
		uniform_mat3 = proc(b: ^GL_Backend, loc: i32, m: matrix[3, 3]f32) {
			webgl.UniformMatrix3fv(loc, m)
		},
		uniform_mat4 = proc(b: ^GL_Backend, loc: i32, m: matrix[4, 4]f32) {
			webgl.UniformMatrix4fv(loc, m)
		},
		uniform_mat2x3 = proc(b: ^GL_Backend, loc: i32, m: matrix[2, 3]f32) {
			webgl.UniformMatrix3x2fv(loc, m)
		},
		uniform_mat3x2 = proc(b: ^GL_Backend, loc: i32, m: matrix[3, 2]f32) {
			webgl.UniformMatrix2x3fv(loc, m)
		},
		uniform_mat2x4 = proc(b: ^GL_Backend, loc: i32, m: matrix[2, 4]f32) {
			webgl.UniformMatrix4x2fv(loc, m)
		},
		uniform_mat4x2 = proc(b: ^GL_Backend, loc: i32, m: matrix[4, 2]f32) {
			webgl.UniformMatrix2x4fv(loc, m)
		},
		uniform_mat3x4 = proc(b: ^GL_Backend, loc: i32, m: matrix[3, 4]f32) {
			webgl.UniformMatrix4x3fv(loc, m)
		},
		uniform_mat4x3 = proc(b: ^GL_Backend, loc: i32, m: matrix[4, 3]f32) {
			webgl.UniformMatrix3x4fv(loc, m)
		},
		uniform_mat2v = proc(b: ^GL_Backend, loc: i32, m: []matrix[2, 2]f32) {
			for mat, i in m {
				webgl.UniformMatrix2fv(loc + i32(i), mat)
			}
		},
		uniform_mat3v = proc(b: ^GL_Backend, loc: i32, m: []matrix[3, 3]f32) {
			for mat, i in m {
				webgl.UniformMatrix3fv(loc + i32(i), mat)
			}
		},
		uniform_mat4v = proc(b: ^GL_Backend, loc: i32, m: []matrix[4, 4]f32) {
			for mat, i in m {
				webgl.UniformMatrix4fv(loc + i32(i), mat)
			}
		},

		begin_transform_feedback = proc(b: ^GL_Backend, mode: GL_Enum) {
			webgl.BeginTransformFeedback(webgl.Enum(mode))
		},
		end_transform_feedback = proc(b: ^GL_Backend) {
			webgl.EndTransformFeedback()
		},

		draw_arrays = proc(b: ^GL_Backend, mode: GL_Enum, first, count: i32) {
			webgl.DrawArrays(webgl.Enum(mode), int(first), int(count))
		},
		draw_elements = proc(b: ^GL_Backend, mode: GL_Enum, count: i32, index_type: GL_Enum, offset: uintptr) {
			webgl.DrawElements(webgl.Enum(mode), int(count), webgl.Enum(index_type), rawptr(offset))
		},
		draw_arrays_instanced = proc(b: ^GL_Backend, mode: GL_Enum, first, count, instances: i32) {
			webgl.DrawArraysInstanced(webgl.Enum(mode), int(first), int(count), int(instances))
		},
		draw_elements_instanced = proc(b: ^GL_Backend, mode: GL_Enum, count: i32, index_type: GL_Enum, offset: uintptr, instances: i32) {
			webgl.DrawElementsInstanced(webgl.Enum(mode), int(count), webgl.Enum(index_type), int(offset), int(instances))
		},
		finish = proc(b: ^GL_Backend) {
			webgl.Finish()
		},
		flush = proc(b: ^GL_Backend) {
			webgl.Flush()
		},
		push_debug_group = proc(b: ^GL_Backend, label: string) {},
		pop_debug_group = proc(b: ^GL_Backend) {},
		object_label = proc(b: ^GL_Backend, identifier: GL_Enum, id: u32, label: string) {},
		enable_debug_output = proc(b: ^GL_Backend, ctx: ^Context, enable: bool) -> bool {
			return false
		},
	}

	return b, true
}
