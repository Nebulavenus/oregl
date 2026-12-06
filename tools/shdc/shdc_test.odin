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
	testing.expect(t, strings.contains(code, "shdc_watch_tri :: proc(cmd: oregl.Command_Handle)"))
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
