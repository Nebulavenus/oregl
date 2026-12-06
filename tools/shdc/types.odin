package shdc

GLSL_Base_Kind :: enum {
	Unknown,
	Float,
	Int,
	Uint,
	Bool,
	Vec2,
	Vec3,
	Vec4,
	IVec2,
	IVec3,
	IVec4,
	UVec2,
	UVec3,
	UVec4,
	BVec2,
	BVec3,
	BVec4,
	Mat2,
	Mat3,
	Mat4,
	Mat2x3,
	Mat3x2,
	Mat2x4,
	Mat4x2,
	Mat3x4,
	Mat4x3,
	Sampler,
	Struct,
}

GLSL_Type :: struct {
	kind:      GLSL_Base_Kind,
	glsl_name: string,
	array_len: int,
}

GLSL_Field :: struct {
	name: string,
	type: GLSL_Type,
}

GLSL_Struct :: struct {
	name:        string,
	fields:      [dynamic]GLSL_Field,
	source_file: string,
}

GLSL_UBO :: struct {
	block_name:    string,
	instance_name: string,
	fields:        [dynamic]GLSL_Field,
	source_file:   string,
}

GLSL_Uniform :: struct {
	name:       string,
	type:       GLSL_Type,
	is_sampler: bool,
}

GLSL_Attr :: struct {
	name:     string,
	type:     GLSL_Type,
	location: int,
}

GLSL_Output :: struct {
	name: string,
	type: GLSL_Type,
}

Shader_Stage :: enum {
	Include,
	Vertex,
	Fragment,
}

Parsed_Shader :: struct {
	file_name: string,
	rel_path:  string,
	stem:      string,
	stage:     Shader_Stage,
	constants: map[string]int,
	structs:   [dynamic]GLSL_Struct,
	ubos:      [dynamic]GLSL_UBO,
	uniforms:  [dynamic]GLSL_Uniform,
	attrs:     [dynamic]GLSL_Attr,
	outputs:   [dynamic]GLSL_Output,
}

Std140_Field :: struct {
	name:       string,
	glsl_name:  string,
	odin_type:  string,
	offset:     int,
	size:       int,
	is_pad:     bool,
}

Std140_Layout :: struct {
	glsl_name:  string,
	odin_name:  string,
	is_ubo:     bool,
	align:      int,
	size:       int,
	fields:     [dynamic]Std140_Field,
}

Manifest_Link :: struct {
	name:    string,
	vert:    string,
	frag:    string,
	defines: [dynamic]string,
}

Manifest_TF :: struct {
	name: string,
	vert: string,
}

Manifest :: struct {
	pkg:          string,
	out:          string,
	oregl_import: string,
	defines:      [dynamic]string,
	links:        [dynamic]Manifest_Link,
	tf_shaders:   [dynamic]Manifest_TF,
}

Reflected_Program :: struct {
	name:      string,
	vert_file: string,
	frag_file: string,
	is_tf:     bool,
	attrs:     [dynamic]GLSL_Attr,
	outputs:   [dynamic]GLSL_Output,
	uniforms:  [dynamic]GLSL_Uniform,
	ubos:      [dynamic]string,
}

Shader_Module :: struct {
	shader_dir:     string,
	rel_shader_dir: string,
	pkg:            string,
	out_path:       string,
	oregl_import:   string,
	includes:       [dynamic]Parsed_Shader,
	verts:          [dynamic]Parsed_Shader,
	frags:          [dynamic]Parsed_Shader,
	structs:         [dynamic]GLSL_Struct,
	ubos:            [dynamic]GLSL_UBO,
	layouts:         [dynamic]Std140_Layout,
	uniform_structs: [dynamic]string,
	programs:        [dynamic]Reflected_Program,
}
