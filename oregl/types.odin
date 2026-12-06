package oregl

Handle :: struct {
	id:  u32,
	gen: u32,
}

Buffer_Handle       :: distinct Handle
Elements_Handle     :: distinct Handle
Texture_Handle      :: distinct Handle
Sampler_Handle      :: distinct Handle
Renderbuffer_Handle     :: distinct Handle
Framebuffer_Handle      :: distinct Handle
Framebuffer_Cube_Handle :: distinct Handle
VAO_Handle              :: distinct Handle
Command_Handle          :: distinct Handle
Query_Handle            :: distinct Handle

GL_Enum :: distinct u32
Sync_Id :: distinct u64

MAX_COLOR_ATTACHMENTS :: 8
MAX_TEXTURE_UNITS     :: 32
MAX_UBO_BINDINGS      :: 16
MAX_TF_BUFFERS        :: 8
MAX_VERTEX_ATTRIBS    :: 16
MAX_SCOPE_DEPTH          :: 32
MAX_PASS_DEPTH           :: 16
MAX_SHADER_INCLUDE_DEPTH :: 16

GL_NO_ERROR                      :: GL_Enum(0)
GL_INVALID_ENUM                  :: GL_Enum(0x0500)
GL_INVALID_VALUE                 :: GL_Enum(0x0501)
GL_INVALID_OPERATION             :: GL_Enum(0x0502)
GL_OUT_OF_MEMORY                 :: GL_Enum(0x0505)
GL_INVALID_FRAMEBUFFER_OPERATION :: GL_Enum(0x0506)


Backend_Kind :: enum {
	Auto,
	WebGL2,
	OpenGL,
	Mock,
}

Primitive :: enum {
	Triangles,
	Triangle_Strip,
	Triangle_Fan,
	Lines,
	Line_Strip,
	Line_Loop,
	Points,
}

Buffer_Target :: enum {
	Array,
	Element_Array,
	Uniform,
	Transform_Feedback,
	Copy_Read,
	Copy_Write,
	Pixel_Pack,
	Pixel_Unpack,
}

Buffer_Usage :: enum {
	Static_Draw,
	Dynamic_Draw,
	Stream_Draw,
	Static_Read,
	Dynamic_Read,
	Stream_Read,
	Static_Copy,
	Dynamic_Copy,
	Stream_Copy,
}

Data_Type :: enum {
	F32,
	F16,
	I8,
	U8,
	I16,
	U16,
	I32,
	U32,
}

Index_Type :: enum {
	U16,
	U32,
	U8,
}

Texture_Target :: enum {
	Tex_2D,
	Tex_Cube,
	Tex_2D_Array,
	Tex_3D,
}

Texture_Format :: enum {
	RGBA8,
	RGB8,
	RG8,
	R8,
	SRGB8_Alpha8,
	R16F,
	RG16F,
	RGBA16F,
	R32F,
	RG32F,
	RGBA32F,
	R11F_G11F_B10F,
	R32I,
	RG32I,
	RGBA32I,
	R32UI,
	RG32UI,
	RGBA32UI,
	RGBA8UI,
	RGBA16UI,
	Depth16,
	Depth24,
	Depth32F,
	Depth24_Stencil8,
	Stencil8,
	ETC2_RGB8,
	ETC2_RGBA8,
	BC1_RGB,
	BC1_RGBA,
	BC3_RGBA,
	ASTC_4x4,
}

Filter_Mode :: enum {
	Nearest,
	Linear,
	Nearest_Mipmap_Nearest,
	Linear_Mipmap_Nearest,
	Nearest_Mipmap_Linear,
	Linear_Mipmap_Linear,
}

Wrap_Mode :: enum {
	Clamp_To_Edge,
	Repeat,
	Mirrored_Repeat,
}

Compare_Func :: enum {
	Less,
	Lequal,
	Greater,
	Gequal,
	Equal,
	Not_Equal,
	Never,
	Always,
}

Blend_Factor :: enum {
	One,
	Zero,
	Src_Color,
	One_Minus_Src_Color,
	Dst_Color,
	One_Minus_Dst_Color,
	Src_Alpha,
	One_Minus_Src_Alpha,
	Dst_Alpha,
	One_Minus_Dst_Alpha,
	Constant_Color,
	One_Minus_Constant_Color,
	Constant_Alpha,
	One_Minus_Constant_Alpha,
	Src_Alpha_Saturate,
}

Blend_Equation :: enum {
	Add,
	Subtract,
	Reverse_Subtract,
	Min,
	Max,
}

Stencil_Op :: enum {
	Keep,
	Zero,
	Replace,
	Incr,
	Incr_Wrap,
	Decr,
	Decr_Wrap,
	Invert,
}

Cull_Face :: enum {
	Back,
	Front,
	Front_And_Back,
}

Front_Face :: enum {
	CCW,
	CW,
}

Transform_Feedback_Mode :: enum {
	Interleaved,
	Separate,
}

Query_Target :: enum {
	Any_Samples_Passed,
	Any_Samples_Passed_Conservative,
	Transform_Feedback_Primitives_Written,
	Time_Elapsed,
}

Shader_Define :: struct {
	name:  string,
	value: string,
}

Shader_Reload_Kind :: enum {
	Include,
	Command,
	Compute_Pass,
	Scatter_Pass,
	Transform_Feedback,
}

Shader_Reload_Event :: struct {
	kind:  Shader_Reload_Kind,
	name:  string,
	path:  string,
	label: string,
	ok:    bool,
	error: string,
}

Shader_Reload_Callback :: #type proc(event: Shader_Reload_Event, user_data: rawptr)

Shader_Watch_Entry :: struct {
	include_name: string,
	path:         string,
	command:      Command_Handle,
	compute_pass: Compute_Pass,
	scatter_pass: Scatter_Pass,
	tf:           ^TF_Ping_Pong,
	vert_path:    string,
	frag_path:    string,
}

Attrib_Location_Binding :: struct {
	name:     string,
	location: u32,
}


Depth_State :: struct {
	enable:     bool,
	mask:       bool,
	func:       Compare_Func,
	range_near: f32,
	range_far:  f32,
}

Blend_State :: struct {
	enable:    bool,
	src_rgb:   Blend_Factor,
	dst_rgb:   Blend_Factor,
	src_alpha: Blend_Factor,
	dst_alpha: Blend_Factor,
	eq_rgb:    Blend_Equation,
	eq_alpha:  Blend_Equation,
	color:     [4]f32,
}

Stencil_Func_State :: struct {
	cmp:  Compare_Func,
	ref:  i32,
	mask: u32,
}

Stencil_Op_State :: struct {
	fail:  Stencil_Op,
	zfail: Stencil_Op,
	zpass: Stencil_Op,
}

Stencil_State :: struct {
	enable:     bool,
	mask_front: u32,
	mask_back:  u32,
	func_front: Stencil_Func_State,
	func_back:  Stencil_Func_State,
	op_front:   Stencil_Op_State,
	op_back:    Stencil_Op_State,
}

Cull_State :: struct {
	enable: bool,
	face:   Cull_Face,
}

Polygon_Offset_State :: struct {
	enable: bool,
	factor: f32,
	units:  f32,
}

Sample_State :: struct {
	alpha_to_coverage: bool,
	coverage_enable:   bool,
	coverage_value:    f32,
	coverage_invert:   bool,
}

Rect :: struct {
	x: i32,
	y: i32,
	w: i32,
	h: i32,
}

Scissor_State :: struct {
	enable:      bool,
	box:         Rect,
	use_full_fb: bool,
}

Viewport_State :: struct {
	x:           i32,
	y:           i32,
	w:           i32,
	h:           i32,
	use_full_fb: bool,
}

Pipeline_State :: struct {
	depth:              Depth_State,
	blend:              Blend_State,
	stencil:            Stencil_State,
	cull:               Cull_State,
	front_face:         Front_Face,
	polygon_offset:     Polygon_Offset_State,
	color_mask:         [4]bool,
	dither:             bool,
	line_width:         f32,
	sample:             Sample_State,
	scissor:            Scissor_State,
	viewport:           Viewport_State,
	framebuffer:        Framebuffer_Handle,
	rasterizer_discard: bool,
}

State_Overrides :: struct {
	depth:              Maybe(Depth_State),
	blend:              Maybe(Blend_State),
	stencil:            Maybe(Stencil_State),
	cull:               Maybe(Cull_State),
	front_face:         Maybe(Front_Face),
	polygon_offset:     Maybe(Polygon_Offset_State),
	color_mask:         Maybe([4]bool),
	dither:             Maybe(bool),
	line_width:         Maybe(f32),
	sample:             Maybe(Sample_State),
	scissor:            Maybe(Scissor_State),
	viewport:           Maybe(Viewport_State),
	framebuffer:        Maybe(Framebuffer_Handle),
	rasterizer_discard: Maybe(bool),
}

Uniform_Value :: union {
	f32,
	[2]f32,
	[3]f32,
	[4]f32,
	i32,
	[2]i32,
	[3]i32,
	[4]i32,
	u32,
	[2]u32,
	[3]u32,
	[4]u32,
	bool,
	[2]bool,
	[3]bool,
	[4]bool,
	[]bool,
	[][2]bool,
	[][3]bool,
	[][4]bool,
	matrix[2, 2]f32,
	matrix[3, 3]f32,
	matrix[4, 4]f32,
	matrix[2, 3]f32,
	matrix[3, 2]f32,
	matrix[2, 4]f32,
	matrix[4, 2]f32,
	matrix[3, 4]f32,
	matrix[4, 3]f32,
	[]f32,
	[][2]f32,
	[][3]f32,
	[][4]f32,
	[]i32,
	[][2]i32,
	[][3]i32,
	[][4]i32,
	[]u32,
	[][2]u32,
	[][3]u32,
	[][4]u32,
	[]matrix[2, 2]f32,
	[]matrix[3, 3]f32,
	[]matrix[4, 4]f32,
	[]matrix[2, 3]f32,
	[]matrix[3, 2]f32,
	[]matrix[2, 4]f32,
	[]matrix[4, 2]f32,
	[]matrix[3, 4]f32,
	[]matrix[4, 3]f32,
	Texture_Handle,
	Framebuffer_Handle,
	Framebuffer_Cube_Handle,
}

Texture_Source :: union {
	Texture_Handle,
	Framebuffer_Handle,
	Framebuffer_Cube_Handle,
}

Sampled_Texture :: struct {
	source:  Texture_Source,
	sampler: Sampler_Handle,
}

uniform_sampler :: proc(name: string, st: Sampled_Texture) -> Uniform_Binding {
	val: Uniform_Value
	switch s in st.source {
	case Texture_Handle:          val = s
	case Framebuffer_Handle:      val = s
	case Framebuffer_Cube_Handle: val = s
	case:                         return {}
	}
	return Uniform_Binding{
		name    = name,
		value   = val,
		sampler = st.sampler,
	}
}

Uniform_Binding :: struct {
	name:    string,
	value:   Uniform_Value,
	sampler: Sampler_Handle,
}

UBO_Binding :: struct {
	block_name: string,
	buffer:     Buffer_Handle,
	offset:     int,
	size:       int,
}

Attribute_Desc :: struct {
	name:       string,
	location:   i32,
	buffer:     Buffer_Handle,
	size:       i32,
	type:       Data_Type,
	normalized: bool,
	integer:    bool,
	stride:     i32,
	offset:     uintptr,
	divisor:     u32,
	matrix_cols: i32,
	constant:    Maybe([4]f32),
}

Limits :: struct {
	max_texture_size:                i32,
	max_cube_map_size:               i32,
	max_3d_texture_size:             i32,
	max_array_texture_layers:        i32,
	max_renderbuffer_size:           i32,
	max_texture_units:               i32,
	max_combined_tex_units:          i32,
	max_vertex_attribs:              i32,
	max_draw_buffers:                i32,
	max_color_attachments:           i32,
	max_ubo_bindings:                i32,
	max_uniform_block_size:          i32,
	uniform_buffer_offset_alignment: i32,
	max_samples:                     i32,
	max_tf_separate_attribs:         i32,
	max_viewport_dims:               [2]i32,
	max_varying_vectors:             i32,
	max_anisotropy:                  f32,
	color_buffer_float:              bool,
	color_buffer_half_float:         bool,
	float_blend:                     bool,
	texture_float_linear:            bool,
	compressed_texture_s3tc:         bool,
	compressed_texture_etc:          bool,
	compressed_texture_astc:         bool,
	timer_query:                     bool,
	is_webgl2:                       bool,
	vendor:                          string,
	renderer:                        string,
	version:                         string,
	glsl_version:                    string,
}

Stats :: struct {
	buffer_count:           int,
	elements_count:         int,
	texture_count:          int,
	sampler_count:          int,
	renderbuffer_count:     int,
	framebuffer_count:      int,
	framebuffer_cube_count: int,
	vao_count:              int,
	program_count:          int,
	command_count:          int,
	query_count:            int,
	fence_count:            int,
	draw_calls:               u64,
	state_changes:            u64,
	frame_draw_calls:         u64,
	frame_state_changes:      u64,
	last_frame_draw_calls:    u64,
	last_frame_state_changes: u64,
	buffer_bytes:           int,
	texture_bytes:          int,
	renderbuffer_bytes:     int,
	warning_count:          u64,
	error_count:            u64,
}

Command_Stats :: struct {
	draw_count:       u64,
	cpu_time_ns:      i64,
	last_cpu_time_ns: i64,
	gpu_time_ns:      u64,
	last_gpu_time_ns: u64,
	gpu_samples:      u64,
}

Validation_Mode :: enum {
	Default,
	Off,
	Warn,
	Strict,
	Assert,
}

Debug_Severity :: enum {
	Info,
	Warning,
	Error,
}

Debug_Category :: enum {
	Validation,
	State,
	Shader,
	Resource,
	Framebuffer,
	Draw,
	GPGPU,
	GL_Driver,
	Lifecycle,
}

Debug_Callback :: #type proc(
	ctx: ^Context,
	severity: Debug_Severity,
	category: Debug_Category,
	message: string,
	user_data: rawptr,
)

Active_Uniform_Info :: struct {
	gl_type: GL_Enum,
	size:    i32,
	loc:     i32,
}

Context_Callback :: proc(ctx: ^Context, user_data: rawptr)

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

Init_Options :: struct {
	backend:               Backend_Kind,
	canvas_id:             string,
	width:                 i32,
	height:                i32,
	pixel_ratio:           f32,
	antialias:             Maybe(bool),
	depth:                 Maybe(bool),
	stencil:               bool,
	alpha:                 Maybe(bool),
	preserve_drawing:      bool,
	profile:               bool,
	validation:            Validation_Mode,
	debug_callback:        Debug_Callback,
	debug_user_data:       rawptr,
	warn_missing_uniforms: bool,
	check_gl_errors:       bool,
	gl_debug_output:       bool,
}
