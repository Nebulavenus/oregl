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

GL_DEPTH_BUFFER_BIT   :: u32(0x00000100)
GL_STENCIL_BUFFER_BIT :: u32(0x00000400)
GL_COLOR_BUFFER_BIT   :: u32(0x00004000)

GL_POINTS         :: GL_Enum(0x0000)
GL_LINES          :: GL_Enum(0x0001)
GL_LINE_LOOP      :: GL_Enum(0x0002)
GL_LINE_STRIP     :: GL_Enum(0x0003)
GL_TRIANGLES      :: GL_Enum(0x0004)
GL_TRIANGLE_STRIP :: GL_Enum(0x0005)
GL_TRIANGLE_FAN   :: GL_Enum(0x0006)

GL_ZERO                     :: GL_Enum(0)
GL_ONE                      :: GL_Enum(1)
GL_SRC_COLOR                :: GL_Enum(0x0300)
GL_ONE_MINUS_SRC_COLOR      :: GL_Enum(0x0301)
GL_SRC_ALPHA                :: GL_Enum(0x0302)
GL_ONE_MINUS_SRC_ALPHA      :: GL_Enum(0x0303)
GL_DST_ALPHA                :: GL_Enum(0x0304)
GL_ONE_MINUS_DST_ALPHA      :: GL_Enum(0x0305)
GL_DST_COLOR                :: GL_Enum(0x0306)
GL_ONE_MINUS_DST_COLOR      :: GL_Enum(0x0307)
GL_SRC_ALPHA_SATURATE       :: GL_Enum(0x0308)
GL_CONSTANT_COLOR           :: GL_Enum(0x8001)
GL_ONE_MINUS_CONSTANT_COLOR :: GL_Enum(0x8002)
GL_CONSTANT_ALPHA           :: GL_Enum(0x8003)
GL_ONE_MINUS_CONSTANT_ALPHA :: GL_Enum(0x8004)

GL_FUNC_ADD              :: GL_Enum(0x8006)
GL_MIN                   :: GL_Enum(0x8007)
GL_MAX                   :: GL_Enum(0x8008)
GL_FUNC_SUBTRACT         :: GL_Enum(0x800A)
GL_FUNC_REVERSE_SUBTRACT :: GL_Enum(0x800B)

GL_NEVER    :: GL_Enum(0x0200)
GL_LESS     :: GL_Enum(0x0201)
GL_EQUAL    :: GL_Enum(0x0202)
GL_LEQUAL   :: GL_Enum(0x0203)
GL_GREATER  :: GL_Enum(0x0204)
GL_NOTEQUAL :: GL_Enum(0x0205)
GL_GEQUAL   :: GL_Enum(0x0206)
GL_ALWAYS   :: GL_Enum(0x0207)

GL_KEEP      :: GL_Enum(0x1E00)
GL_REPLACE   :: GL_Enum(0x1E01)
GL_INCR      :: GL_Enum(0x1E02)
GL_DECR      :: GL_Enum(0x1E03)
GL_INVERT    :: GL_Enum(0x150A)
GL_INCR_WRAP :: GL_Enum(0x8507)
GL_DECR_WRAP :: GL_Enum(0x8508)

GL_FRONT          :: GL_Enum(0x0404)
GL_BACK           :: GL_Enum(0x0405)
GL_FRONT_AND_BACK :: GL_Enum(0x0408)
GL_CW             :: GL_Enum(0x0900)
GL_CCW            :: GL_Enum(0x0901)

GL_CULL_FACE                :: GL_Enum(0x0B44)
GL_DEPTH_TEST               :: GL_Enum(0x0B71)
GL_STENCIL_TEST             :: GL_Enum(0x0B90)
GL_DITHER                   :: GL_Enum(0x0BD0)
GL_BLEND                    :: GL_Enum(0x0BE2)
GL_SCISSOR_TEST             :: GL_Enum(0x0C11)
GL_POLYGON_OFFSET_FILL      :: GL_Enum(0x8037)
GL_SAMPLE_ALPHA_TO_COVERAGE :: GL_Enum(0x809E)
GL_SAMPLE_COVERAGE           :: GL_Enum(0x80A0)
GL_RASTERIZER_DISCARD        :: GL_Enum(0x8C89)
GL_PROGRAM_POINT_SIZE        :: GL_Enum(0x8642)
GL_TEXTURE_CUBE_MAP_SEAMLESS :: GL_Enum(0x884F)

GL_BYTE           :: GL_Enum(0x1400)
GL_UNSIGNED_BYTE  :: GL_Enum(0x1401)
GL_SHORT          :: GL_Enum(0x1402)
GL_UNSIGNED_SHORT :: GL_Enum(0x1403)
GL_INT            :: GL_Enum(0x1404)
GL_UNSIGNED_INT   :: GL_Enum(0x1405)
GL_FLOAT          :: GL_Enum(0x1406)
GL_HALF_FLOAT     :: GL_Enum(0x140B)
GL_UNSIGNED_INT_24_8           :: GL_Enum(0x84FA)
GL_UNSIGNED_INT_10F_11F_11F_REV :: GL_Enum(0x8C3B)

GL_ARRAY_BUFFER              :: GL_Enum(0x8892)
GL_ELEMENT_ARRAY_BUFFER      :: GL_Enum(0x8893)
GL_UNIFORM_BUFFER            :: GL_Enum(0x8A11)
GL_TRANSFORM_FEEDBACK_BUFFER :: GL_Enum(0x8C8E)
GL_COPY_READ_BUFFER          :: GL_Enum(0x8F36)
GL_COPY_WRITE_BUFFER         :: GL_Enum(0x8F37)
GL_PIXEL_PACK_BUFFER         :: GL_Enum(0x88EB)
GL_PIXEL_UNPACK_BUFFER       :: GL_Enum(0x88EC)

GL_STREAM_DRAW  :: GL_Enum(0x88E0)
GL_STATIC_DRAW  :: GL_Enum(0x88E4)
GL_DYNAMIC_DRAW :: GL_Enum(0x88E8)
GL_STREAM_READ  :: GL_Enum(0x88E1)
GL_STATIC_READ  :: GL_Enum(0x88E5)
GL_DYNAMIC_READ :: GL_Enum(0x88E9)
GL_STREAM_COPY  :: GL_Enum(0x88E2)
GL_STATIC_COPY  :: GL_Enum(0x88E6)
GL_DYNAMIC_COPY :: GL_Enum(0x88EA)

GL_TEXTURE_2D                  :: GL_Enum(0x0DE1)
GL_TEXTURE_3D                  :: GL_Enum(0x806F)
GL_TEXTURE_CUBE_MAP            :: GL_Enum(0x8513)
GL_TEXTURE_CUBE_MAP_POSITIVE_X :: GL_Enum(0x8515)
GL_TEXTURE_2D_ARRAY            :: GL_Enum(0x8C1A)
GL_TEXTURE0                    :: GL_Enum(0x84C0)

GL_TEXTURE_MAG_FILTER :: GL_Enum(0x2800)
GL_TEXTURE_MIN_FILTER :: GL_Enum(0x2801)
GL_TEXTURE_WRAP_S     :: GL_Enum(0x2802)
GL_TEXTURE_WRAP_T     :: GL_Enum(0x2803)
GL_TEXTURE_WRAP_R     :: GL_Enum(0x8072)
GL_TEXTURE_BASE_LEVEL :: GL_Enum(0x813C)
GL_TEXTURE_MAX_LEVEL  :: GL_Enum(0x813D)
GL_TEXTURE_COMPARE_MODE :: GL_Enum(0x884C)
GL_TEXTURE_COMPARE_FUNC :: GL_Enum(0x884D)
GL_COMPARE_REF_TO_TEXTURE :: GL_Enum(0x884E)
GL_TEXTURE_MAX_ANISOTROPY_EXT :: GL_Enum(0x84FE)
GL_MAX_TEXTURE_MAX_ANISOTROPY_EXT :: GL_Enum(0x84FF)

GL_NEAREST                :: GL_Enum(0x2600)
GL_LINEAR                 :: GL_Enum(0x2601)
GL_NEAREST_MIPMAP_NEAREST :: GL_Enum(0x2700)
GL_LINEAR_MIPMAP_NEAREST  :: GL_Enum(0x2701)
GL_NEAREST_MIPMAP_LINEAR  :: GL_Enum(0x2702)
GL_LINEAR_MIPMAP_LINEAR   :: GL_Enum(0x2703)

GL_REPEAT          :: GL_Enum(0x2901)
GL_CLAMP_TO_EDGE   :: GL_Enum(0x812F)
GL_MIRRORED_REPEAT :: GL_Enum(0x8370)
GL_TEXTURE_MIN_LOD :: GL_Enum(0x813A)
GL_TEXTURE_MAX_LOD :: GL_Enum(0x813B)

GL_UNPACK_ROW_LENGTH   :: GL_Enum(0x0CF2)
GL_UNPACK_SKIP_ROWS    :: GL_Enum(0x0CF3)
GL_UNPACK_SKIP_PIXELS  :: GL_Enum(0x0CF4)
GL_UNPACK_ALIGNMENT    :: GL_Enum(0x0CF5)
GL_UNPACK_SKIP_IMAGES  :: GL_Enum(0x806D)
GL_UNPACK_IMAGE_HEIGHT :: GL_Enum(0x806E)
GL_PACK_ROW_LENGTH     :: GL_Enum(0x0D02)
GL_PACK_SKIP_ROWS      :: GL_Enum(0x0D03)
GL_PACK_SKIP_PIXELS    :: GL_Enum(0x0D04)
GL_PACK_ALIGNMENT      :: GL_Enum(0x0D05)
GL_UNPACK_FLIP_Y_WEBGL :: GL_Enum(0x9240)

GL_RED             :: GL_Enum(0x1903)
GL_RGB             :: GL_Enum(0x1907)
GL_RGBA            :: GL_Enum(0x1908)
GL_RG              :: GL_Enum(0x8227)
GL_RED_INTEGER     :: GL_Enum(0x8D94)
GL_RG_INTEGER      :: GL_Enum(0x8228)
GL_RGB_INTEGER     :: GL_Enum(0x8D98)
GL_RGBA_INTEGER    :: GL_Enum(0x8D99)
GL_DEPTH_COMPONENT :: GL_Enum(0x1902)
GL_DEPTH_STENCIL   :: GL_Enum(0x84F9)
GL_STENCIL_INDEX   :: GL_Enum(0x1901)

GL_R8                 :: GL_Enum(0x8229)
GL_RG8                :: GL_Enum(0x822B)
GL_RGB8               :: GL_Enum(0x8051)
GL_RGBA8              :: GL_Enum(0x8058)
GL_SRGB8_ALPHA8       :: GL_Enum(0x8C43)
GL_R16F               :: GL_Enum(0x822D)
GL_RG16F              :: GL_Enum(0x822F)
GL_RGBA16F            :: GL_Enum(0x881A)
GL_R32F               :: GL_Enum(0x822E)
GL_RG32F              :: GL_Enum(0x8230)
GL_RGBA32F            :: GL_Enum(0x8814)
GL_R11F_G11F_B10F     :: GL_Enum(0x8C3A)
GL_R32I               :: GL_Enum(0x8235)
GL_RG32I              :: GL_Enum(0x823B)
GL_RGBA32I            :: GL_Enum(0x8D82)
GL_R32UI              :: GL_Enum(0x8236)
GL_RG32UI             :: GL_Enum(0x823C)
GL_RGBA32UI           :: GL_Enum(0x8D70)
GL_RGBA8UI            :: GL_Enum(0x8D7C)
GL_RGBA16UI           :: GL_Enum(0x8D76)
GL_DEPTH_COMPONENT16  :: GL_Enum(0x81A5)
GL_DEPTH_COMPONENT24  :: GL_Enum(0x81A6)
GL_DEPTH_COMPONENT32F :: GL_Enum(0x8CAC)
GL_DEPTH24_STENCIL8   :: GL_Enum(0x88F0)
GL_STENCIL_INDEX8     :: GL_Enum(0x8D48)

GL_COMPRESSED_RGB8_ETC2         :: GL_Enum(0x9274)
GL_COMPRESSED_RGBA8_ETC2_EAC    :: GL_Enum(0x9278)
GL_COMPRESSED_RGB_S3TC_DXT1_EXT :: GL_Enum(0x83F0)
GL_COMPRESSED_RGBA_S3TC_DXT1_EXT :: GL_Enum(0x83F1)
GL_COMPRESSED_RGBA_S3TC_DXT5_EXT :: GL_Enum(0x83F3)
GL_COMPRESSED_RGBA_ASTC_4x4_KHR :: GL_Enum(0x93B0)

GL_FRAMEBUFFER              :: GL_Enum(0x8D40)
GL_READ_FRAMEBUFFER         :: GL_Enum(0x8CA8)
GL_DRAW_FRAMEBUFFER         :: GL_Enum(0x8CA9)
GL_RENDERBUFFER             :: GL_Enum(0x8D41)
GL_COLOR_ATTACHMENT0        :: GL_Enum(0x8CE0)
GL_DEPTH_ATTACHMENT         :: GL_Enum(0x8D00)
GL_STENCIL_ATTACHMENT       :: GL_Enum(0x8D20)
GL_DEPTH_STENCIL_ATTACHMENT :: GL_Enum(0x821A)
GL_FRAMEBUFFER_COMPLETE     :: GL_Enum(0x8CD5)
GL_NONE                     :: GL_Enum(0)
GL_COLOR                    :: GL_Enum(0x1800)
GL_DEPTH                    :: GL_Enum(0x1801)
GL_STENCIL                  :: GL_Enum(0x1802)

GL_VERTEX_SHADER   :: GL_Enum(0x8B31)
GL_FRAGMENT_SHADER :: GL_Enum(0x8B30)
GL_COMPILE_STATUS  :: GL_Enum(0x8B81)
GL_LINK_STATUS     :: GL_Enum(0x8B82)
GL_ACTIVE_UNIFORMS          :: GL_Enum(0x8B86)
GL_ACTIVE_ATTRIBUTES        :: GL_Enum(0x8B89)
GL_ACTIVE_UNIFORM_BLOCKS    :: GL_Enum(0x8A36)
GL_UNIFORM_BLOCK_DATA_SIZE  :: GL_Enum(0x8A40)

GL_BOOL                        :: GL_Enum(0x8B56)
GL_FLOAT_VEC2                  :: GL_Enum(0x8B50)
GL_FLOAT_VEC3                  :: GL_Enum(0x8B51)
GL_FLOAT_VEC4                  :: GL_Enum(0x8B52)
GL_INT_VEC2                    :: GL_Enum(0x8B53)
GL_INT_VEC3                    :: GL_Enum(0x8B54)
GL_INT_VEC4                    :: GL_Enum(0x8B55)
GL_BOOL_VEC2                   :: GL_Enum(0x8B57)
GL_BOOL_VEC3                   :: GL_Enum(0x8B58)
GL_BOOL_VEC4                   :: GL_Enum(0x8B59)
GL_FLOAT_MAT2                  :: GL_Enum(0x8B5A)
GL_FLOAT_MAT3                  :: GL_Enum(0x8B5B)
GL_FLOAT_MAT4                  :: GL_Enum(0x8B5C)
GL_FLOAT_MAT2x3                :: GL_Enum(0x8B65)
GL_FLOAT_MAT2x4                :: GL_Enum(0x8B66)
GL_FLOAT_MAT3x2                :: GL_Enum(0x8B67)
GL_FLOAT_MAT3x4                :: GL_Enum(0x8B68)
GL_FLOAT_MAT4x2                :: GL_Enum(0x8B69)
GL_FLOAT_MAT4x3                :: GL_Enum(0x8B6A)
GL_UNSIGNED_INT_VEC2           :: GL_Enum(0x8DC6)
GL_UNSIGNED_INT_VEC3           :: GL_Enum(0x8DC7)
GL_UNSIGNED_INT_VEC4           :: GL_Enum(0x8DC8)
GL_SAMPLER_2D                  :: GL_Enum(0x8B5E)
GL_SAMPLER_3D                  :: GL_Enum(0x8B5F)
GL_SAMPLER_CUBE                :: GL_Enum(0x8B60)
GL_SAMPLER_2D_SHADOW           :: GL_Enum(0x8B62)
GL_SAMPLER_2D_ARRAY            :: GL_Enum(0x8DC1)
GL_SAMPLER_2D_ARRAY_SHADOW     :: GL_Enum(0x8DC4)
GL_SAMPLER_CUBE_SHADOW         :: GL_Enum(0x8DC5)
GL_INT_SAMPLER_2D              :: GL_Enum(0x8DCA)
GL_INT_SAMPLER_3D              :: GL_Enum(0x8DCB)
GL_INT_SAMPLER_CUBE            :: GL_Enum(0x8DCC)
GL_INT_SAMPLER_2D_ARRAY        :: GL_Enum(0x8DCF)
GL_UNSIGNED_INT_SAMPLER_2D     :: GL_Enum(0x8DD2)
GL_UNSIGNED_INT_SAMPLER_3D     :: GL_Enum(0x8DD3)
GL_UNSIGNED_INT_SAMPLER_CUBE   :: GL_Enum(0x8DD4)
GL_UNSIGNED_INT_SAMPLER_2D_ARRAY :: GL_Enum(0x8DD7)

GL_INTERLEAVED_ATTRIBS :: GL_Enum(0x8C8C)
GL_SEPARATE_ATTRIBS    :: GL_Enum(0x8C8D)

GL_ANY_SAMPLES_PASSED                      :: GL_Enum(0x8C2F)
GL_ANY_SAMPLES_PASSED_CONSERVATIVE         :: GL_Enum(0x8D6A)
GL_TRANSFORM_FEEDBACK_PRIMITIVES_WRITTEN   :: GL_Enum(0x8C88)
GL_TIME_ELAPSED                            :: GL_Enum(0x88BF)
GL_GPU_DISJOINT_EXT                        :: GL_Enum(0x8FBB)
GL_QUERY_RESULT                            :: GL_Enum(0x8866)
GL_QUERY_RESULT_AVAILABLE                  :: GL_Enum(0x8867)

GL_SYNC_GPU_COMMANDS_COMPLETE :: GL_Enum(0x9117)
GL_SYNC_FLUSH_COMMANDS_BIT    :: u32(0x00000001)
GL_ALREADY_SIGNALED           :: GL_Enum(0x911A)
GL_TIMEOUT_EXPIRED            :: GL_Enum(0x911B)
GL_CONDITION_SATISFIED        :: GL_Enum(0x911C)
GL_WAIT_FAILED                :: GL_Enum(0x911D)

GL_MAX_TEXTURE_SIZE             :: GL_Enum(0x0D33)
GL_MAX_CUBE_MAP_TEXTURE_SIZE    :: GL_Enum(0x851C)
GL_MAX_3D_TEXTURE_SIZE          :: GL_Enum(0x8073)
GL_MAX_ARRAY_TEXTURE_LAYERS     :: GL_Enum(0x88FF)
GL_MAX_RENDERBUFFER_SIZE        :: GL_Enum(0x84E8)
GL_MAX_TEXTURE_IMAGE_UNITS      :: GL_Enum(0x8872)
GL_MAX_COMBINED_TEXTURE_IMAGE_UNITS :: GL_Enum(0x8B4D)
GL_MAX_VERTEX_ATTRIBS           :: GL_Enum(0x8869)
GL_MAX_DRAW_BUFFERS             :: GL_Enum(0x8824)
GL_MAX_COLOR_ATTACHMENTS        :: GL_Enum(0x8CDF)
GL_MAX_UNIFORM_BUFFER_BINDINGS           :: GL_Enum(0x8A2F)
GL_MAX_UNIFORM_BLOCK_SIZE                :: GL_Enum(0x8A30)
GL_UNIFORM_BUFFER_OFFSET_ALIGNMENT       :: GL_Enum(0x8A34)
GL_MAX_SAMPLES                           :: GL_Enum(0x8D57)
GL_MAX_TRANSFORM_FEEDBACK_SEPARATE_ATTRIBS :: GL_Enum(0x8C8B)
GL_MAX_VIEWPORT_DIMS                     :: GL_Enum(0x0D3A)
GL_MAX_VARYING_VECTORS                   :: GL_Enum(0x8DFC)
GL_VENDOR                                :: GL_Enum(0x1F00)
GL_RENDERER                              :: GL_Enum(0x1F01)
GL_VERSION                               :: GL_Enum(0x1F02)
GL_SHADING_LANGUAGE_VERSION              :: GL_Enum(0x8B8C)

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

Attrib_Location_Binding :: struct {
	name:     string,
	location: u32,
}

query_target_to_gl :: proc(t: Query_Target) -> GL_Enum {
	switch t {
	case .Any_Samples_Passed:                    return GL_ANY_SAMPLES_PASSED
	case .Any_Samples_Passed_Conservative:       return GL_ANY_SAMPLES_PASSED_CONSERVATIVE
	case .Transform_Feedback_Primitives_Written: return GL_TRANSFORM_FEEDBACK_PRIMITIVES_WRITTEN
	case .Time_Elapsed:                          return GL_TIME_ELAPSED
	}
	return GL_ANY_SAMPLES_PASSED
}

Format_Info :: struct {
	internal_format: GL_Enum,
	format:          GL_Enum,
	pixel_type:      GL_Enum,
	channels:        i32,
	bytes_per_pixel: i32,
	is_float:        bool,
	is_integer:      bool,
	is_depth:        bool,
	is_stencil:      bool,
	is_compressed:   bool,
}

texture_format_info :: proc(fmt: Texture_Format) -> Format_Info {
	switch fmt {
	case .RGBA8:
		return {GL_RGBA8, GL_RGBA, GL_UNSIGNED_BYTE, 4, 4, false, false, false, false, false}
	case .RGB8:
		return {GL_RGB8, GL_RGB, GL_UNSIGNED_BYTE, 3, 3, false, false, false, false, false}
	case .RG8:
		return {GL_RG8, GL_RG, GL_UNSIGNED_BYTE, 2, 2, false, false, false, false, false}
	case .R8:
		return {GL_R8, GL_RED, GL_UNSIGNED_BYTE, 1, 1, false, false, false, false, false}
	case .SRGB8_Alpha8:
		return {GL_SRGB8_ALPHA8, GL_RGBA, GL_UNSIGNED_BYTE, 4, 4, false, false, false, false, false}
	case .R16F:
		return {GL_R16F, GL_RED, GL_HALF_FLOAT, 1, 2, true, false, false, false, false}
	case .RG16F:
		return {GL_RG16F, GL_RG, GL_HALF_FLOAT, 2, 4, true, false, false, false, false}
	case .RGBA16F:
		return {GL_RGBA16F, GL_RGBA, GL_HALF_FLOAT, 4, 8, true, false, false, false, false}
	case .R32F:
		return {GL_R32F, GL_RED, GL_FLOAT, 1, 4, true, false, false, false, false}
	case .RG32F:
		return {GL_RG32F, GL_RG, GL_FLOAT, 2, 8, true, false, false, false, false}
	case .RGBA32F:
		return {GL_RGBA32F, GL_RGBA, GL_FLOAT, 4, 16, true, false, false, false, false}
	case .R11F_G11F_B10F:
		return {GL_R11F_G11F_B10F, GL_RGB, GL_UNSIGNED_INT_10F_11F_11F_REV, 3, 4, true, false, false, false, false}
	case .R32I:
		return {GL_R32I, GL_RED_INTEGER, GL_INT, 1, 4, false, true, false, false, false}
	case .RG32I:
		return {GL_RG32I, GL_RG_INTEGER, GL_INT, 2, 8, false, true, false, false, false}
	case .RGBA32I:
		return {GL_RGBA32I, GL_RGBA_INTEGER, GL_INT, 4, 16, false, true, false, false, false}
	case .R32UI:
		return {GL_R32UI, GL_RED_INTEGER, GL_UNSIGNED_INT, 1, 4, false, true, false, false, false}
	case .RG32UI:
		return {GL_RG32UI, GL_RG_INTEGER, GL_UNSIGNED_INT, 2, 8, false, true, false, false, false}
	case .RGBA32UI:
		return {GL_RGBA32UI, GL_RGBA_INTEGER, GL_UNSIGNED_INT, 4, 16, false, true, false, false, false}
	case .RGBA8UI:
		return {GL_RGBA8UI, GL_RGBA_INTEGER, GL_UNSIGNED_BYTE, 4, 4, false, true, false, false, false}
	case .RGBA16UI:
		return {GL_RGBA16UI, GL_RGBA_INTEGER, GL_UNSIGNED_SHORT, 4, 8, false, true, false, false, false}
	case .Depth16:
		return {GL_DEPTH_COMPONENT16, GL_DEPTH_COMPONENT, GL_UNSIGNED_SHORT, 1, 2, false, false, true, false, false}
	case .Depth24:
		return {GL_DEPTH_COMPONENT24, GL_DEPTH_COMPONENT, GL_UNSIGNED_INT, 1, 4, false, false, true, false, false}
	case .Depth32F:
		return {GL_DEPTH_COMPONENT32F, GL_DEPTH_COMPONENT, GL_FLOAT, 1, 4, true, false, true, false, false}
	case .Depth24_Stencil8:
		return {GL_DEPTH24_STENCIL8, GL_DEPTH_STENCIL, GL_UNSIGNED_INT_24_8, 1, 4, false, false, true, true, false}
	case .Stencil8:
		return {GL_STENCIL_INDEX8, GL_STENCIL_INDEX, GL_UNSIGNED_BYTE, 1, 1, false, false, false, true, false}
	case .ETC2_RGB8:
		return {GL_COMPRESSED_RGB8_ETC2, GL_RGB, GL_UNSIGNED_BYTE, 3, 1, false, false, false, false, true}
	case .ETC2_RGBA8:
		return {GL_COMPRESSED_RGBA8_ETC2_EAC, GL_RGBA, GL_UNSIGNED_BYTE, 4, 1, false, false, false, false, true}
	case .BC1_RGB:
		return {GL_COMPRESSED_RGB_S3TC_DXT1_EXT, GL_RGB, GL_UNSIGNED_BYTE, 3, 1, false, false, false, false, true}
	case .BC1_RGBA:
		return {GL_COMPRESSED_RGBA_S3TC_DXT1_EXT, GL_RGBA, GL_UNSIGNED_BYTE, 4, 1, false, false, false, false, true}
	case .BC3_RGBA:
		return {GL_COMPRESSED_RGBA_S3TC_DXT5_EXT, GL_RGBA, GL_UNSIGNED_BYTE, 4, 1, false, false, false, false, true}
	case .ASTC_4x4:
		return {GL_COMPRESSED_RGBA_ASTC_4x4_KHR, GL_RGBA, GL_UNSIGNED_BYTE, 4, 1, false, false, false, false, true}
	}
	return {GL_RGBA8, GL_RGBA, GL_UNSIGNED_BYTE, 4, 4, false, false, false, false, false}
}

primitive_to_gl :: proc(p: Primitive) -> GL_Enum {
	switch p {
	case .Triangles:      return GL_TRIANGLES
	case .Triangle_Strip: return GL_TRIANGLE_STRIP
	case .Triangle_Fan:   return GL_TRIANGLE_FAN
	case .Lines:          return GL_LINES
	case .Line_Strip:     return GL_LINE_STRIP
	case .Line_Loop:      return GL_LINE_LOOP
	case .Points:         return GL_POINTS
	}
	return GL_TRIANGLES
}

buffer_target_to_gl :: proc(t: Buffer_Target) -> GL_Enum {
	switch t {
	case .Array:              return GL_ARRAY_BUFFER
	case .Element_Array:      return GL_ELEMENT_ARRAY_BUFFER
	case .Uniform:            return GL_UNIFORM_BUFFER
	case .Transform_Feedback: return GL_TRANSFORM_FEEDBACK_BUFFER
	case .Copy_Read:          return GL_COPY_READ_BUFFER
	case .Copy_Write:         return GL_COPY_WRITE_BUFFER
	case .Pixel_Pack:         return GL_PIXEL_PACK_BUFFER
	case .Pixel_Unpack:       return GL_PIXEL_UNPACK_BUFFER
	}
	return GL_ARRAY_BUFFER
}

buffer_usage_to_gl :: proc(u: Buffer_Usage) -> GL_Enum {
	switch u {
	case .Static_Draw:  return GL_STATIC_DRAW
	case .Dynamic_Draw: return GL_DYNAMIC_DRAW
	case .Stream_Draw:  return GL_STREAM_DRAW
	case .Static_Read:  return GL_STATIC_READ
	case .Dynamic_Read: return GL_DYNAMIC_READ
	case .Stream_Read:  return GL_STREAM_READ
	case .Static_Copy:  return GL_STATIC_COPY
	case .Dynamic_Copy: return GL_DYNAMIC_COPY
	case .Stream_Copy:  return GL_STREAM_COPY
	}
	return GL_STATIC_DRAW
}

data_type_to_gl :: proc(t: Data_Type) -> GL_Enum {
	switch t {
	case .F32: return GL_FLOAT
	case .F16: return GL_HALF_FLOAT
	case .I8:  return GL_BYTE
	case .U8:  return GL_UNSIGNED_BYTE
	case .I16: return GL_SHORT
	case .U16: return GL_UNSIGNED_SHORT
	case .I32: return GL_INT
	case .U32: return GL_UNSIGNED_INT
	}
	return GL_FLOAT
}

data_type_size :: proc(t: Data_Type) -> int {
	switch t {
	case .I8, .U8:        return 1
	case .F16, .I16, .U16: return 2
	case .F32, .I32, .U32: return 4
	}
	return 4
}

index_type_to_gl :: proc(t: Index_Type) -> GL_Enum {
	switch t {
	case .U8:  return GL_UNSIGNED_BYTE
	case .U16: return GL_UNSIGNED_SHORT
	case .U32: return GL_UNSIGNED_INT
	}
	return GL_UNSIGNED_SHORT
}

index_type_size :: proc(t: Index_Type) -> int {
	switch t {
	case .U8:  return 1
	case .U16: return 2
	case .U32: return 4
	}
	return 2
}

texture_target_to_gl :: proc(t: Texture_Target) -> GL_Enum {
	switch t {
	case .Tex_2D:       return GL_TEXTURE_2D
	case .Tex_Cube:     return GL_TEXTURE_CUBE_MAP
	case .Tex_2D_Array: return GL_TEXTURE_2D_ARRAY
	case .Tex_3D:       return GL_TEXTURE_3D
	}
	return GL_TEXTURE_2D
}

filter_to_gl :: proc(f: Filter_Mode) -> i32 {
	switch f {
	case .Nearest:                return i32(GL_NEAREST)
	case .Linear:                 return i32(GL_LINEAR)
	case .Nearest_Mipmap_Nearest: return i32(GL_NEAREST_MIPMAP_NEAREST)
	case .Linear_Mipmap_Nearest:  return i32(GL_LINEAR_MIPMAP_NEAREST)
	case .Nearest_Mipmap_Linear:  return i32(GL_NEAREST_MIPMAP_LINEAR)
	case .Linear_Mipmap_Linear:   return i32(GL_LINEAR_MIPMAP_LINEAR)
	}
	return i32(GL_NEAREST)
}

mag_filter_to_gl :: proc(f: Filter_Mode) -> i32 {
	switch f {
	case .Nearest, .Nearest_Mipmap_Nearest, .Nearest_Mipmap_Linear:
		return i32(GL_NEAREST)
	case .Linear, .Linear_Mipmap_Nearest, .Linear_Mipmap_Linear:
		return i32(GL_LINEAR)
	}
	return i32(GL_NEAREST)
}

wrap_to_gl :: proc(w: Wrap_Mode) -> i32 {
	switch w {
	case .Clamp_To_Edge:   return i32(GL_CLAMP_TO_EDGE)
	case .Repeat:          return i32(GL_REPEAT)
	case .Mirrored_Repeat: return i32(GL_MIRRORED_REPEAT)
	}
	return i32(GL_CLAMP_TO_EDGE)
}

compare_to_gl :: proc(c: Compare_Func) -> GL_Enum {
	switch c {
	case .Less:      return GL_LESS
	case .Lequal:    return GL_LEQUAL
	case .Greater:   return GL_GREATER
	case .Gequal:    return GL_GEQUAL
	case .Equal:     return GL_EQUAL
	case .Not_Equal: return GL_NOTEQUAL
	case .Never:     return GL_NEVER
	case .Always:    return GL_ALWAYS
	}
	return GL_LESS
}

blend_factor_to_gl :: proc(f: Blend_Factor) -> GL_Enum {
	switch f {
	case .Zero:                     return GL_ZERO
	case .One:                      return GL_ONE
	case .Src_Color:                return GL_SRC_COLOR
	case .One_Minus_Src_Color:      return GL_ONE_MINUS_SRC_COLOR
	case .Dst_Color:                return GL_DST_COLOR
	case .One_Minus_Dst_Color:      return GL_ONE_MINUS_DST_COLOR
	case .Src_Alpha:                return GL_SRC_ALPHA
	case .One_Minus_Src_Alpha:      return GL_ONE_MINUS_SRC_ALPHA
	case .Dst_Alpha:                return GL_DST_ALPHA
	case .One_Minus_Dst_Alpha:      return GL_ONE_MINUS_DST_ALPHA
	case .Constant_Color:           return GL_CONSTANT_COLOR
	case .One_Minus_Constant_Color: return GL_ONE_MINUS_CONSTANT_COLOR
	case .Constant_Alpha:           return GL_CONSTANT_ALPHA
	case .One_Minus_Constant_Alpha: return GL_ONE_MINUS_CONSTANT_ALPHA
	case .Src_Alpha_Saturate:       return GL_SRC_ALPHA_SATURATE
	}
	return GL_ONE
}

blend_eq_to_gl :: proc(e: Blend_Equation) -> GL_Enum {
	switch e {
	case .Add:              return GL_FUNC_ADD
	case .Subtract:         return GL_FUNC_SUBTRACT
	case .Reverse_Subtract: return GL_FUNC_REVERSE_SUBTRACT
	case .Min:              return GL_MIN
	case .Max:              return GL_MAX
	}
	return GL_FUNC_ADD
}

stencil_op_to_gl :: proc(op: Stencil_Op) -> GL_Enum {
	switch op {
	case .Keep:      return GL_KEEP
	case .Zero:      return GL_ZERO
	case .Replace:   return GL_REPLACE
	case .Incr:      return GL_INCR
	case .Incr_Wrap: return GL_INCR_WRAP
	case .Decr:      return GL_DECR
	case .Decr_Wrap: return GL_DECR_WRAP
	case .Invert:    return GL_INVERT
	}
	return GL_KEEP
}

cull_face_to_gl :: proc(f: Cull_Face) -> GL_Enum {
	switch f {
	case .Back:           return GL_BACK
	case .Front:          return GL_FRONT
	case .Front_And_Back: return GL_FRONT_AND_BACK
	}
	return GL_BACK
}

front_face_to_gl :: proc(f: Front_Face) -> GL_Enum {
	switch f {
	case .CCW: return GL_CCW
	case .CW:  return GL_CW
	}
	return GL_CCW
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
	Texture_Handle,
	Framebuffer_Handle,
	Framebuffer_Cube_Handle,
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
	draw_calls:             u64,
	state_changes:          u64,
	buffer_bytes:           int,
	texture_bytes:          int,
	renderbuffer_bytes:     int,
	warning_count:          u64,
	error_count:            u64,
}

Command_Stats :: struct {
	draw_count:  u64,
	cpu_time_ns: i64,
	gpu_time_ns: u64,
	gpu_samples: u64,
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
	clear_color:        Maybe([4]f32),
	clear_color_i32:    Maybe([4]i32),
	clear_color_u32:    Maybe([4]u32),
	clear_depth:        Maybe(f32),
	clear_stencil:      Maybe(i32),
	resolve_fbo:        Framebuffer_Handle,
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
