package shdc

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "core:testing"
import "core:time"

@(test)
test_shdc_std140_layout_and_padding :: proc(t: ^testing.T) {
	alloc := context.allocator
	src := `#version 300 es
#define COUNT (2 + 2)
const int EXTRA = COUNT * 2;

struct Inner {
	float a;
	vec3 b;
	float c;
};

layout(std140) uniform TrickyBlock {
	float s0;
	vec3 v3;
	float s1;
	vec2 v2;
	bool flag;
	mat2 m2;
	mat3 m3;
	mat4 m4;
	float arr_f[COUNT];
	Inner items[2];
};

uniform sampler2D u_tex;
uniform float map;
void main() {}
`
	ps, err_msg, ok := parse_glsl_source(src, "shaders/tricky.frag", "tricky.frag", .Fragment, ".", alloc)
	testing.expect(t, ok, err_msg)
	if !ok {
		delete(err_msg, alloc)
		return
	}
	defer parsed_shader_destroy(&ps, alloc)

	testing.expect_value(t, ps.constants["COUNT"], 4)
	testing.expect_value(t, ps.constants["EXTRA"], 8)
	testing.expect_value(t, len(ps.structs), 1)
	testing.expect_value(t, len(ps.ubos), 1)
	testing.expect_value(t, len(ps.uniforms), 2)

	layouts := make([dynamic]Std140_Layout, alloc)
	defer {
		for &l in layouts {
			std140_layout_destroy(&l, alloc)
		}
		delete(layouts)
	}

	inner_l, ierr, iok := compute_std140_layout("Inner", "Inner_Std140", false, ps.structs[0].fields[:], layouts[:], alloc)
	testing.expect(t, iok, ierr)
	if !iok {
		delete(ierr, alloc)
		return
	}
	append(&layouts, inner_l)

	testing.expect_value(t, inner_l.align, 16)
	testing.expect_value(t, inner_l.size, 32)
	inner_offsets := make(map[string]int, 8, alloc)
	defer delete(inner_offsets)
	for f in inner_l.fields {
		if !f.is_pad {
			inner_offsets[f.name] = f.offset
		}
	}
	testing.expect_value(t, inner_offsets["a"], 0)
	testing.expect_value(t, inner_offsets["b"], 16)
	testing.expect_value(t, inner_offsets["c"], 28)

	ubo_l, uerr, uok := compute_std140_layout("TrickyBlock", "TrickyBlock_UBO", true, ps.ubos[0].fields[:], layouts[:], alloc)
	testing.expect(t, uok, uerr)
	if !uok {
		delete(uerr, alloc)
		return
	}
	append(&layouts, ubo_l)

	ubo_offsets := make(map[string]int, 16, alloc)
	ubo_types := make(map[string]string, 16, alloc)
	defer delete(ubo_offsets)
	defer delete(ubo_types)
	for f in ubo_l.fields {
		if !f.is_pad {
			ubo_offsets[f.name] = f.offset
			ubo_types[f.name] = f.odin_type
		}
	}

	testing.expect_value(t, ubo_offsets["s0"], 0)
	testing.expect_value(t, ubo_offsets["v3"], 16)
	testing.expect_value(t, ubo_offsets["s1"], 28)
	testing.expect_value(t, ubo_offsets["v2"], 32)
	testing.expect_value(t, ubo_offsets["flag"], 40)
	testing.expect_value(t, ubo_types["flag"], "b32")
	testing.expect_value(t, ubo_offsets["m2"], 48)
	testing.expect_value(t, ubo_types["m2"], "[2][4]f32")
	testing.expect_value(t, ubo_offsets["m3"], 80)
	testing.expect_value(t, ubo_types["m3"], "[3][4]f32")
	testing.expect_value(t, ubo_offsets["m4"], 128)
	testing.expect_value(t, ubo_types["m4"], "matrix[4, 4]f32")
	testing.expect_value(t, ubo_offsets["arr_f"], 192)
	testing.expect_value(t, ubo_types["arr_f"], "[4][4]f32")
	testing.expect_value(t, ubo_offsets["items"], 256)
	testing.expect_value(t, ubo_types["items"], "[2]Inner_Std140")
	testing.expect_value(t, ubo_l.size, 320)
}

@(test)
test_shdc_module_codegen_and_conflict_detection :: proc(t: ^testing.T) {
	alloc := context.allocator
	tdir, td_err := os.temp_dir(alloc)
	testing.expect(t, td_err == nil)
	defer delete(tdir, alloc)

	root := fmt.aprintf("%s/oregl_shdc_test_%d", tdir, time.now()._nsec, allocator = alloc)
	defer delete(root, alloc)
	sdir, _ := filepath.join({root, "shaders"}, alloc)
	defer delete(sdir, alloc)
	testing.expect(t, os.make_directory(root) == nil)
	defer os.remove(root)
	testing.expect(t, os.make_directory(sdir) == nil)
	defer os.remove(sdir)

	inc_path, _ := filepath.join({sdir, "common.glsl"}, alloc)
	vert_path, _ := filepath.join({sdir, "tri.vert"}, alloc)
	frag_path, _ := filepath.join({sdir, "tri.frag"}, alloc)
	tf_path, _ := filepath.join({sdir, "tf.vert"}, alloc)
	manifest_path, _ := filepath.join({sdir, "shaders.json"}, alloc)
	defer delete(inc_path, alloc)
	defer delete(vert_path, alloc)
	defer delete(frag_path, alloc)
	defer delete(tf_path, alloc)
	defer delete(manifest_path, alloc)
	defer os.remove(inc_path)
	defer os.remove(vert_path)
	defer os.remove(frag_path)
	defer os.remove(tf_path)
	defer os.remove(manifest_path)

	inc_src := "#define MAX_N 4\nstruct Light { vec3 pos; float intensity; };\n"
	vert_src := `#version 300 es
#include "common.glsl"
layout(location = 0) in vec3 a_pos;
layout(location = 1) in vec2 a_uv;
layout(std140) uniform SceneBlock {
	mat4 mvp;
	Light lights[MAX_N];
};
out vec2 v_uv;
void main() { v_uv = a_uv; gl_Position = mvp * vec4(a_pos, 1.0); }
`
	frag_src := `#version 300 es
precision highp float;
in vec2 v_uv;
uniform sampler2D u_albedo;
uniform float map;
out vec4 o;
void main() { o = texture(u_albedo, v_uv) * map; }
`
	tf_src := `#version 300 es
layout(location = 0) in vec2 a_in;
uniform float u_dt;
out vec2 v_out;
out float v_age;
void main() { v_out = a_in + vec2(u_dt); v_age = u_dt; }
`
	manifest_src := `{
  "package": "demo_pkg",
  "out": "../shaders_gen.odin",
  "oregl_import": "../../oregl",
  "links": [
    { "name": "tri", "vert": "tri.vert", "frag": "tri.frag" }
  ]
}`

	testing.expect(t, os.write_entire_file_from_string(inc_path, inc_src) == nil)
	testing.expect(t, os.write_entire_file_from_string(vert_path, vert_src) == nil)
	testing.expect(t, os.write_entire_file_from_string(frag_path, frag_src) == nil)
	testing.expect(t, os.write_entire_file_from_string(tf_path, tf_src) == nil)
	testing.expect(t, os.write_entire_file_from_string(manifest_path, manifest_src) == nil)

	mod, err_msg, ok := load_shader_module(sdir, "", "", "", alloc)
	testing.expect(t, ok, err_msg)
	if !ok {
		delete(err_msg, alloc)
		return
	}
	defer shader_module_destroy(&mod, alloc)

	code := generate_odin_code(&mod, alloc)
	defer delete(code, alloc)

	testing.expect(t, strings.contains(code, "package demo_pkg"))
	testing.expect(t, strings.contains(code, "shdc_register_includes :: proc(ctx: ^oregl.Context) -> bool"))
	testing.expect(t, strings.contains(code, "Light_Std140 :: struct #align(16)"))
	testing.expect(t, strings.contains(code, "#assert(size_of(Light_Std140) == 16)"))
	testing.expect(t, strings.contains(code, "UB_SCENE_BLOCK :: \"SceneBlock\""))
	testing.expect(t, strings.contains(code, "SceneBlock_UBO :: struct #align(16)"))
	testing.expect(t, strings.contains(code, "lights: [4]Light_Std140,"))
	testing.expect(t, strings.contains(code, "#assert(size_of(SceneBlock_UBO) == 128)"))
	testing.expect(t, strings.contains(code, "ATTR_TRI_A_POS :: i32(0)"))
	testing.expect(t, strings.contains(code, "ATTR_TRI_A_UV :: i32(1)"))
	testing.expect(t, strings.contains(code, "U_TRI_U_ALBEDO :: \"u_albedo\""))
	testing.expect(t, strings.contains(code, "U_TRI_MAP :: \"map\""))
	testing.expect(t, strings.contains(code, "u_albedo: Maybe(oregl.Sampled_Texture),"))
	testing.expect(t, strings.contains(code, "map_: Maybe(f32),"))
	testing.expect(t, strings.contains(code, "oregl.uniform_sampler(\"u_albedo\", v)"))
	testing.expect(t, strings.contains(code, "{name = \"map\", value = v}"))
	testing.expect(t, strings.contains(code, "TF_TF_VARYINGS :: [2]string{\"v_out\", \"v_age\"}"))
	testing.expect(t, strings.contains(code, "U_TF_U_DT :: \"u_dt\""))
	testing.expect(t, strings.contains(code, "shdc_watch_tri :: proc{shdc_watch_tri_cmd, shdc_watch_tri_scatter}"))
	testing.expect(t, !strings.contains(code, "//"))

	bad_frag := `#version 300 es
precision highp float;
layout(std140) uniform SceneBlock {
	vec4 mismatched_field;
};
out vec4 o;
void main() { o = mismatched_field; }
`
	testing.expect(t, os.write_entire_file_from_string(frag_path, bad_frag) == nil)
	_, conflict_err, conflict_ok := load_shader_module(sdir, "", "", "", alloc)
	testing.expect(t, !conflict_ok)
	testing.expect(t, strings.contains(conflict_err, "conflicting GLSL UBO 'SceneBlock'"))
	delete(conflict_err, alloc)
}

@(test)
test_shdc_edge_cases_and_uniform_flattening :: proc(t: ^testing.T) {
	alloc := context.allocator
	testing.expect(t, same_text_ignoring_crlf("a\r\nb\r\n", "a\nb\n"))
	testing.expect(t, !same_text_ignoring_crlf("a\r\nc\r\n", "a\nb\n"))

	tdir, td_err := os.temp_dir(alloc)
	testing.expect(t, td_err == nil)
	defer delete(tdir, alloc)

	root := fmt.aprintf("%s/oregl_shdc_edge_%d", tdir, time.now()._nsec, allocator = alloc)
	defer delete(root, alloc)
	sdir, _ := filepath.join({root, "shaders"}, alloc)
	defer delete(sdir, alloc)
	testing.expect(t, os.make_directory(root) == nil)
	defer os.remove(root)
	testing.expect(t, os.make_directory(sdir) == nil)
	defer os.remove(sdir)

	auto_v, _ := filepath.join({sdir, "auto_mesh.vert"}, alloc)
	auto_f, _ := filepath.join({sdir, "auto_mesh.frag"}, alloc)
	tf_v, _ := filepath.join({sdir, "sim_tf.vert"}, alloc)
	mpath, _ := filepath.join({sdir, "shaders.json"}, alloc)
	defer delete(auto_v, alloc)
	defer delete(auto_f, alloc)
	defer delete(tf_v, alloc)
	defer delete(mpath, alloc)
	defer os.remove(auto_v)
	defer os.remove(auto_f)
	defer os.remove(tf_v)
	defer os.remove(mpath)

	auto_vert_src := `#version 300 es
# define LOC_POS (10 % 6 - 4)
#define SHIFT_N (1 << 1)
layout(location = LOC_POS) in vec3 a_pos;
layout(std140) uniform PadBlock {
	float _pad0;
	vec3 dir;
	vec4 items[MANIFEST_N];
};
uniform mat4x3 u_bones[SHIFT_N];
uniform bvec3 u_flags[2];
void helper(in vec3 a, out vec3 b) { b = a; }
out vec3 v_pos;
void main() {
	vec3 tmp;
	helper(a_pos, tmp);
	v_pos = tmp + dir + items[0].xyz;
	gl_Position = vec4(u_bones[0] * vec4(v_pos, 1.0), 1.0);
}
`
	auto_frag_src := `#version 300 es
precision highp float;
struct Material {
	vec3 albedo;
	sampler2D tex;
};
struct PointLight {
	vec3 pos;
	float power;
};
in vec3 v_pos;
uniform sampler2D u_maps[2];
uniform Material u_mat;
uniform PointLight u_lights[2];
out vec4 o;
void main() {
	o = vec4(u_mat.albedo + u_lights[0].pos + v_pos, 1.0) * texture(u_mat.tex, vec2(0.0)) * texture(u_maps[0], vec2(0.0));
}
`
	tf_src := `#version 300 es
layout(location = 0) in vec2 a_p;
void advect(in vec2 p, out vec2 leaked_param) { leaked_param = p; }
out vec2 v_a, v_b;
void main() {
	vec2 q;
	advect(a_p, q);
	v_a = q;
	v_b = a_p;
}
`
	manifest_src := `{
  "package": "edge_pkg",
  "out": "../shaders_gen.odin",
  "oregl_import": "../../oregl",
  "defines": ["MANIFEST_N=3"]
}`

	testing.expect(t, os.write_entire_file_from_string(auto_v, auto_vert_src) == nil)
	testing.expect(t, os.write_entire_file_from_string(auto_f, auto_frag_src) == nil)
	testing.expect(t, os.write_entire_file_from_string(tf_v, tf_src) == nil)
	testing.expect(t, os.write_entire_file_from_string(mpath, manifest_src) == nil)

	mod, err_msg, ok := load_shader_module(sdir, "", "", "", alloc)
	testing.expect(t, ok, err_msg)
	if !ok {
		delete(err_msg, alloc)
		return
	}
	defer shader_module_destroy(&mod, alloc)

	code := generate_odin_code(&mod, alloc)
	defer delete(code, alloc)

	testing.expect(t, strings.contains(code, "_pad0: f32,"))
	testing.expect(t, strings.contains(code, "_pad1: [3]u32,"))
	testing.expect(t, strings.contains(code, "items: [3][4]f32,"))
	testing.expect(t, strings.contains(code, "ATTR_AUTO_MESH_A_POS :: i32(0)"))
	testing.expect(t, strings.contains(code, "Material_Uniforms :: struct {"))
	testing.expect(t, strings.contains(code, "PointLight_Uniforms :: struct {"))
	testing.expect(t, strings.contains(code, "u_bones: Maybe([]matrix[3, 4]f32),"))
	testing.expect(t, strings.contains(code, "u_flags: Maybe([][3]bool),"))
	testing.expect(t, strings.contains(code, "u_maps: [2]Maybe(oregl.Sampled_Texture),"))
	testing.expect(t, strings.contains(code, "u_mat: Material_Uniforms,"))
	testing.expect(t, strings.contains(code, "u_lights: [2]PointLight_Uniforms,"))
	testing.expect(t, strings.contains(code, "oregl.uniform_sampler(\"u_maps[0]\", v)"))
	testing.expect(t, strings.contains(code, "oregl.uniform_sampler(\"u_maps[1]\", v)"))
	testing.expect(t, strings.contains(code, "{name = \"u_mat.albedo\", value = v}"))
	testing.expect(t, strings.contains(code, "oregl.uniform_sampler(\"u_mat.tex\", v)"))
	testing.expect(t, strings.contains(code, "{name = \"u_lights[0].pos\", value = v}"))
	testing.expect(t, strings.contains(code, "{name = \"u_lights[1].power\", value = v}"))
	testing.expect(t, strings.contains(code, "TF_SIM_TF_VARYINGS :: [2]string{\"v_a\", \"v_b\"}"))
	testing.expect(t, !strings.contains(code, "leaked_param"))
	testing.expect(t, !strings.contains(code, "//"))

	bad_shared := `#version 300 es
precision highp float;
layout(shared) uniform BadBlock { vec4 x; };
out vec4 o;
void main() { o = x; }
`
	testing.expect(t, os.write_entire_file_from_string(auto_f, bad_shared) == nil)
	_, sh_err, sh_ok := load_shader_module(sdir, "", "", "", alloc)
	testing.expect(t, !sh_ok)
	testing.expect(t, strings.contains(sh_err, "unsupported layout(shared)"))
	delete(sh_err, alloc)

	bad_unknown := `#version 300 es
precision highp float;
uniform MissingStruct u_bad;
out vec4 o;
void main() { o = vec4(1.0); }
`
	testing.expect(t, os.write_entire_file_from_string(auto_f, bad_unknown) == nil)
	_, unk_err, unk_ok := load_shader_module(sdir, "", "", "", alloc)
	testing.expect(t, !unk_ok)
	testing.expect(t, strings.contains(unk_err, "MissingStruct"))
	delete(unk_err, alloc)
}

@(test)
test_shdc_discovery_and_external_import :: proc(t: ^testing.T) {
	alloc := context.allocator
	tdir, td_err := os.temp_dir(alloc)
	testing.expect(t, td_err == nil)
	defer delete(tdir, alloc)

	root := fmt.aprintf("%s/oregl_shdc_disc_%d", tdir, time.now()._nsec, allocator = alloc)
	defer delete(root, alloc)
	testing.expect(t, os.make_directory(root) == nil)
	defer os.remove(root)

	sub_dirs := [4]string{"src", ".git", "build", "ref"}
	created_parents := make([dynamic]string, alloc)
	created_sdirs := make([dynamic]string, alloc)
	created_files := make([dynamic]string, alloc)
	defer {
		for f in created_files {
			os.remove(f)
			delete(f, alloc)
		}
		delete(created_files)
		for d in created_sdirs {
			os.remove(d)
			delete(d, alloc)
		}
		delete(created_sdirs)
		for d in created_parents {
			os.remove(d)
			delete(d, alloc)
		}
		delete(created_parents)
	}

	for sub in sub_dirs {
		parent, _ := filepath.join({root, sub}, alloc)
		sdir, _ := filepath.join({parent, "shaders"}, alloc)
		manifest, _ := filepath.join({sdir, "shaders.json"}, alloc)
		testing.expect(t, os.make_directory(parent) == nil)
		append(&created_parents, parent)
		testing.expect(t, os.make_directory(sdir) == nil)
		append(&created_sdirs, sdir)
		manifest_body := sub == "src" ? `{"links":[{"name":"simple","vert":"@fullscreen","frag":"simple.frag"}]}` : "{}"
		testing.expect(t, os.write_entire_file_from_string(manifest, manifest_body) == nil)
		append(&created_files, manifest)
	}

	src_frag, _ := filepath.join({root, "src", "shaders", "simple.frag"}, alloc)
	testing.expect(t, os.write_entire_file_from_string(src_frag, "#version 300 es\nprecision highp float;\nout vec4 o;\nvoid main(){ o = vec4(1.0); }\n") == nil)
	append(&created_files, src_frag)

	found := make([dynamic]string, alloc)
	defer {
		for d in found {
			delete(d, alloc)
		}
		delete(found)
	}
	discover_shader_dirs_rec(root, &found, alloc)
	testing.expect_value(t, len(found), 1)
	if len(found) == 1 {
		testing.expect(t, strings.has_suffix(found[0], "/src/shaders"))
		mod, err_msg, ok := load_shader_module(found[0], "ext_pkg", "", "shared:oregl/oregl", alloc)
		testing.expect(t, ok, err_msg)
		if !ok {
			delete(err_msg, alloc)
			return
		}
		defer shader_module_destroy(&mod, alloc)
		code := generate_odin_code(&mod, alloc)
		defer delete(code, alloc)
		testing.expect(t, strings.contains(code, "package ext_pkg"))
		testing.expect(t, strings.contains(code, `import oregl "shared:oregl/oregl"`))
	}
}
