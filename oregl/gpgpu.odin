package oregl

import "core:slice"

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
}

Ping_Pong_3D_Desc :: struct {
	width:  i32,
	height: i32,
	depth:  i32,
	target: Texture_Target,
	format: Texture_Format,
	filter: Filter_Mode,
	wrap:   Wrap_Mode,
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
	w := desc.width > 0 ? desc.width : 1
	h := desc.height > 0 ? desc.height : 1

	count := desc.color_count
	if len(desc.formats) > 0 {
		count = len(desc.formats)
	}
	if count <= 0 {
		count = 1
	}
	max_color := min(MAX_COLOR_ATTACHMENTS, int(ctx.limits.max_color_attachments), int(ctx.limits.max_draw_buffers))
	if count > max_color {
		count = max_color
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
	return framebuffer_color_texture(ctx, pp.fbos[pp.current], attachment)
}

ping_pong_write_texture :: proc(ctx: ^Context, pp: ^Ping_Pong, attachment: int = 0) -> Texture_Handle {
	return framebuffer_color_texture(ctx, pp.fbos[1 - pp.current], attachment)
}

ping_pong_swap :: proc(pp: ^Ping_Pong) {
	pp.current = 1 - pp.current
}

ping_pong_upload :: proc(ctx: ^Context, pp: ^Ping_Pong, data: []byte, attachment: int = 0) -> bool {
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
	for i in 0 ..< 2 {
		for att in 0 ..< pp.color_count {
			clear_color_attachment_f32(ctx, pp.fbos[i], i32(att), color)
		}
	}
}

ping_pong_resize :: proc(ctx: ^Context, pp: ^Ping_Pong, width, height: i32) -> bool {
	if !framebuffer_resize(ctx, pp.fbos[0], width, height) {
		return false
	}
	if !framebuffer_resize(ctx, pp.fbos[1], width, height) {
		return false
	}
	pp.width = width
	pp.height = height
	return true
}

ping_pong_readback :: proc(ctx: ^Context, pp: ^Ping_Pong, dst: []byte, attachment: int = 0) -> bool {
	if attachment < 0 || attachment >= pp.color_count {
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

ping_pong_readback_f32 :: proc(ctx: ^Context, pp: ^Ping_Pong, dst: []f32, attachment: int = 0) -> bool {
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

compute_pass_dispatch :: proc(
	ctx: ^Context,
	pass: Compute_Pass,
	dst_fbo: Framebuffer_Handle,
	uniforms: []Uniform_Binding = nil,
	ubos: []UBO_Binding = nil,
) -> bool {
	fw, fh := framebuffer_dimensions(ctx, dst_fbo)
	args := Draw_Args{
		uniforms = uniforms,
		ubos     = ubos,
		state = State_Overrides{
			framebuffer = dst_fbo,
			viewport    = Viewport_State{x = 0, y = 0, w = fw, h = fh, use_full_fb = false},
		},
	}
	return draw(ctx, pass.cmd, &args)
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
	total := 1 + len(extra_uniforms)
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
		value   = ping_pong_read_texture(ctx, pp, 0),
		sampler = sampler,
	}
	for u, i in extra_uniforms {
		bindings[1 + i] = u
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
) -> bool {
	n_state := min(len(state_uniform_names), pp.color_count)
	total := n_state + len(extra_uniforms)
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
			name  = state_uniform_names[i],
			value = ping_pong_read_texture(ctx, pp, i),
		}
	}
	for u, i in extra_uniforms {
		bindings[n_state + i] = u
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
	if width <= 0 || height <= 0 {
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

reduction_run :: proc(ctx: ^Context, red: ^Reduction_Pyramid, input_tex: Texture_Handle) -> ([4]f32, bool) {
	if red == nil || len(red.levels) == 0 || input_tex.id == 0 {
		return {}, false
	}

	cur_tex := input_tex
	cur_w, cur_h := texture_size(ctx, input_tex)
	if cur_w <= 0 || cur_h <= 0 || cur_w != red.width || cur_h != red.height {
		set_error(ctx, "reduction_run input texture size does not match pyramid dimensions")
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

	last_fb := red.levels[len(red.levels) - 1]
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
	is_separate := desc.mode == .Separate
	if desc.element_count <= 0 || len(desc.varyings) == 0 {
		set_error(ctx, "invalid transform feedback ping-pong descriptor")
		return {}, false
	}
	if is_separate {
		max_sep := min(MAX_TF_BUFFERS, int(ctx.limits.max_tf_separate_attribs))
		if len(desc.separate_strides) != len(desc.varyings) || len(desc.varyings) > max_sep {
			set_error(ctx, "invalid separate transform feedback strides or varying count")
			return {}, false
		}
		for s in desc.separate_strides {
			if s <= 0 {
				set_error(ctx, "separate transform feedback stride must be positive")
				return {}, false
			}
		}
	} else if desc.element_stride <= 0 {
		set_error(ctx, "invalid transform feedback element stride")
		return {}, false
	}

	buf_count := is_separate ? len(desc.separate_strides) : 1
	prog_idx, pok := program_acquire(ctx, desc.vert, GPGPU_DUMMY_FRAG, desc.varyings, desc.mode)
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
	}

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
				buf_slot := is_separate ? min(ai, buf_count - 1) : 0
				attrs[ai].buffer = tf.separate_buffers[side][buf_slot]
				if len(a.name) > 0 {
					attrs[ai].location = program_attrib_location(ctx, prog_idx, a.name)
				}
			}
			v, vok := vao_create(ctx, VAO_Desc{
				attributes = attrs,
				primitive  = .Points,
				count      = desc.element_count,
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
	if ctx.context_lost || tf == nil || !tf.has_program || tf.program_idx < 0 || tf.program_idx >= len(ctx.programs) {
		return false
	}
	prog := &ctx.programs[tf.program_idx]
	if !prog.alive {
		return false
	}

	if count > tf.element_count {
		set_error(ctx, "tf_ping_pong_step count exceeds element_count")
		return false
	}
	n := count > 0 ? count : tf.element_count
	if count == 0 || n <= 0 {
		return true
	}

	read_vao, vok := pool_get(&ctx.vaos, Handle(tf.vaos[tf.current]))
	if !vok {
		return false
	}

	write_side := 1 - tf.current
	write_gl_ids: [MAX_TF_BUFFERS]u32
	for bi in 0 ..< tf.buffer_count {
		wbuf, bok := pool_get(&ctx.buffers, Handle(tf.separate_buffers[write_side][bi]))
		if !bok {
			return false
		}
		write_gl_ids[bi] = wbuf.gl_id
	}

	desired := ctx.next_state
	desired.rasterizer_discard = true
	sync_pipeline_state(ctx, desired)
	ctx.state_dirty = true

	use_program_cached(ctx, prog.gl_id)

	pinned_mask: u32 = 0
	defer release_pinned_texture_units(ctx, pinned_mask)

	for u in uniforms {
		upload_uniform(ctx, tf.program_idx, u, &pinned_mask)
	}
	ubo_tracker: UBO_Slot_Tracker
	bind_ubo_list(ctx, tf.program_idx, ubos, &ubo_tracker)

	b := &ctx.backend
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
	ctx.stats.draw_calls += 1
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

tf_ping_pong_readback :: proc(ctx: ^Context, tf: ^TF_Ping_Pong, dst: []byte) -> bool {
	return buffer_read(ctx, tf.buffers[tf.current], dst, 0)
}

tf_ping_pong_readback_at :: proc(ctx: ^Context, tf: ^TF_Ping_Pong, slot: int, dst: []byte) -> bool {
	if slot < 0 || slot >= tf.buffer_count {
		return false
	}
	return buffer_read(ctx, tf.separate_buffers[tf.current][slot], dst, 0)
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
	tf^ = {}
}

ping_pong_3d_create :: proc(ctx: ^Context, desc: Ping_Pong_3D_Desc) -> (Ping_Pong_3D, bool) {
	w := desc.width > 0 ? desc.width : 1
	h := desc.height > 0 ? desc.height : 1
	d := desc.depth > 0 ? desc.depth : 1
	target := desc.target == .Tex_2D_Array ? Texture_Target.Tex_2D_Array : Texture_Target.Tex_3D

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
	return texture_subimage(ctx, pp.textures[pp.current], data, 0, 0, pp.width, pp.height, 0, pp.depth)
}

ping_pong_3d_readback_layer :: proc(ctx: ^Context, pp: ^Ping_Pong_3D, layer: i32, dst: []byte) -> bool {
	if layer < 0 || int(layer) >= len(pp.layer_fbos[pp.current]) {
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
	total := 2 + len(extra_uniforms)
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
	for u, i in extra_uniforms {
		bindings[2 + i] = u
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
	if width <= 0 || height <= 0 {
		return {}, false
	}
	info := texture_format_info(format)
	xfer := resolve_readback_transfer(ctx, format)
	byte_size := int(width) * int(height) * int(info.bytes_per_pixel)
	pbo_byte_size := int(width) * int(height) * int(xfer.bpp)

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

	for i in 0 ..< ASYNC_READBACK_SLOTS {
		pbo, pok := buffer_create(ctx, Buffer_Desc{
			target = .Pixel_Pack,
			usage  = .Stream_Read,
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

async_readback_begin :: proc(
	ctx: ^Context,
	rb: ^Async_Readback,
	fbo: Framebuffer_Handle,
	attachment: i32 = 0,
	x: i32 = 0,
	y: i32 = 0,
) -> bool {
	if rb == nil || rb.byte_size <= 0 {
		return false
	}

	slot := rb.tail
	pbo_res, pok := pool_get(&ctx.buffers, Handle(rb.pbos[slot]))
	if !pok {
		return false
	}

	fb_gl: u32 = 0
	if fbo.id != 0 {
		fb_res, fok := pool_get(&ctx.framebuffers, Handle(fbo))
		if !fok {
			return false
		}
		fb_gl = fb_res.gl_id
	}

	b := &ctx.backend
	if rb.fences[slot] != 0 {
		b.delete_sync(b, rb.fences[slot])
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
	rb.fences[slot] = b.fence_sync(b)

	rb.tail = (rb.tail + 1) % ASYNC_READBACK_SLOTS
	if rb.count < ASYNC_READBACK_SLOTS {
		rb.count += 1
	} else {
		rb.head = rb.tail
	}
	return true
}

async_readback_ready_count :: proc(rb: ^Async_Readback) -> int {
	if rb == nil {
		return 0
	}
	return rb.count
}

async_readback_is_ready :: proc(ctx: ^Context, rb: ^Async_Readback) -> bool {
	if rb == nil || rb.count <= 0 {
		return false
	}
	fence := rb.fences[rb.head]
	if fence == 0 {
		return true
	}
	return ctx.backend.client_wait_sync(&ctx.backend, fence, 0)
}

async_readback_poll :: proc(ctx: ^Context, rb: ^Async_Readback, dst: []byte) -> bool {
	if !async_readback_is_ready(ctx, rb) {
		return false
	}
	return async_readback_read(ctx, rb, dst)
}

async_readback_read :: proc(ctx: ^Context, rb: ^Async_Readback, dst: []byte) -> bool {
	if rb == nil || rb.count <= 0 || len(dst) < rb.byte_size {
		return false
	}

	slot := rb.head
	if rb.fences[slot] != 0 {
		ctx.backend.delete_sync(&ctx.backend, rb.fences[slot])
		rb.fences[slot] = 0
	}
	ok: bool
	if rb.needs_repack && len(rb.scratch) >= rb.pbo_byte_size {
		ok = buffer_read(ctx, rb.pbos[slot], rb.scratch[:rb.pbo_byte_size], 0)
		if ok {
			repack_readback_pixels(rb.format, int(rb.width) * int(rb.height), rb.scratch[:rb.pbo_byte_size], dst[:rb.byte_size])
		}
	} else {
		ok = buffer_read(ctx, rb.pbos[slot], dst[:rb.byte_size], 0)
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
			ctx.backend.delete_sync(&ctx.backend, rb.fences[i])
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
