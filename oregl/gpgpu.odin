package oregl

import "core:slice"
import "core:strings"

GPGPU_FULLSCREEN_VERT :: `#version 300 es
out vec2 v_uv;
void main() {
	vec2 pos = vec2((gl_VertexID == 1) ? 3.0 : -1.0, (gl_VertexID == 2) ? 3.0 : -1.0);
	v_uv = pos * 0.5 + 0.5;
	gl_Position = vec4(pos, 0.0, 1.0);
}
`

GPGPU_DUMMY_FRAG :: `#version 300 es
precision highp float;
out vec4 o_discard;
void main() {
	o_discard = vec4(0.0);
}
`

GPGPU_REDUCE_SUM_FRAG :: `#version 300 es
precision highp float;
uniform sampler2D u_src;
uniform ivec2 u_src_size;
out vec4 o_out;
void main() {
	ivec2 base = ivec2(gl_FragCoord.xy) * 2;
	vec4 acc = vec4(0.0);
	for (int dy = 0; dy < 2; dy++) {
		for (int dx = 0; dx < 2; dx++) {
			ivec2 p = base + ivec2(dx, dy);
			if (p.x < u_src_size.x && p.y < u_src_size.y) {
				acc += texelFetch(u_src, p, 0);
			}
		}
	}
	o_out = acc;
}
`

GPGPU_REDUCE_MAX_FRAG :: `#version 300 es
precision highp float;
uniform sampler2D u_src;
uniform ivec2 u_src_size;
out vec4 o_out;
void main() {
	ivec2 base = ivec2(gl_FragCoord.xy) * 2;
	vec4 best = texelFetch(u_src, min(base, u_src_size - ivec2(1)), 0);
	for (int dy = 0; dy < 2; dy++) {
		for (int dx = 0; dx < 2; dx++) {
			ivec2 p = base + ivec2(dx, dy);
			if (p.x < u_src_size.x && p.y < u_src_size.y) {
				best = max(best, texelFetch(u_src, p, 0));
			}
		}
	}
	o_out = best;
}
`

GPGPU_REDUCE_MIN_FRAG :: `#version 300 es
precision highp float;
uniform sampler2D u_src;
uniform ivec2 u_src_size;
out vec4 o_out;
void main() {
	ivec2 base = ivec2(gl_FragCoord.xy) * 2;
	vec4 best = texelFetch(u_src, min(base, u_src_size - ivec2(1)), 0);
	for (int dy = 0; dy < 2; dy++) {
		for (int dx = 0; dx < 2; dx++) {
			ivec2 p = base + ivec2(dx, dy);
			if (p.x < u_src_size.x && p.y < u_src_size.y) {
				best = min(best, texelFetch(u_src, p, 0));
			}
		}
	}
	o_out = best;
}
`

Ping_Pong_Desc :: struct {
	width:       i32,
	height:      i32,
	color_count: int,
	format:      Texture_Format,
	formats:     []Texture_Format,
	filter:      Filter_Mode,
	wrap:        Wrap_Mode,
	label:       string,
}

Ping_Pong :: struct {
	fbos:        [2]Framebuffer_Handle,
	current:     int,
	width:       i32,
	height:      i32,
	color_count: int,
	formats:     [MAX_COLOR_ATTACHMENTS]Texture_Format,
}

Compute_Pass_Desc :: struct {
	frag:     string,
	defines:  []Shader_Define,
	uniforms: []Uniform_Binding,
	ubos:     []UBO_Binding,
	blend:    Maybe(Blend_State),
	profile:  Maybe(bool),
	label:    string,
}

Compute_Pass :: struct {
	cmd: Command_Handle,
}

Reduction_Op :: enum {
	Sum,
	Min,
	Max,
	Avg,
}

Reduction_Pyramid :: struct {
	op:     Reduction_Op,
	width:  i32,
	height: i32,
	format: Texture_Format,
	pass:   Compute_Pass,
	levels: [dynamic]Framebuffer_Handle,
}

TF_Ping_Pong_Desc :: struct {
	vert:                  string,
	varyings:              []string,
	attributes:            []Attribute_Desc,
	element_count:         i32,
	element_stride:        int,
	initial_data:          []byte,
	mode:                  Transform_Feedback_Mode,
	separate_strides:      []int,
	separate_initial_data: [][]byte,
	label:                 string,
}

TF_Ping_Pong :: struct {
	buffers:          [2]Buffer_Handle,
	separate_buffers: [2][MAX_TF_BUFFERS]Buffer_Handle,
	buffer_count:     int,
	vaos:             [2]VAO_Handle,
	program_idx:      int,
	has_program:      bool,
	current:          int,
	element_count:    i32,
	element_stride:   int,
	mode:             Transform_Feedback_Mode,
	vert_src:         string,
	attributes:       []Attribute_Desc,
	label:            string,
}

Ping_Pong_3D_Desc :: struct {
	width:  i32,
	height: i32,
	depth:  i32,
	target: Maybe(Texture_Target),
	format: Texture_Format,
	filter: Filter_Mode,
	wrap:   Wrap_Mode,
	label:  string,
}

Ping_Pong_3D :: struct {
	textures:   [2]Texture_Handle,
	layer_fbos: [2][dynamic]Framebuffer_Handle,
	current:    int,
	width:      i32,
	height:     i32,
	depth:      i32,
	target:     Texture_Target,
	format:     Texture_Format,
}

ASYNC_READBACK_SLOTS :: 2

Async_Readback :: struct {
	pbos:            [ASYNC_READBACK_SLOTS]Buffer_Handle,
	fences:          [ASYNC_READBACK_SLOTS]Sync_Id,
	head:            int,
	tail:            int,
	count:           int,
	width:           i32,
	height:          i32,
	format:          Texture_Format,
	byte_size:       int,
	pbo_byte_size:   int,
	transfer_format: GL_Enum,
	transfer_type:   GL_Enum,
	needs_repack:    bool,
	scratch:         []byte,
}

ping_pong_create :: proc(ctx: ^Context, desc: Ping_Pong_Desc) -> (Ping_Pong, bool) {
	if ctx.context_lost {
		set_error(ctx, "cannot create ping-pong while context is lost")
		return {}, false
	}
	if desc.width <= 0 || desc.height <= 0 {
		report_misuse(ctx, .GPGPU, "ping_pong_create width and height must be positive")
		return {}, false
	}
	if desc.color_count < 0 {
		report_misuse(ctx, .GPGPU, "ping_pong_create color_count cannot be negative")
		return {}, false
	}
	if desc.color_count > 0 && len(desc.formats) > 0 && desc.color_count != len(desc.formats) {
		report_misuse(ctx, .GPGPU, "ping_pong_create color_count conflicts with len(formats)")
		return {}, false
	}
	w := desc.width
	h := desc.height

	count := desc.color_count
	if len(desc.formats) > 0 {
		count = len(desc.formats)
	}
	if count == 0 {
		count = 1
	}
	max_color := min(MAX_COLOR_ATTACHMENTS, int(ctx.limits.max_color_attachments), int(ctx.limits.max_draw_buffers))
	if count > max_color {
		report_misuse(ctx, .GPGPU, "ping_pong_create color_count exceeds hardware limit")
		return {}, false
	}

	fmt := desc.format
	pp := Ping_Pong{
		width       = w,
		height      = h,
		color_count = count,
	}

	for i in 0 ..< count {
		if i < len(desc.formats) {
			pp.formats[i] = desc.formats[i]
		} else {
			pp.formats[i] = fmt
		}
	}

	fb_desc := Framebuffer_Desc{
		width         = w,
		height        = h,
		color_count   = count,
		color_format  = fmt,
		color_formats = desc.formats,
		color_filter  = desc.filter,
		color_wrap    = desc.wrap,
		depth         = false,
		stencil       = false,
		label         = desc.label,
	}

	fb0, ok0 := framebuffer_create(ctx, fb_desc)
	if !ok0 {
		return {}, false
	}
	fb1, ok1 := framebuffer_create(ctx, fb_desc)
	if !ok1 {
		framebuffer_destroy(ctx, fb0)
		return {}, false
	}

	pp.fbos = {fb0, fb1}
	pp.current = 0
	return pp, true
}

ping_pong_destroy :: proc(ctx: ^Context, pp: ^Ping_Pong) {
	if pp == nil {
		return
	}
	for i in 0 ..< 2 {
		if pp.fbos[i].id != 0 {
			framebuffer_destroy(ctx, pp.fbos[i])
			pp.fbos[i] = {}
		}
	}
	pp.current = 0
}

ping_pong_read_fbo :: proc(pp: ^Ping_Pong) -> Framebuffer_Handle {
	return pp.fbos[pp.current]
}

ping_pong_write_fbo :: proc(pp: ^Ping_Pong) -> Framebuffer_Handle {
	return pp.fbos[1 - pp.current]
}

ping_pong_read_texture :: proc(ctx: ^Context, pp: ^Ping_Pong, attachment: int = 0) -> Texture_Handle {
	if pp == nil || attachment < 0 || attachment >= pp.color_count {
		report_misuse(ctx, .GPGPU, "ping_pong_read_texture invalid ping-pong or attachment index out of range")
		return {}
	}
	return framebuffer_color_texture(ctx, pp.fbos[pp.current], attachment)
}

ping_pong_write_texture :: proc(ctx: ^Context, pp: ^Ping_Pong, attachment: int = 0) -> Texture_Handle {
	if pp == nil || attachment < 0 || attachment >= pp.color_count {
		report_misuse(ctx, .GPGPU, "ping_pong_write_texture invalid ping-pong or attachment index out of range")
		return {}
	}
	return framebuffer_color_texture(ctx, pp.fbos[1 - pp.current], attachment)
}

ping_pong_swap :: proc(pp: ^Ping_Pong) {
	pp.current = 1 - pp.current
}

ping_pong_upload :: proc(ctx: ^Context, pp: ^Ping_Pong, data: []byte, attachment: int = 0) -> bool {
	if pp == nil {
		report_misuse(ctx, .GPGPU, "ping_pong_upload called with nil Ping_Pong")
		return false
	}
	tex := ping_pong_read_texture(ctx, pp, attachment)
	if tex.id == 0 {
		return false
	}
	return texture_subimage(ctx, tex, data, 0, 0, pp.width, pp.height)
}

ping_pong_upload_slice :: proc(ctx: ^Context, pp: ^Ping_Pong, data: []$T, attachment: int = 0) -> bool {
	return ping_pong_upload(ctx, pp, slice.to_bytes(data), attachment)
}

ping_pong_clear :: proc(ctx: ^Context, pp: ^Ping_Pong, color: [4]f32) {
	if ctx.context_lost || pp == nil {
		return
	}
	for i in 0 ..< 2 {
		for att in 0 ..< pp.color_count {
			fmt := pp.formats[att]
			info := texture_format_info(fmt)
			if info.is_integer {
				if is_signed_int_texture_format(fmt) {
					clear_color_attachment_i32(ctx, pp.fbos[i], i32(att), [4]i32{i32(color[0]), i32(color[1]), i32(color[2]), i32(color[3])})
				} else {
					clear_color_attachment_u32(ctx, pp.fbos[i], i32(att), [4]u32{u32(max(color[0], 0)), u32(max(color[1], 0)), u32(max(color[2], 0)), u32(max(color[3], 0))})
				}
			} else {
				clear_color_attachment_f32(ctx, pp.fbos[i], i32(att), color)
			}
		}
	}
}

ping_pong_resize :: proc(ctx: ^Context, pp: ^Ping_Pong, width, height: i32) -> bool {
	if pp == nil {
		report_misuse(ctx, .GPGPU, "ping_pong_resize called with nil Ping_Pong")
		return false
	}
	if width <= 0 || height <= 0 {
		report_misuse(ctx, .GPGPU, "ping_pong_resize dimensions must be positive")
		return false
	}
	old_w := pp.width
	old_h := pp.height
	if !framebuffer_resize(ctx, pp.fbos[0], width, height) {
		return false
	}
	if !framebuffer_resize(ctx, pp.fbos[1], width, height) {
		_ = framebuffer_resize(ctx, pp.fbos[0], old_w, old_h)
		return false
	}
	pp.width = width
	pp.height = height
	return true
}

ping_pong_readback :: proc(ctx: ^Context, pp: ^Ping_Pong, dst: []byte, attachment: int = 0) -> bool {
	if pp == nil || attachment < 0 || attachment >= pp.color_count {
		report_misuse(ctx, .GPGPU, "ping_pong_readback invalid ping-pong or attachment index out of range")
		return false
	}
	return read_pixels(ctx, Read_Options{
		x           = 0,
		y           = 0,
		width       = pp.width,
		height      = pp.height,
		framebuffer = ping_pong_read_fbo(pp),
		attachment  = i32(attachment),
		format      = pp.formats[attachment],
	}, dst)
}

ping_pong_readback_slice :: proc(ctx: ^Context, pp: ^Ping_Pong, dst: []$T, attachment: int = 0) -> bool {
	return ping_pong_readback(ctx, pp, slice.to_bytes(dst), attachment)
}

ping_pong_readback_f32 :: proc(ctx: ^Context, pp: ^Ping_Pong, dst: []f32, attachment: int = 0) -> bool {
	if pp == nil || attachment < 0 || attachment >= pp.color_count {
		report_misuse(ctx, .GPGPU, "ping_pong_readback_f32 invalid ping-pong or attachment index out of range")
		return false
	}
	fmt := pp.formats[attachment]
	if !is_float32_color_format(fmt) {
		report_misuse(ctx, .GPGPU, "ping_pong_readback_f32 requires a 32-bit float attachment format (R32F, RG32F, RGBA32F)")
		return false
	}
	return ping_pong_readback(ctx, pp, slice.to_bytes(dst), attachment)
}

compute_pass_create :: proc(ctx: ^Context, desc: Compute_Pass_Desc) -> (Compute_Pass, bool) {
	blend_state := blend_disabled()
	if bs, has_b := desc.blend.?; has_b {
		blend_state = bs
	}

	cmd, ok := command_create(ctx, Command_Desc{
		vert      = GPGPU_FULLSCREEN_VERT,
		frag      = desc.frag,
		defines   = desc.defines,
		uniforms  = desc.uniforms,
		ubos      = desc.ubos,
		primitive = .Triangles,
		count     = 3,
		profile   = desc.profile,
		label     = desc.label,
		state = State_Overrides{
			depth              = Depth_State{enable = false, mask = false, func = .Always, range_near = 0, range_far = 1},
			blend              = blend_state,
			stencil            = Stencil_State{enable = false},
			cull               = Cull_State{enable = false, face = .Back},
			color_mask         = [4]bool{true, true, true, true},
			scissor            = Scissor_State{enable = false},
			rasterizer_discard = false,
		},
	})
	if !ok {
		return {}, false
	}
	return Compute_Pass{cmd = cmd}, true
}

compute_pass_destroy :: proc(ctx: ^Context, pass: ^Compute_Pass) {
	if pass == nil || pass.cmd.id == 0 {
		return
	}
	command_destroy(ctx, pass.cmd)
	pass.cmd = {}
}

compute_pass_is_valid :: proc(ctx: ^Context, pass: Compute_Pass) -> bool {
	return command_is_valid(ctx, pass.cmd)
}

compute_pass_stats :: proc(ctx: ^Context, pass: Compute_Pass) -> Command_Stats {
	return command_stats(ctx, pass.cmd)
}

compute_pass_reload_shader :: proc(
	ctx: ^Context,
	pass: Compute_Pass,
	frag: string = "",
	defines: []Shader_Define = nil,
	replace_defines: bool = false,
) -> bool {
	return command_reload_shader(ctx, pass.cmd, "", frag, defines, replace_defines)
}

compute_pass_dispatch :: proc(
	ctx: ^Context,
	pass: Compute_Pass,
	dst_fbo: Framebuffer_Handle,
	uniforms: []Uniform_Binding = nil,
	ubos: []UBO_Binding = nil,
) -> bool {
	if dst_fbo.id == 0 {
		report_misuse(ctx, .GPGPU, "compute_pass_dispatch requires a non-zero target Framebuffer_Handle")
		return false
	}
	fb_res, fok := pool_get(&ctx.framebuffers, Handle(dst_fbo))
	if !fok {
		report_misuse(ctx, .GPGPU, "compute_pass_dispatch called with invalid target Framebuffer_Handle")
		return false
	}
	return draw(ctx, pass.cmd, Draw_Args{
		uniforms = uniforms,
		ubos     = ubos,
		state = State_Overrides{
			framebuffer = dst_fbo,
			viewport    = Viewport_State{x = 0, y = 0, w = fb_res.width, h = fb_res.height, use_full_fb = false},
		},
	})
}

compute_pass_present :: proc(
	ctx: ^Context,
	pass: Compute_Pass,
	uniforms: []Uniform_Binding = nil,
	ubos: []UBO_Binding = nil,
	viewport: Maybe(Viewport_State) = nil,
) -> bool {
	if !command_is_valid(ctx, pass.cmd) {
		report_misuse(ctx, .GPGPU, "compute_pass_present called with invalid Compute_Pass")
		return false
	}
	vp: Maybe(Viewport_State) = viewport != nil ? viewport : viewport_full_fb()
	return draw(ctx, pass.cmd, Draw_Args{
		uniforms = uniforms,
		ubos     = ubos,
		state = State_Overrides{
			framebuffer = Framebuffer_Handle{},
			viewport    = vp,
		},
	})
}

compute_pass_step :: proc(
	ctx: ^Context,
	pass: Compute_Pass,
	pp: ^Ping_Pong,
	state_uniform_name: string = "u_state",
	extra_uniforms: []Uniform_Binding = nil,
	ubos: []UBO_Binding = nil,
	sampler: Sampler_Handle = {},
) -> bool {
	if pp == nil {
		report_misuse(ctx, .GPGPU, "compute_pass_step called with nil Ping_Pong")
		return false
	}
	read_tex := ping_pong_read_texture(ctx, pp, 0)
	if read_tex.id == 0 {
		return false
	}
	extra_count := 0
	for u in extra_uniforms {
		if len(u.name) > 0 {
			extra_count += 1
		}
	}
	total := 1 + extra_count
	stack_buf: [32]Uniform_Binding
	bindings: []Uniform_Binding
	heap_buf: []Uniform_Binding
	if total <= len(stack_buf) {
		bindings = stack_buf[:total]
	} else {
		heap_buf = make([]Uniform_Binding, total, ctx.allocator)
		bindings = heap_buf
	}
	defer if len(heap_buf) > 0 { delete(heap_buf, ctx.allocator) }

	bindings[0] = Uniform_Binding{
		name    = state_uniform_name,
		value   = read_tex,
		sampler = sampler,
	}
	bi := 1
	for u in extra_uniforms {
		if len(u.name) == 0 {
			continue
		}
		bindings[bi] = u
		bi += 1
	}

	if !compute_pass_dispatch(ctx, pass, ping_pong_write_fbo(pp), bindings, ubos) {
		return false
	}
	ping_pong_swap(pp)
	return true
}

compute_pass_step_mrt :: proc(
	ctx: ^Context,
	pass: Compute_Pass,
	pp: ^Ping_Pong,
	state_uniform_names: []string,
	extra_uniforms: []Uniform_Binding = nil,
	ubos: []UBO_Binding = nil,
	sampler: Sampler_Handle = {},
) -> bool {
	if pp == nil {
		report_misuse(ctx, .GPGPU, "compute_pass_step_mrt called with nil Ping_Pong")
		return false
	}
	if len(state_uniform_names) != pp.color_count {
		report_misuse(ctx, .GPGPU, "compute_pass_step_mrt len(state_uniform_names) must match pp.color_count")
		return false
	}
	n_state := pp.color_count
	extra_count := 0
	for u in extra_uniforms {
		if len(u.name) > 0 {
			extra_count += 1
		}
	}
	total := n_state + extra_count
	stack_buf: [32]Uniform_Binding
	bindings: []Uniform_Binding
	heap_buf: []Uniform_Binding
	if total <= len(stack_buf) {
		bindings = stack_buf[:total]
	} else {
		heap_buf = make([]Uniform_Binding, total, ctx.allocator)
		bindings = heap_buf
	}
	defer if len(heap_buf) > 0 { delete(heap_buf, ctx.allocator) }

	for i in 0 ..< n_state {
		bindings[i] = Uniform_Binding{
			name    = state_uniform_names[i],
			value   = ping_pong_read_texture(ctx, pp, i),
			sampler = sampler,
		}
	}
	bi := n_state
	for u in extra_uniforms {
		if len(u.name) == 0 {
			continue
		}
		bindings[bi] = u
		bi += 1
	}

	if !compute_pass_dispatch(ctx, pass, ping_pong_write_fbo(pp), bindings, ubos) {
		return false
	}
	ping_pong_swap(pp)
	return true
}

reduction_create :: proc(
	ctx: ^Context,
	width, height: i32,
	op: Reduction_Op = .Sum,
	format: Texture_Format = .RGBA32F,
) -> (Reduction_Pyramid, bool) {
	if ctx.context_lost {
		set_error(ctx, "cannot create reduction pyramid while context is lost")
		return {}, false
	}
	if width <= 0 || height <= 0 {
		report_misuse(ctx, .GPGPU, "reduction_create width and height must be positive")
		return {}, false
	}
	info := texture_format_info(format)
	if info.is_integer || info.is_depth || info.is_stencil || info.is_compressed {
		report_misuse(ctx, .GPGPU, "reduction_create does not support integer, depth, stencil, or compressed formats")
		return {}, false
	}
	if !info.is_float && (op == .Sum || op == .Avg) {
		report_misuse(ctx, .GPGPU, "reduction_create Sum/Avg requires a floating-point texture format to avoid [0,1] clamping")
		return {}, false
	}

	frag := GPGPU_REDUCE_SUM_FRAG
	switch op {
	case .Sum, .Avg:
		frag = GPGPU_REDUCE_SUM_FRAG
	case .Max:
		frag = GPGPU_REDUCE_MAX_FRAG
	case .Min:
		frag = GPGPU_REDUCE_MIN_FRAG
	}

	pass, ok := compute_pass_create(ctx, Compute_Pass_Desc{frag = frag})
	if !ok {
		return {}, false
	}

	levels := make([dynamic]Framebuffer_Handle, ctx.allocator)
	w := width
	h := height
	for w > 1 || h > 1 {
		w = (w + 1) / 2
		h = (h + 1) / 2
		fb, fok := framebuffer_create(ctx, Framebuffer_Desc{
			width        = w,
			height       = h,
			color_count  = 1,
			color_format = format,
			color_filter = .Nearest,
			color_wrap   = .Clamp_To_Edge,
			depth        = false,
			stencil      = false,
		})
		if !fok {
			for f in levels {
				framebuffer_destroy(ctx, f)
			}
			delete(levels)
			compute_pass_destroy(ctx, &pass)
			return {}, false
		}
		append(&levels, fb)
	}

	if len(levels) == 0 {
		fb, fok := framebuffer_create(ctx, Framebuffer_Desc{
			width        = 1,
			height       = 1,
			color_count  = 1,
			color_format = format,
			color_filter = .Nearest,
			color_wrap   = .Clamp_To_Edge,
			depth        = false,
			stencil      = false,
		})
		if !fok {
			delete(levels)
			compute_pass_destroy(ctx, &pass)
			return {}, false
		}
		append(&levels, fb)
	}

	return Reduction_Pyramid{
		op     = op,
		width  = width,
		height = height,
		format = format,
		pass   = pass,
		levels = levels,
	}, true
}

reduction_run_gpu :: proc(ctx: ^Context, red: ^Reduction_Pyramid, input_tex: Texture_Handle) -> (Framebuffer_Handle, bool) {
	if ctx.context_lost {
		return {}, false
	}
	if red == nil || len(red.levels) == 0 {
		report_misuse(ctx, .GPGPU, "reduction_run_gpu called with invalid Reduction_Pyramid")
		return {}, false
	}
	tres, tok := pool_get(&ctx.textures, Handle(input_tex))
	if !tok {
		report_misuse(ctx, .GPGPU, "reduction_run_gpu called with invalid input texture handle")
		return {}, false
	}
	if tres.target != .Tex_2D {
		report_misuse(ctx, .GPGPU, "reduction_run_gpu requires a Tex_2D input texture")
		return {}, false
	}
	tinfo := texture_format_info(tres.format)
	if tinfo.is_integer || tinfo.is_depth || tinfo.is_stencil || tinfo.is_compressed {
		report_misuse(ctx, .GPGPU, "reduction_run_gpu requires a non-integer, non-depth, uncompressed color texture")
		return {}, false
	}

	cur_tex := input_tex
	cur_w, cur_h := tres.width, tres.height
	if cur_w <= 0 || cur_h <= 0 || cur_w != red.width || cur_h != red.height {
		report_misuse(ctx, .GPGPU, "reduction_run_gpu input texture size does not match pyramid dimensions")
		return {}, false
	}

	for fb in red.levels {
		uniforms := [2]Uniform_Binding{
			{name = "u_src", value = cur_tex},
			{name = "u_src_size", value = [2]i32{cur_w, cur_h}},
		}
		if !compute_pass_dispatch(ctx, red.pass, fb, uniforms[:]) {
			return {}, false
		}
		cur_tex = framebuffer_color_texture(ctx, fb, 0)
		cur_w, cur_h = framebuffer_dimensions(ctx, fb)
	}

	return red.levels[len(red.levels) - 1], true
}

reduction_result_fbo :: proc(red: ^Reduction_Pyramid) -> Framebuffer_Handle {
	if red == nil || len(red.levels) == 0 {
		return {}
	}
	return red.levels[len(red.levels) - 1]
}

reduction_result_texture :: proc(ctx: ^Context, red: ^Reduction_Pyramid) -> Texture_Handle {
	fb := reduction_result_fbo(red)
	if fb.id == 0 {
		return {}
	}
	return framebuffer_color_texture(ctx, fb, 0)
}

reduction_run :: proc(ctx: ^Context, red: ^Reduction_Pyramid, input_tex: Texture_Handle) -> ([4]f32, bool) {
	last_fb, gok := reduction_run_gpu(ctx, red, input_tex)
	if !gok {
		return {}, false
	}
	result: [4]f32
	rinfo := texture_format_info(red.format)
	if rinfo.is_float {
		if !read_pixels(ctx, Read_Options{
			x           = 0,
			y           = 0,
			width       = 1,
			height      = 1,
			framebuffer = last_fb,
			attachment  = 0,
			format      = .RGBA32F,
		}, slice.to_bytes(result[:])) {
			return {}, false
		}
	} else {
		px: [4]u8
		if !read_pixels(ctx, Read_Options{
			x           = 0,
			y           = 0,
			width       = 1,
			height      = 1,
			framebuffer = last_fb,
			attachment  = 0,
			format      = .RGBA8,
		}, px[:]) {
			return {}, false
		}
		for c in 0 ..< 4 {
			result[c] = f32(px[c]) / 255.0
		}
	}

	if red.op == .Avg {
		denom := f64(red.width) * f64(red.height)
		if denom > 0 {
			inv := f32(1.0 / denom)
			result *= inv
		}
	}

	return result, true
}

reduction_destroy :: proc(ctx: ^Context, red: ^Reduction_Pyramid) {
	if red == nil {
		return
	}
	for fb in red.levels {
		framebuffer_destroy(ctx, fb)
	}
	delete(red.levels)
	compute_pass_destroy(ctx, &red.pass)
	red^ = {}
}

tf_ping_pong_create :: proc(ctx: ^Context, desc: TF_Ping_Pong_Desc) -> (TF_Ping_Pong, bool) {
	if ctx.context_lost {
		set_error(ctx, "cannot create transform feedback ping-pong while context is lost")
		return {}, false
	}
	is_separate := desc.mode == .Separate
	if desc.element_count <= 0 || len(desc.varyings) == 0 || len(desc.attributes) == 0 {
		report_misuse(ctx, .GPGPU, "invalid transform feedback ping-pong descriptor")
		return {}, false
	}
	if is_separate {
		max_sep := min(MAX_TF_BUFFERS, int(ctx.limits.max_tf_separate_attribs))
		if len(desc.separate_strides) != len(desc.varyings) || len(desc.varyings) > max_sep {
			report_misuse(ctx, .GPGPU, "invalid separate transform feedback strides or varying count")
			return {}, false
		}
		if len(desc.attributes) > len(desc.varyings) {
			report_misuse(ctx, .GPGPU, "separate transform feedback attribute count cannot exceed varying count")
			return {}, false
		}
		if len(desc.separate_initial_data) > 0 && len(desc.separate_initial_data) != len(desc.varyings) {
			report_misuse(ctx, .GPGPU, "separate_initial_data length must match varyings length")
			return {}, false
		}
		for s, bi in desc.separate_strides {
			if s <= 0 {
				report_misuse(ctx, .GPGPU, "separate transform feedback stride must be positive")
				return {}, false
			}
			expected_bytes := int(desc.element_count) * s
			if bi < len(desc.separate_initial_data) && len(desc.separate_initial_data[bi]) > 0 &&
			   len(desc.separate_initial_data[bi]) != expected_bytes {
				report_misuse(ctx, .GPGPU, "separate_initial_data byte size must equal element_count * stride")
				return {}, false
			}
		}
	} else {
		if desc.element_stride <= 0 {
			report_misuse(ctx, .GPGPU, "invalid transform feedback element stride")
			return {}, false
		}
		expected_bytes := int(desc.element_count) * desc.element_stride
		if len(desc.initial_data) > 0 && len(desc.initial_data) != expected_bytes {
			report_misuse(ctx, .GPGPU, "transform feedback initial_data byte size must equal element_count * element_stride")
			return {}, false
		}
	}

	buf_count := is_separate ? len(desc.separate_strides) : 1
	prog_idx, pok := program_acquire(ctx, desc.vert, GPGPU_DUMMY_FRAG, desc.varyings, desc.mode, nil, nil, desc.label)
	if !pok {
		return {}, false
	}

	tf := TF_Ping_Pong{
		buffer_count   = buf_count,
		program_idx    = prog_idx,
		has_program    = true,
		current        = 0,
		element_count  = desc.element_count,
		element_stride = desc.element_stride,
		mode           = desc.mode,
		vert_src       = strings.clone(desc.vert, ctx.allocator),
		attributes     = clone_attributes(ctx, desc.attributes),
	}
	replace_label(ctx, &tf.label, desc.label)
	apply_object_label(ctx, GL_PROGRAM, ctx.programs[prog_idx].gl_id, tf.label)

	failed := false
	for side in 0 ..< 2 {
		for bi in 0 ..< buf_count {
			stride := is_separate ? desc.separate_strides[bi] : desc.element_stride
			total_bytes := int(desc.element_count) * stride
			init_bytes: []byte
			if side == 0 {
				if is_separate {
					if bi < len(desc.separate_initial_data) {
						init_bytes = desc.separate_initial_data[bi]
					}
				} else {
					init_bytes = desc.initial_data
				}
			}
			bh, bok := buffer_create(ctx, Buffer_Desc{
				target = .Array,
				usage  = .Dynamic_Copy,
				size   = total_bytes,
				data   = init_bytes,
				label  = desc.label,
			})
			if !bok {
				failed = true
				break
			}
			tf.separate_buffers[side][bi] = bh
		}
		if failed {
			break
		}
		tf.buffers[side] = tf.separate_buffers[side][0]
	}

	if !failed {
		attrs := make([]Attribute_Desc, len(desc.attributes), ctx.allocator)
		defer delete(attrs, ctx.allocator)

		for side in 0 ..< 2 {
			for a, ai in desc.attributes {
				attrs[ai] = a
				buf_slot := is_separate ? ai : 0
				attrs[ai].buffer = tf.separate_buffers[side][buf_slot]
				if len(a.name) > 0 {
					resolved_loc := program_attrib_location(ctx, prog_idx, a.name)
					if resolved_loc < 0 {
						report_misuse(ctx, .Shader, "transform feedback attribute name not found in vertex shader")
						failed = true
						break
					}
					attrs[ai].location = resolved_loc
					attrs[ai].name = ""
				}
			}
			if failed {
				break
			}
			v, vok := vao_create(ctx, VAO_Desc{
				attributes = attrs,
				primitive  = .Points,
				count      = desc.element_count,
				label      = desc.label,
			})
			if !vok {
				failed = true
				break
			}
			if vres, vr_ok := pool_get(&ctx.vaos, Handle(v)); vr_ok {
				vres.program_idx = prog_idx
			}
			tf.vaos[side] = v
		}
	}

	if failed {
		tf_ping_pong_destroy(ctx, &tf)
		return {}, false
	}

	return tf, true
}

tf_ping_pong_step :: proc(
	ctx: ^Context,
	tf: ^TF_Ping_Pong,
	uniforms: []Uniform_Binding = nil,
	ubos: []UBO_Binding = nil,
	count: i32 = -1,
) -> bool {
	if ctx.context_lost {
		return false
	}
	if tf == nil || !tf.has_program || tf.program_idx < 0 || tf.program_idx >= len(ctx.programs) {
		report_misuse(ctx, .GPGPU, "tf_ping_pong_step called with invalid TF_Ping_Pong")
		return false
	}
	if ctx.tf_active {
		report_misuse(ctx, .GPGPU, "nested transform feedback step is not allowed")
		return false
	}
	prog := &ctx.programs[tf.program_idx]
	if !prog.alive || prog.gl_id == 0 {
		set_error(ctx, "transform feedback shader program is not alive")
		return false
	}

	if count < -1 || count > tf.element_count {
		report_misuse(ctx, .GPGPU, "tf_ping_pong_step count out of valid range [-1, element_count]")
		return false
	}
	n := count >= 0 ? count : tf.element_count
	if n == 0 {
		return true
	}

	read_vao, vok := pool_get(&ctx.vaos, Handle(tf.vaos[tf.current]))
	if !vok {
		report_misuse(ctx, .GPGPU, "tf_ping_pong_step read VAO is invalid")
		return false
	}

	write_side := 1 - tf.current
	write_gl_ids: [MAX_TF_BUFFERS]u32
	for bi in 0 ..< tf.buffer_count {
		wbuf, bok := pool_get(&ctx.buffers, Handle(tf.separate_buffers[write_side][bi]))
		if !bok {
			report_misuse(ctx, .GPGPU, "tf_ping_pong_step write buffer is invalid")
			return false
		}
		write_gl_ids[bi] = wbuf.gl_id
	}

	desired := ctx.next_state
	desired.rasterizer_discard = true
	if !sync_pipeline_state(ctx, desired) {
		return false
	}
	ctx.state_dirty = true

	use_program_cached(ctx, prog.gl_id)

	pinned_mask: u32 = 0
	defer release_pinned_texture_units(ctx, pinned_mask)

	for u in ctx.scoped_uniforms {
		if uniform_list_contains(uniforms, u.name) {
			continue
		}
		if !upload_uniform(ctx, tf.program_idx, u, &pinned_mask) {
			return false
		}
	}
	for u in uniforms {
		if !upload_uniform(ctx, tf.program_idx, u, &pinned_mask) {
			return false
		}
	}
	ubo_tracker: UBO_Slot_Tracker
	if !bind_ubo_list(ctx, tf.program_idx, ctx.scoped_ubos[:], &ubo_tracker) {
		return false
	}
	if !bind_ubo_list(ctx, tf.program_idx, ubos, &ubo_tracker) {
		return false
	}

	b := &ctx.backend
	ctx.tf_active = true
	defer {
		ctx.tf_active = false
		if !ctx.next_state.rasterizer_discard && ctx.current_state.rasterizer_discard {
			b.disable(b, GL_RASTERIZER_DISCARD)
			ctx.current_state.rasterizer_discard = false
		}
	}
	bind_vao_cached(ctx, read_vao.gl_id)
	apply_vao_const_attribs(ctx, read_vao)
	for bi in 0 ..< tf.buffer_count {
		b.bind_buffer_base(b, GL_TRANSFORM_FEEDBACK_BUFFER, u32(bi), write_gl_ids[bi])
	}
	b.begin_transform_feedback(b, GL_POINTS)
	b.draw_arrays(b, GL_POINTS, 0, n)
	b.end_transform_feedback(b)
	for bi in 0 ..< tf.buffer_count {
		b.bind_buffer_base(b, GL_TRANSFORM_FEEDBACK_BUFFER, u32(bi), 0)
	}
	bind_vao_cached(ctx, ctx.empty_vao)

	tf.current = write_side
	record_draw_call(ctx)
	return true
}

tf_ping_pong_read_buffer :: proc(tf: ^TF_Ping_Pong) -> Buffer_Handle {
	return tf.buffers[tf.current]
}

tf_ping_pong_read_buffer_at :: proc(tf: ^TF_Ping_Pong, slot: int) -> Buffer_Handle {
	if slot < 0 || slot >= tf.buffer_count {
		return {}
	}
	return tf.separate_buffers[tf.current][slot]
}

tf_ping_pong_read_vao :: proc(tf: ^TF_Ping_Pong) -> VAO_Handle {
	return tf.vaos[tf.current]
}

tf_ping_pong_upload :: proc(ctx: ^Context, tf: ^TF_Ping_Pong, data: []byte, byte_offset: uintptr = 0) -> bool {
	if tf == nil || tf.buffer_count <= 0 {
		report_misuse(ctx, .GPGPU, "tf_ping_pong_upload called with invalid TF_Ping_Pong")
		return false
	}
	return buffer_subdata(ctx, tf.buffers[tf.current], data, byte_offset)
}

tf_ping_pong_upload_slice :: proc(ctx: ^Context, tf: ^TF_Ping_Pong, data: []$T, byte_offset: uintptr = 0) -> bool {
	return tf_ping_pong_upload(ctx, tf, slice.to_bytes(data), byte_offset)
}

tf_ping_pong_upload_at :: proc(ctx: ^Context, tf: ^TF_Ping_Pong, slot: int, data: []byte, byte_offset: uintptr = 0) -> bool {
	if tf == nil || slot < 0 || slot >= tf.buffer_count {
		report_misuse(ctx, .GPGPU, "tf_ping_pong_upload_at invalid TF_Ping_Pong or slot out of range")
		return false
	}
	return buffer_subdata(ctx, tf.separate_buffers[tf.current][slot], data, byte_offset)
}

tf_ping_pong_upload_at_slice :: proc(ctx: ^Context, tf: ^TF_Ping_Pong, slot: int, data: []$T, byte_offset: uintptr = 0) -> bool {
	return tf_ping_pong_upload_at(ctx, tf, slot, slice.to_bytes(data), byte_offset)
}

tf_ping_pong_readback :: proc(ctx: ^Context, tf: ^TF_Ping_Pong, dst: []byte) -> bool {
	if tf == nil {
		report_misuse(ctx, .GPGPU, "tf_ping_pong_readback called with nil TF_Ping_Pong")
		return false
	}
	return buffer_read(ctx, tf.buffers[tf.current], dst, 0)
}

tf_ping_pong_readback_slice :: proc(ctx: ^Context, tf: ^TF_Ping_Pong, dst: []$T) -> bool {
	return tf_ping_pong_readback(ctx, tf, slice.to_bytes(dst))
}

tf_ping_pong_readback_at :: proc(ctx: ^Context, tf: ^TF_Ping_Pong, slot: int, dst: []byte) -> bool {
	if tf == nil || slot < 0 || slot >= tf.buffer_count {
		report_misuse(ctx, .GPGPU, "tf_ping_pong_readback_at invalid TF_Ping_Pong or slot out of range")
		return false
	}
	return buffer_read(ctx, tf.separate_buffers[tf.current][slot], dst, 0)
}

tf_ping_pong_readback_at_slice :: proc(ctx: ^Context, tf: ^TF_Ping_Pong, slot: int, dst: []$T) -> bool {
	return tf_ping_pong_readback_at(ctx, tf, slot, slice.to_bytes(dst))
}

tf_ping_pong_reload_shader :: proc(ctx: ^Context, tf: ^TF_Ping_Pong, vert: string = "") -> bool {
	if ctx == nil || ctx.context_lost {
		if ctx != nil {
			set_error(ctx, "cannot reload transform feedback shader while context is lost")
		}
		return false
	}
	if tf == nil || !tf.has_program || tf.program_idx < 0 || tf.program_idx >= len(ctx.programs) || !ctx.programs[tf.program_idx].alive {
		report_misuse(ctx, .GPGPU, "tf_ping_pong_reload_shader called with invalid TF_Ping_Pong")
		return false
	}
	eff_vert := len(vert) > 0 ? vert : tf.vert_src
	if len(eff_vert) == 0 {
		report_misuse(ctx, .GPGPU, "tf_ping_pong_reload_shader requires a non-empty vertex shader")
		return false
	}

	old_prog_idx := tf.program_idx
	old_entry := &ctx.programs[old_prog_idx]
	varyings := make([]string, len(old_entry.tf_varyings), ctx.allocator)
	for v, i in old_entry.tf_varyings {
		varyings[i] = strings.clone(v, ctx.allocator)
	}
	defer {
		for v in varyings {
			delete(v, ctx.allocator)
		}
		delete(varyings, ctx.allocator)
	}

	new_prog_idx, pok := program_acquire(ctx, eff_vert, GPGPU_DUMMY_FRAG, varyings, tf.mode, nil, nil, tf.label)
	if !pok {
		return false
	}

	is_separate := tf.mode == .Separate
	has_named := false
	for a in tf.attributes {
		if len(a.name) > 0 {
			has_named = true
			break
		}
	}
	if has_named {
		resolved_locs := make([]i32, len(tf.attributes), ctx.allocator)
		defer delete(resolved_locs, ctx.allocator)
		for a, ai in tf.attributes {
			if len(a.name) > 0 {
				loc := program_attrib_location(ctx, new_prog_idx, a.name)
				if loc < 0 {
					report_misuse(ctx, .Shader, "transform feedback attribute name not found in reloaded vertex shader")
					program_release(ctx, new_prog_idx)
					return false
				}
				resolved_locs[ai] = loc
			} else {
				resolved_locs[ai] = a.location
			}
		}

		attrs := make([]Attribute_Desc, len(tf.attributes), ctx.allocator)
		defer delete(attrs, ctx.allocator)
		for side in 0 ..< 2 {
			for a, ai in tf.attributes {
				attrs[ai] = a
				buf_slot := is_separate ? ai : 0
				attrs[ai].buffer = tf.separate_buffers[side][buf_slot]
				attrs[ai].location = resolved_locs[ai]
				attrs[ai].name = ""
			}
			if !vao_update(ctx, tf.vaos[side], VAO_Desc{attributes = attrs, primitive = .Points, count = tf.element_count}) {
				if side > 0 {
					for a0, ai0 in tf.attributes {
						attrs[ai0] = a0
						bs0 := is_separate ? ai0 : 0
						attrs[ai0].buffer = tf.separate_buffers[0][bs0]
						if len(a0.name) > 0 {
							attrs[ai0].location = program_attrib_location(ctx, old_prog_idx, a0.name)
							attrs[ai0].name = ""
						}
					}
					_ = vao_update(ctx, tf.vaos[0], VAO_Desc{attributes = attrs, primitive = .Points, count = tf.element_count})
				}
				program_release(ctx, new_prog_idx)
				return false
			}
		}
	}

	for side in 0 ..< 2 {
		if vres, vr_ok := pool_get(&ctx.vaos, Handle(tf.vaos[side])); vr_ok {
			vres.program_idx = new_prog_idx
		}
	}

	tf.program_idx = new_prog_idx
	apply_object_label(ctx, GL_PROGRAM, ctx.programs[new_prog_idx].gl_id, tf.label)
	program_release(ctx, old_prog_idx)
	if len(vert) > 0 {
		new_vert := strings.clone(vert, ctx.allocator)
		if len(tf.vert_src) > 0 {
			delete(tf.vert_src, ctx.allocator)
		}
		tf.vert_src = new_vert
	}
	return true
}

tf_ping_pong_destroy :: proc(ctx: ^Context, tf: ^TF_Ping_Pong) {
	if tf == nil {
		return
	}
	for side in 0 ..< 2 {
		if tf.vaos[side].id != 0 {
			vao_destroy(ctx, tf.vaos[side])
		}
		for bi in 0 ..< tf.buffer_count {
			if tf.separate_buffers[side][bi].id != 0 {
				buffer_destroy(ctx, tf.separate_buffers[side][bi])
			}
		}
	}
	if tf.has_program && tf.program_idx >= 0 {
		program_release(ctx, tf.program_idx)
	}
	if len(tf.vert_src) > 0 {
		delete(tf.vert_src, ctx.allocator)
	}
	free_attributes(ctx, tf.attributes)
	replace_label(ctx, &tf.label, "")
	tf^ = {}
}

ping_pong_3d_create :: proc(ctx: ^Context, desc: Ping_Pong_3D_Desc) -> (Ping_Pong_3D, bool) {
	if ctx.context_lost {
		set_error(ctx, "cannot create 3D ping-pong while context is lost")
		return {}, false
	}
	if desc.width <= 0 || desc.height <= 0 || desc.depth <= 0 {
		report_misuse(ctx, .GPGPU, "ping_pong_3d_create width, height, and depth must be positive")
		return {}, false
	}
	target := Texture_Target.Tex_3D
	if t, has_t := desc.target.?; has_t {
		if t != .Tex_3D && t != .Tex_2D_Array {
			report_misuse(ctx, .GPGPU, "ping_pong_3d_create target must be Tex_3D or Tex_2D_Array")
			return {}, false
		}
		target = t
	}
	w := desc.width
	h := desc.height
	d := desc.depth

	pp := Ping_Pong_3D{
		width  = w,
		height = h,
		depth  = d,
		target = target,
		format = desc.format,
	}

	failed := false
	for side in 0 ..< 2 {
		tex, tok := texture_create(ctx, Texture_Desc{
			target     = target,
			format     = desc.format,
			width      = w,
			height     = h,
			depth      = d,
			min_filter = desc.filter,
			mag_filter = desc.filter,
			wrap_s     = desc.wrap,
			wrap_t     = desc.wrap,
			wrap_r     = desc.wrap,
			label      = desc.label,
		})
		if !tok {
			failed = true
			break
		}
		pp.textures[side] = tex
		pp.layer_fbos[side] = make([dynamic]Framebuffer_Handle, 0, int(d), ctx.allocator)

		for layer in 0 ..< d {
			atts := [1]Framebuffer_Attachment{
				{texture = tex, level = 0, layer = layer},
			}
			fb, fok := framebuffer_create(ctx, Framebuffer_Desc{
				width  = w,
				height = h,
				colors = atts[:],
				label  = desc.label,
			})
			if !fok {
				failed = true
				break
			}
			append(&pp.layer_fbos[side], fb)
		}
		if failed {
			break
		}
	}

	if failed {
		ping_pong_3d_destroy(ctx, &pp)
		return {}, false
	}

	return pp, true
}

ping_pong_3d_destroy :: proc(ctx: ^Context, pp: ^Ping_Pong_3D) {
	if pp == nil {
		return
	}
	for side in 0 ..< 2 {
		for fb in pp.layer_fbos[side] {
			framebuffer_destroy(ctx, fb)
		}
		delete(pp.layer_fbos[side])
		if pp.textures[side].id != 0 {
			texture_destroy(ctx, pp.textures[side])
		}
	}
	pp^ = {}
}

ping_pong_3d_read_texture :: proc(pp: ^Ping_Pong_3D) -> Texture_Handle {
	return pp.textures[pp.current]
}

ping_pong_3d_write_fbo :: proc(pp: ^Ping_Pong_3D, layer: i32) -> Framebuffer_Handle {
	side := 1 - pp.current
	if layer < 0 || int(layer) >= len(pp.layer_fbos[side]) {
		return {}
	}
	return pp.layer_fbos[side][layer]
}

ping_pong_3d_swap :: proc(pp: ^Ping_Pong_3D) {
	pp.current = 1 - pp.current
}

ping_pong_3d_upload :: proc(ctx: ^Context, pp: ^Ping_Pong_3D, data: []byte) -> bool {
	if pp == nil {
		report_misuse(ctx, .GPGPU, "ping_pong_3d_upload called with nil Ping_Pong_3D")
		return false
	}
	return texture_subimage(ctx, pp.textures[pp.current], data, 0, 0, pp.width, pp.height, 0, pp.depth)
}

ping_pong_3d_upload_slice :: proc(ctx: ^Context, pp: ^Ping_Pong_3D, data: []$T) -> bool {
	return ping_pong_3d_upload(ctx, pp, slice.to_bytes(data))
}

ping_pong_3d_readback_layer :: proc(ctx: ^Context, pp: ^Ping_Pong_3D, layer: i32, dst: []byte) -> bool {
	if pp == nil || layer < 0 || int(layer) >= len(pp.layer_fbos[pp.current]) {
		report_misuse(ctx, .GPGPU, "ping_pong_3d_readback_layer invalid Ping_Pong_3D or layer out of range")
		return false
	}
	return read_pixels(ctx, Read_Options{
		x           = 0,
		y           = 0,
		width       = pp.width,
		height      = pp.height,
		framebuffer = pp.layer_fbos[pp.current][layer],
		attachment  = 0,
		format      = pp.format,
	}, dst)
}

ping_pong_3d_readback_layer_slice :: proc(ctx: ^Context, pp: ^Ping_Pong_3D, layer: i32, dst: []$T) -> bool {
	return ping_pong_3d_readback_layer(ctx, pp, layer, slice.to_bytes(dst))
}

compute_pass_step_3d :: proc(
	ctx: ^Context,
	pass: Compute_Pass,
	pp: ^Ping_Pong_3D,
	state_uniform_name: string = "u_state",
	layer_uniform_name: string = "u_layer",
	extra_uniforms: []Uniform_Binding = nil,
	ubos: []UBO_Binding = nil,
	sampler: Sampler_Handle = {},
) -> bool {
	if pp == nil {
		report_misuse(ctx, .GPGPU, "compute_pass_step_3d called with nil Ping_Pong_3D")
		return false
	}
	extra_count := 0
	for u in extra_uniforms {
		if len(u.name) > 0 {
			extra_count += 1
		}
	}
	total := 2 + extra_count
	stack_buf: [32]Uniform_Binding
	bindings: []Uniform_Binding
	heap_buf: []Uniform_Binding
	if total <= len(stack_buf) {
		bindings = stack_buf[:total]
	} else {
		heap_buf = make([]Uniform_Binding, total, ctx.allocator)
		bindings = heap_buf
	}
	defer if len(heap_buf) > 0 { delete(heap_buf, ctx.allocator) }

	bindings[0] = Uniform_Binding{name = state_uniform_name, value = ping_pong_3d_read_texture(pp), sampler = sampler}
	bi := 2
	for u in extra_uniforms {
		if len(u.name) == 0 {
			continue
		}
		bindings[bi] = u
		bi += 1
	}

	for layer in 0 ..< pp.depth {
		bindings[1] = Uniform_Binding{name = layer_uniform_name, value = layer}
		if !compute_pass_dispatch(ctx, pass, ping_pong_3d_write_fbo(pp, layer), bindings, ubos) {
			return false
		}
	}

	ping_pong_3d_swap(pp)
	return true
}

async_readback_create :: proc(ctx: ^Context, width, height: i32, format: Texture_Format = .RGBA32F) -> (Async_Readback, bool) {
	if ctx.context_lost {
		set_error(ctx, "cannot create async readback while context is lost")
		return {}, false
	}
	if width <= 0 || height <= 0 {
		report_misuse(ctx, .GPGPU, "async_readback_create width and height must be positive")
		return {}, false
	}
	info := texture_format_info(format)
	if info.is_compressed || info.is_depth || info.is_stencil {
		report_misuse(ctx, .GPGPU, "async_readback_create does not support compressed, depth, or stencil formats")
		return {}, false
	}
	if ctx.limits.is_webgl2 && format == .R11F_G11F_B10F {
		report_misuse(ctx, .GPGPU, "async_readback_create cannot read R11F_G11F_B10F directly on WebGL2")
		return {}, false
	}
	xfer := resolve_readback_transfer(ctx, format)
	byte_size64 := i64(width) * i64(height) * i64(info.bytes_per_pixel)
	pbo_byte_size64 := i64(width) * i64(height) * i64(xfer.bpp)
	if byte_size64 <= 0 || pbo_byte_size64 <= 0 || byte_size64 > i64(max(int)) || pbo_byte_size64 > i64(max(int)) {
		report_misuse(ctx, .GPGPU, "async_readback_create buffer size overflow")
		return {}, false
	}
	byte_size := int(byte_size64)
	pbo_byte_size := int(pbo_byte_size64)

	rb := Async_Readback{
		width           = width,
		height          = height,
		format          = format,
		byte_size       = byte_size,
		pbo_byte_size   = pbo_byte_size,
		transfer_format = xfer.gl_format,
		transfer_type   = xfer.gl_type,
		needs_repack    = xfer.needs_repack,
	}

	pbo_usage := ctx.limits.is_webgl2 ? Buffer_Usage.Stream_Copy : Buffer_Usage.Stream_Read
	for i in 0 ..< ASYNC_READBACK_SLOTS {
		pbo, pok := buffer_create(ctx, Buffer_Desc{
			target = .Pixel_Pack,
			usage  = pbo_usage,
			size   = pbo_byte_size,
		})
		if !pok {
			async_readback_destroy(ctx, &rb)
			return {}, false
		}
		rb.pbos[i] = pbo
	}

	if rb.needs_repack && pbo_byte_size > 0 {
		rb.scratch = make([]byte, pbo_byte_size, ctx.allocator)
	}

	return rb, true
}

@(private="package")
async_readback_discard_lost_fences :: proc(ctx: ^Context, rb: ^Async_Readback) {
	if ctx == nil || rb == nil {
		return
	}
	for rb.count > 0 {
		fence := rb.fences[rb.head]
		if fence == 0 {
			break
		}
		res, ok := pool_get(&ctx.fences, sync_id_to_handle(fence))
		if ok && res.gl_sync != 0 {
			break
		}
		if ok {
			fence_destroy(ctx, fence)
		}
		rb.fences[rb.head] = 0
		rb.head = (rb.head + 1) % ASYNC_READBACK_SLOTS
		rb.count -= 1
	}
}

async_readback_begin :: proc(
	ctx: ^Context,
	rb: ^Async_Readback,
	fbo: Framebuffer_Handle,
	attachment: i32 = 0,
	x: i32 = 0,
	y: i32 = 0,
) -> bool {
	if ctx.context_lost {
		set_error(ctx, "cannot begin async readback while context is lost")
		return false
	}
	if rb == nil || rb.byte_size <= 0 {
		report_misuse(ctx, .GPGPU, "async_readback_begin called with invalid Async_Readback")
		return false
	}
	async_readback_discard_lost_fences(ctx, rb)
	if rb.count >= ASYNC_READBACK_SLOTS {
		report_misuse(ctx, .GPGPU, "async_readback ring buffer is full; drain with async_readback_poll or async_readback_read first")
		return false
	}
	if x < 0 || y < 0 || attachment < 0 {
		report_misuse(ctx, .GPGPU, "async_readback_begin coordinates and attachment cannot be negative")
		return false
	}

	slot := rb.tail
	pbo_res, pok := pool_get(&ctx.buffers, Handle(rb.pbos[slot]))
	if !pok {
		report_misuse(ctx, .GPGPU, "async_readback_begin PBO handle is invalid")
		return false
	}

	fb_gl: u32 = 0
	if fbo.id != 0 {
		fb_res, fok := pool_get(&ctx.framebuffers, Handle(fbo))
		if !fok {
			report_misuse(ctx, .Framebuffer, "async_readback_begin called with invalid Framebuffer_Handle")
			return false
		}
		if int(attachment) >= fb_res.color_count {
			report_misuse(ctx, .Framebuffer, "async_readback_begin attachment index out of range")
			return false
		}
		if i64(x) + i64(rb.width) > i64(fb_res.width) || i64(y) + i64(rb.height) > i64(fb_res.height) {
			report_misuse(ctx, .Framebuffer, "async_readback_begin region exceeds framebuffer dimensions")
			return false
		}
		if fb_res.color_rbs[attachment].id != 0 {
			if rb_att, rbok := pool_get(&ctx.renderbuffers, Handle(fb_res.color_rbs[attachment])); rbok && rb_att.samples > 1 {
				report_misuse(ctx, .Framebuffer, "async_readback_begin cannot read from a multisampled framebuffer")
				return false
			}
		}
		fb_gl = fb_res.gl_id
	} else {
		if attachment != 0 {
			report_misuse(ctx, .Framebuffer, "async_readback_begin on default framebuffer requires attachment = 0")
			return false
		}
		if i64(x) + i64(rb.width) > i64(ctx.width) || i64(y) + i64(rb.height) > i64(ctx.height) {
			report_misuse(ctx, .Framebuffer, "async_readback_begin region exceeds default framebuffer dimensions")
			return false
		}
	}

	b := &ctx.backend
	if rb.fences[slot] != 0 {
		fence_destroy(ctx, rb.fences[slot])
		rb.fences[slot] = 0
	}

	b.bind_framebuffer(b, GL_READ_FRAMEBUFFER, fb_gl)
	defer {
		cur_fb_gl: u32 = 0
		if ctx.current_state.framebuffer.id != 0 {
			if cfb, cok := pool_get(&ctx.framebuffers, Handle(ctx.current_state.framebuffer)); cok {
				cur_fb_gl = cfb.gl_id
			}
		}
		b.bind_framebuffer(b, GL_FRAMEBUFFER, cur_fb_gl)
	}
	if fb_gl != 0 {
		b.read_buffer(b, GL_Enum(u32(GL_COLOR_ATTACHMENT0) + u32(attachment)))
	} else {
		b.read_buffer(b, GL_BACK)
	}
	b.pixel_store_i(b, GL_PACK_ALIGNMENT, 1)

	if !b.read_pixels_pbo(b, pbo_res.gl_id, x, y, rb.width, rb.height, rb.transfer_format, rb.transfer_type) {
		return false
	}
	rb.fences[slot] = fence_create(ctx)

	rb.tail = (rb.tail + 1) % ASYNC_READBACK_SLOTS
	rb.count += 1
	return true
}

async_readback_ready_count :: proc(rb: ^Async_Readback) -> int {
	if rb == nil {
		return 0
	}
	return rb.count
}

async_readback_can_begin :: proc(rb: ^Async_Readback) -> bool {
	return rb != nil && rb.byte_size > 0 && rb.count < ASYNC_READBACK_SLOTS
}

async_readback_is_ready :: proc(ctx: ^Context, rb: ^Async_Readback) -> bool {
	if ctx.context_lost || rb == nil {
		return false
	}
	async_readback_discard_lost_fences(ctx, rb)
	if rb.count <= 0 {
		return false
	}
	fence := rb.fences[rb.head]
	if fence == 0 {
		return true
	}
	return fence_is_signaled(ctx, fence)
}

async_readback_poll :: proc(ctx: ^Context, rb: ^Async_Readback, dst: []byte) -> bool {
	if !async_readback_is_ready(ctx, rb) {
		return false
	}
	return async_readback_read(ctx, rb, dst)
}

async_readback_poll_slice :: proc(ctx: ^Context, rb: ^Async_Readback, dst: []$T) -> bool {
	return async_readback_poll(ctx, rb, slice.to_bytes(dst))
}

async_readback_read_slice :: proc(ctx: ^Context, rb: ^Async_Readback, dst: []$T) -> bool {
	return async_readback_read(ctx, rb, slice.to_bytes(dst))
}

async_readback_read :: proc(ctx: ^Context, rb: ^Async_Readback, dst: []byte) -> bool {
	if ctx.context_lost {
		return false
	}
	if rb != nil {
		async_readback_discard_lost_fences(ctx, rb)
	}
	if rb == nil || rb.count <= 0 {
		report_misuse(ctx, .GPGPU, "async_readback_read called with empty or nil Async_Readback")
		return false
	}
	if len(dst) < rb.byte_size {
		report_misuse(ctx, .GPGPU, "async_readback_read destination slice is smaller than required byte_size")
		return false
	}

	slot := rb.head
	if rb.fences[slot] != 0 {
		_ = fence_wait(ctx, rb.fences[slot], 1_000_000_000)
	}
	ok: bool
	if rb.needs_repack {
		if len(rb.scratch) < rb.pbo_byte_size {
			report_misuse(ctx, .GPGPU, "async_readback internal scratch buffer is undersized")
			return false
		}
		ok = buffer_read(ctx, rb.pbos[slot], rb.scratch[:rb.pbo_byte_size], 0)
		if ok {
			repack_readback_pixels(rb.format, int(rb.width) * int(rb.height), rb.scratch[:rb.pbo_byte_size], dst[:rb.byte_size])
		}
	} else {
		ok = buffer_read(ctx, rb.pbos[slot], dst[:rb.byte_size], 0)
	}

	if rb.fences[slot] != 0 {
		fence_destroy(ctx, rb.fences[slot])
		rb.fences[slot] = 0
	}
	rb.head = (rb.head + 1) % ASYNC_READBACK_SLOTS
	rb.count -= 1
	return ok
}

async_readback_destroy :: proc(ctx: ^Context, rb: ^Async_Readback) {
	if rb == nil {
		return
	}
	for i in 0 ..< ASYNC_READBACK_SLOTS {
		if rb.fences[i] != 0 {
			fence_destroy(ctx, rb.fences[i])
			rb.fences[i] = 0
		}
		if rb.pbos[i].id != 0 {
			buffer_destroy(ctx, rb.pbos[i])
		}
	}
	if len(rb.scratch) > 0 {
		delete(rb.scratch, ctx.allocator)
	}
	rb^ = {}
}

Scatter_Op :: enum {
	Overwrite,
	Add,
	Min,
	Max,
}

Scatter_Pass_Desc :: struct {
	vert:       string,
	frag:       string,
	op:         Scatter_Op,
	defines:    []Shader_Define,
	uniforms:   []Uniform_Binding,
	ubos:       []UBO_Binding,
	vao:        VAO_Handle,
	attributes: []Attribute_Desc,
	profile:    Maybe(bool),
	label:      string,
}

Scatter_Pass :: struct {
	cmd: Command_Handle,
	op:  Scatter_Op,
}

GPGPU_SCATTER_DEFAULT_FRAG :: `#version 300 es
precision highp float;
in vec4 v_value;
out vec4 o_out;
void main() {
	o_out = v_value;
}
`

GPGPU_SCAN_STEP_FRAG :: `#version 300 es
precision highp float;
uniform sampler2D u_src;
uniform ivec2 u_size;
uniform int u_stride;
out vec4 o_out;
void main() {
	ivec2 coord = ivec2(gl_FragCoord.xy);
	int idx = coord.y * u_size.x + coord.x;
	vec4 val = texelFetch(u_src, coord, 0);
	int prev = idx - u_stride;
	if (prev >= 0) {
		ivec2 pcoord = ivec2(prev % u_size.x, prev / u_size.x);
		val += texelFetch(u_src, pcoord, 0);
	}
	o_out = val;
}
`

Prefix_Scan :: struct {
	pp:     Ping_Pong,
	pass:   Compute_Pass,
	width:  i32,
	height: i32,
	format: Texture_Format,
}

@(private="package")
scatter_default_clear_value :: proc(op: Scatter_Op, fmt: Texture_Format) -> [4]f32 {
	switch op {
	case .Overwrite, .Add:
		return {0, 0, 0, 0}
	case .Min:
		#partial switch fmt {
		case .R16F, .RG16F, .RGBA16F:
			return {65504.0, 65504.0, 65504.0, 65504.0}
		case .R11F_G11F_B10F:
			return {65024.0, 65024.0, 65024.0, 65024.0}
		case .R32F, .RG32F, .RGBA32F:
			return {1e30, 1e30, 1e30, 1e30}
		}
		return {1.0, 1.0, 1.0, 1.0}
	case .Max:
		#partial switch fmt {
		case .R16F, .RG16F, .RGBA16F:
			return {-65504.0, -65504.0, -65504.0, -65504.0}
		case .R11F_G11F_B10F:
			return {0.0, 0.0, 0.0, 0.0}
		case .R32F, .RG32F, .RGBA32F:
			return {-1e30, -1e30, -1e30, -1e30}
		}
		return {0.0, 0.0, 0.0, 0.0}
	}
	return {0, 0, 0, 0}
}

@(private="package")
framebuffer_attachment_format :: proc(ctx: ^Context, fb: ^Framebuffer_Resource, idx: int) -> (Texture_Format, bool) {
	if idx < 0 || idx >= fb.color_count {
		return .RGBA8, false
	}
	if fb.color_textures[idx].id != 0 {
		if tres, tok := pool_get(&ctx.textures, Handle(fb.color_textures[idx])); tok {
			return tres.format, true
		}
	} else if fb.color_rbs[idx].id != 0 {
		if rb, rok := pool_get(&ctx.renderbuffers, Handle(fb.color_rbs[idx])); rok {
			return rb.format, true
		}
	}
	return .RGBA8, false
}

scatter_pass_create :: proc(ctx: ^Context, desc: Scatter_Pass_Desc) -> (Scatter_Pass, bool) {
	if ctx.context_lost {
		set_error(ctx, "cannot create scatter pass while context is lost")
		return {}, false
	}
	if len(desc.vert) == 0 {
		report_misuse(ctx, .GPGPU, "scatter_pass_create requires a vertex shader")
		return {}, false
	}

	blend := blend_disabled()
	switch desc.op {
	case .Overwrite:
		blend = blend_disabled()
	case .Add:
		blend = Blend_State{
			enable    = true,
			src_rgb   = .One,
			dst_rgb   = .One,
			src_alpha = .One,
			dst_alpha = .One,
			eq_rgb    = .Add,
			eq_alpha  = .Add,
		}
	case .Min:
		blend = Blend_State{
			enable    = true,
			src_rgb   = .One,
			dst_rgb   = .One,
			src_alpha = .One,
			dst_alpha = .One,
			eq_rgb    = .Min,
			eq_alpha  = .Min,
		}
	case .Max:
		blend = Blend_State{
			enable    = true,
			src_rgb   = .One,
			dst_rgb   = .One,
			src_alpha = .One,
			dst_alpha = .One,
			eq_rgb    = .Max,
			eq_alpha  = .Max,
		}
	}

	frag_src := len(desc.frag) > 0 ? desc.frag : GPGPU_SCATTER_DEFAULT_FRAG

	cmd, ok := command_create(ctx, Command_Desc{
		vert       = desc.vert,
		frag       = frag_src,
		defines    = desc.defines,
		uniforms   = desc.uniforms,
		ubos       = desc.ubos,
		vao        = desc.vao,
		attributes = desc.attributes,
		primitive  = .Points,
		profile    = desc.profile,
		label      = desc.label,
		state = State_Overrides{
			depth              = Depth_State{enable = false, mask = false, func = .Always, range_near = 0, range_far = 1},
			blend              = blend,
			stencil            = Stencil_State{enable = false},
			cull               = Cull_State{enable = false, face = .Back},
			color_mask         = [4]bool{true, true, true, true},
			scissor            = Scissor_State{enable = false},
			rasterizer_discard = false,
		},
	})
	if !ok {
		return {}, false
	}
	return Scatter_Pass{cmd = cmd, op = desc.op}, true
}

scatter_pass_dispatch :: proc(
	ctx: ^Context,
	pass: Scatter_Pass,
	dst_fbo: Framebuffer_Handle,
	point_count: i32,
	uniforms: []Uniform_Binding = nil,
	ubos: []UBO_Binding = nil,
	vao: Maybe(VAO_Handle) = nil,
	clear_first: bool = true,
	clear_color: Maybe([4]f32) = nil,
) -> bool {
	if ctx.context_lost {
		return false
	}
	if !command_is_valid(ctx, pass.cmd) {
		report_misuse(ctx, .GPGPU, "scatter_pass_dispatch called with invalid Scatter_Pass")
		return false
	}
	if dst_fbo.id == 0 {
		report_misuse(ctx, .GPGPU, "scatter_pass_dispatch requires a non-zero target Framebuffer_Handle")
		return false
	}
	fb_res, fok := pool_get(&ctx.framebuffers, Handle(dst_fbo))
	if !fok {
		report_misuse(ctx, .GPGPU, "scatter_pass_dispatch called with invalid target Framebuffer_Handle")
		return false
	}
	if fb_res.color_count <= 0 {
		report_misuse(ctx, .GPGPU, "scatter_pass_dispatch target framebuffer must have at least one color attachment")
		return false
	}
	if point_count < 0 {
		report_misuse(ctx, .GPGPU, "scatter_pass_dispatch point_count cannot be negative")
		return false
	}

	if pass.op != .Overwrite {
		for i in 0 ..< fb_res.color_count {
			att_fmt, has_fmt := framebuffer_attachment_format(ctx, fb_res, i)
			if !has_fmt {
				continue
			}
			info := texture_format_info(att_fmt)
			if info.is_integer {
				report_misuse(ctx, .GPGPU, "scatter_pass_dispatch blending ops (Add/Min/Max) cannot target integer framebuffers")
				return false
			}
			if is_float32_color_format(att_fmt) && !ctx.limits.float_blend {
				report_misuse(ctx, .GPGPU, "scatter_pass_dispatch blending into 32-bit float framebuffer requires EXT_float_blend")
				return false
			}
		}
	}

	if clear_first {
		for i in 0 ..< fb_res.color_count {
			att_fmt, has_fmt := framebuffer_attachment_format(ctx, fb_res, i)
			if !has_fmt {
				continue
			}
			info := texture_format_info(att_fmt)
			if info.is_integer {
				cv := [4]f32{0, 0, 0, 0}
				if c, has_c := clear_color.?; has_c {
					cv = c
				}
				if is_signed_int_texture_format(att_fmt) {
					clear_color_attachment_i32(ctx, dst_fbo, i32(i), {i32(cv[0]), i32(cv[1]), i32(cv[2]), i32(cv[3])})
				} else {
					clear_color_attachment_u32(ctx, dst_fbo, i32(i), {u32(max(cv[0], 0)), u32(max(cv[1], 0)), u32(max(cv[2], 0)), u32(max(cv[3], 0))})
				}
			} else {
				cv := scatter_default_clear_value(pass.op, att_fmt)
				if c, has_c := clear_color.?; has_c {
					cv = c
				}
				clear_color_attachment_f32(ctx, dst_fbo, i32(i), cv)
			}
		}
	}

	if point_count == 0 {
		return true
	}

	return draw(ctx, pass.cmd, Draw_Args{
		count    = point_count,
		uniforms = uniforms,
		ubos     = ubos,
		vao      = vao,
		state = State_Overrides{
			framebuffer = dst_fbo,
			viewport    = Viewport_State{x = 0, y = 0, w = fb_res.width, h = fb_res.height, use_full_fb = false},
		},
	})
}

scatter_pass_reload_shader :: proc(
	ctx: ^Context,
	pass: Scatter_Pass,
	vert: string = "",
	frag: string = "",
	defines: []Shader_Define = nil,
	replace_defines: bool = false,
) -> bool {
	return command_reload_shader(ctx, pass.cmd, vert, frag, defines, replace_defines)
}

scatter_pass_destroy :: proc(ctx: ^Context, pass: ^Scatter_Pass) {
	if pass == nil {
		return
	}
	if pass.cmd.id != 0 {
		command_destroy(ctx, pass.cmd)
	}
	pass^ = {}
}

scatter_pass_is_valid :: proc(ctx: ^Context, pass: Scatter_Pass) -> bool {
	return command_is_valid(ctx, pass.cmd)
}

scatter_pass_stats :: proc(ctx: ^Context, pass: Scatter_Pass) -> Command_Stats {
	return command_stats(ctx, pass.cmd)
}

prefix_scan_create :: proc(ctx: ^Context, width, height: i32, format: Texture_Format = .RGBA32F) -> (Prefix_Scan, bool) {
	if ctx.context_lost {
		set_error(ctx, "cannot create prefix scan while context is lost")
		return {}, false
	}
	if width <= 0 || height <= 0 {
		report_misuse(ctx, .GPGPU, "prefix_scan_create width and height must be positive")
		return {}, false
	}
	info := texture_format_info(format)
	if !info.is_float || info.is_integer || info.is_depth || info.is_stencil || info.is_compressed {
		report_misuse(ctx, .GPGPU, "prefix_scan_create requires a floating-point color texture format")
		return {}, false
	}

	pp, pp_ok := ping_pong_create(ctx, Ping_Pong_Desc{
		width  = width,
		height = height,
		format = format,
		filter = .Nearest,
		wrap   = .Clamp_To_Edge,
	})
	if !pp_ok {
		return {}, false
	}

	pass, p_ok := compute_pass_create(ctx, Compute_Pass_Desc{
		frag = GPGPU_SCAN_STEP_FRAG,
	})
	if !p_ok {
		ping_pong_destroy(ctx, &pp)
		return {}, false
	}

	return Prefix_Scan{
		pp     = pp,
		pass   = pass,
		width  = width,
		height = height,
		format = format,
	}, true
}

prefix_scan_run :: proc(ctx: ^Context, scan: ^Prefix_Scan, input_tex: Texture_Handle) -> (Texture_Handle, bool) {
	if ctx.context_lost {
		return {}, false
	}
	if scan == nil || scan.width <= 0 || scan.height <= 0 || !command_is_valid(ctx, scan.pass.cmd) {
		report_misuse(ctx, .GPGPU, "prefix_scan_run called with invalid Prefix_Scan")
		return {}, false
	}
	tres, tok := pool_get(&ctx.textures, Handle(input_tex))
	if !tok {
		report_misuse(ctx, .GPGPU, "prefix_scan_run called with invalid input texture handle")
		return {}, false
	}
	if tres.target != .Tex_2D {
		report_misuse(ctx, .GPGPU, "prefix_scan_run requires a Tex_2D input texture")
		return {}, false
	}
	tinfo := texture_format_info(tres.format)
	if tinfo.is_integer || tinfo.is_depth || tinfo.is_stencil || tinfo.is_compressed {
		report_misuse(ctx, .GPGPU, "prefix_scan_run requires a non-integer, non-depth, uncompressed color texture")
		return {}, false
	}
	if tres.width != scan.width || tres.height != scan.height {
		report_misuse(ctx, .GPGPU, "prefix_scan_run input texture size does not match Prefix_Scan dimensions")
		return {}, false
	}

	total := i64(scan.width) * i64(scan.height)
	if total == 1 {
		uniforms := [3]Uniform_Binding{
			{name = "u_src", value = input_tex},
			{name = "u_size", value = [2]i32{scan.width, scan.height}},
			{name = "u_stride", value = i32(1)},
		}
		if !compute_pass_dispatch(ctx, scan.pass, ping_pong_write_fbo(&scan.pp), uniforms[:]) {
			return {}, false
		}
		ping_pong_swap(&scan.pp)
		return ping_pong_read_texture(ctx, &scan.pp, 0), true
	}

	stride := i64(1)
	first_pass := true
	for stride < total {
		src_tex := first_pass ? input_tex : ping_pong_read_texture(ctx, &scan.pp, 0)
		uniforms := [3]Uniform_Binding{
			{name = "u_src", value = src_tex},
			{name = "u_size", value = [2]i32{scan.width, scan.height}},
			{name = "u_stride", value = i32(stride)},
		}
		if !compute_pass_dispatch(ctx, scan.pass, ping_pong_write_fbo(&scan.pp), uniforms[:]) {
			return {}, false
		}
		ping_pong_swap(&scan.pp)
		first_pass = false
		stride *= 2
	}

	return ping_pong_read_texture(ctx, &scan.pp, 0), true
}

prefix_scan_result_fbo :: proc(scan: ^Prefix_Scan) -> Framebuffer_Handle {
	if scan == nil {
		return {}
	}
	return ping_pong_read_fbo(&scan.pp)
}

prefix_scan_result_texture :: proc(ctx: ^Context, scan: ^Prefix_Scan) -> Texture_Handle {
	if scan == nil {
		return {}
	}
	return ping_pong_read_texture(ctx, &scan.pp, 0)
}

prefix_scan_destroy :: proc(ctx: ^Context, scan: ^Prefix_Scan) {
	if scan == nil {
		return
	}
	compute_pass_destroy(ctx, &scan.pass)
	ping_pong_destroy(ctx, &scan.pp)
	scan^ = {}
}
