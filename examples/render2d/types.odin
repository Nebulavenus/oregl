package render2d

INTERNAL_W      :: 320
INTERNAL_H      :: 180
FLUID_W         :: 160
FLUID_H         :: 90
BLOOM_W         :: 160
BLOOM_H         :: 90
BLOOM_HALF_W    :: 80
BLOOM_HALF_H    :: 45
TILE_SIZE       :: 8
ATLAS_W         :: 512
ATLAS_H         :: 512
RC_ATLAS_W      :: 640
RC_ATLAS_H      :: 384
RC_CASCADES     :: 5
SHADOW_MIPS     :: 5
DEFAULT_WIN_W   :: 1280
DEFAULT_WIN_H   :: 720
MIN_WIN_W       :: INTERNAL_W
MIN_WIN_H       :: INTERNAL_H
MAX_WIN_DIM     :: 3840

MAX_SPRITES     :: 4096
MAX_LIGHTS      :: 256
MAX_IMPULSES    :: 64
MAX_WATER_POOLS :: 16

SIM_FIXED_DT    :: f32(1.0 / 60.0)
MAX_FRAME_DT    :: f32(0.10)
MAX_SIM_STEPS   :: 6
MAX_FLUID_STEPS :: 2

Lighting_Mode :: enum u32 {
	Raymarch_28,
	JFA_SDF,
	Radiance_Cascades,
	Generic_Raymarch,
}

Inspect_Pass :: enum u32 {
	Fluid_Velocity,
	Fluid_Density,
	Scene_Albedo,
	Scene_Emissive,
	Scene_Normal,
	Scene_Occluder,
	Shadow_Map,
	JFA_SDF,
	Lighting_2D,
	Lit_Composite,
	Water_Reflect,
	Bloom_Pyramid,
	Final_CRT,
}

Render_Flag :: enum u32 {
	Fluid,
	Shadows,
	Water,
	Bloom,
	Normals,
	Dither,
	CRT,
	Vision_Cone,
	Film_Grain,
}

Render_Flags :: bit_set[Render_Flag; u32]

Sprite_Flag :: enum u32 {
	Solid_Occluder,
	Flip_X,
	Wind_Top_Root,
	Wind_Bot_Root,
	Tile_UV,
	No_Emissive,
	Translucent_Caster,
	Wind_Canopy,
}

Sprite_Flags :: bit_set[Sprite_Flag; u32]

Light_Flag :: enum u32 {
	Casts_Shadow,
	Use_Normals,
	Exp_Falloff,
}

Light_Flags :: bit_set[Light_Flag; u32]

Light_Kind :: enum u32 {
	Point,
	Spot,
	Capsule,
}

Fluid_Impulse_Kind :: enum u32 {
	Velocity_Density,
	Vortex_Burst,
	Ambient_Vent,
}

Pass_Meta :: struct {
	pass: Inspect_Pass,
	code: string,
	name: string,
	res:  string,
	desc: string,
}

LIGHTING_MODE_NAMES := [4]string{
	"0: Raymarch 28",
	"1: JFA SDF Shadows",
	"2: Radiance Cascades",
	"3: Generic Raymarch",
}

PASS_METADATA := [13]Pass_Meta{
	{.Fluid_Velocity, "PASS 01", "Fluid Velocity & Curl",     "160x90",    "Advected 2D velocity + vorticity confinement & wall deflection."},
	{.Fluid_Density,  "PASS 02", "Fluid Smoke Density",       "160x90",    "Bioluminescent cavern mist advected & blocked by solid rock."},
	{.Scene_Albedo,   "PASS 03", "Scene Albedo (MRT 0)",      "320x180",   "Instanced 512x512 sprite atlas tiles, wind-bent foliage & actors."},
	{.Scene_Emissive, "PASS 04", "Emissive Mask (MRT 1)",     "320x180",   "Self-lit lantern, crystal, mushrooms, fireflies & dust motes."},
	{.Scene_Normal,   "PASS 05", "2D Normal Map (MRT 2)",     "320x180",   "Atlas-baked surface bevel & spherical normals for rim & specular."},
	{.Scene_Occluder, "PASS 06", "Occluder & Water (MRT 3)",  "320x180",   "R: Density, G: Water Mask, B: Foreground, A: Receive Bias."},
	{.Shadow_Map,     "PASS 07", "Shadow Absorption Map",     "320x180M5", "5-mip RGB Beer-Lambert transmittance map for cone-traced shadows."},
	{.JFA_SDF,        "PASS 08", "JFA 2D Signed Distance",    "320x180RG", "9-pass Jump Flood exact Euclidean distance to walls/emitters."},
	{.Lighting_2D,    "PASS 09", "2D Lighting / GI Buffer",   "320x180F",  "Active lighting mode (Raymarch / JFA / RC GI / Generic Cone)."},
	{.Lit_Composite,  "PASS 10", "Lit Composite + Smoke",     "320x180",   "Albedo x HDR Lighting + Emissive + volumetric smoke scattering."},
	{.Water_Reflect,  "PASS 11", "Per-Pool Water & Caustics", "320x180",   "Instanced water pools with mirrored reflections & caustics."},
	{.Bloom_Pyramid,  "PASS 12", "Multi-Stage Bloom Pyramid", "160->80",   "Tight 160x90 + wide 80x45 separable Gaussian bloom combine."},
	{.Final_CRT,      "PASS 13", "Final CRT Composite",       "Viewport",  "Additive bloom, 180p scanlines, RGB phosphor mask & curve."},
}

Sprite_Instance :: struct #align(16) {
	pos_size:   [4]f32,
	uv_rect:    [4]f32,
	tint:       [4]f32,
	emissive:   [4]f32,
	rot_pivot:  [4]f32,
	flags:      Sprite_Flags,
	packed_occ: u32,
	tile_rep:   [2]u32,
}

Light_2D :: struct #align(16) {
	pos_rad_int:  [4]f32,
	color_exp:    [4]f32,
	shape_params: [4]f32,
	soft_spec:    [4]f32,
	flags:        Light_Flags,
	kind:         Light_Kind,
	_pad0:        u32,
	_pad1:        u32,
}

Fluid_Impulse :: struct #align(16) {
	pos_sharp_scale: [4]f32,
	vel_swirl_rad:   [4]f32,
	color_pad:       [4]f32,
	kind:            Fluid_Impulse_Kind,
	_pad0:           u32,
	_pad1:           u32,
	_pad2:           u32,
}

Water_Pool :: struct #align(16) {
	rect_uv:   [4]f32,
	tint_refl: [4]f32,
	params:    [4]f32,
}

#assert(size_of(Sprite_Instance) == 96)
#assert(size_of(Light_2D) == 80)
#assert(size_of(Fluid_Impulse) == 64)
#assert(size_of(Water_Pool) == 48)

viewport_uv_from_screen :: proc(screen_uv, screen_size: [2]f32) -> [2]f32 {
	target_aspect := f32(INTERNAL_W) / f32(INTERNAL_H)
	safe_h := screen_size.y > 1.0 ? screen_size.y : f32(1.0)
	screen_aspect := screen_size.x / safe_h
	uv := screen_uv
	if screen_aspect > target_aspect {
		scale := screen_aspect / target_aspect
		uv.x = (uv.x - 0.5) * scale + 0.5
	} else if screen_aspect < target_aspect {
		scale := target_aspect / screen_aspect
		uv.y = (uv.y - 0.5) * scale + 0.5
	}
	return uv
}

rc_cascade_interval :: proc(c: u32) -> (f32, f32) {
	switch c {
	case 0: return 0.5, 2.5
	case 1: return 2.5, 10.5
	case 2: return 10.5, 42.5
	case 3: return 42.5, 170.5
	case:   return 170.5, 420.0
	}
}
