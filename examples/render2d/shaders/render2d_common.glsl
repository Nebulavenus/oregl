const float TAU = 6.283185307179586;

const vec2 INTERNAL_RES = vec2(320.0, 180.0);
const vec2 FLUID_RES = vec2(160.0, 90.0);
const vec2 RC_ATLAS_RES = vec2(640.0, 384.0);
const float SHADOW_MAX_MIP = 4.0;
const int MAX_IMPULSES = 64;

const uint FLAG_FLUID       = 1u << 0u;
const uint FLAG_SHADOWS     = 1u << 1u;
const uint FLAG_WATER       = 1u << 2u;
const uint FLAG_BLOOM       = 1u << 3u;
const uint FLAG_NORMALS     = 1u << 4u;
const uint FLAG_DITHER      = 1u << 5u;
const uint FLAG_CRT         = 1u << 6u;
const uint FLAG_VISION_CONE = 1u << 7u;
const uint FLAG_FILM_GRAIN  = 1u << 8u;

const uint SPRITE_SOLID_OCCLUDER     = 1u << 0u;
const uint SPRITE_FLIP_X             = 1u << 1u;
const uint SPRITE_WIND_TOP_ROOT      = 1u << 2u;
const uint SPRITE_WIND_BOT_ROOT      = 1u << 3u;
const uint SPRITE_TILE_UV            = 1u << 4u;
const uint SPRITE_NO_EMISSIVE        = 1u << 5u;
const uint SPRITE_TRANSLUCENT_CASTER = 1u << 6u;
const uint SPRITE_WIND_CANOPY        = 1u << 7u;

const uint LIGHT_CASTS_SHADOW = 1u << 0u;
const uint LIGHT_USE_NORMALS  = 1u << 1u;
const uint LIGHT_EXP_FALLOFF  = 1u << 2u;

const uint LIGHT_KIND_POINT   = 0u;
const uint LIGHT_KIND_SPOT    = 1u;
const uint LIGHT_KIND_CAPSULE = 2u;

const uint LIGHTING_RAYMARCH_28       = 0u;
const uint LIGHTING_JFA_SDF           = 1u;
const uint LIGHTING_RADIANCE_CASCADES = 2u;
const uint LIGHTING_GENERIC_RAYMARCH  = 3u;

const uint IMPULSE_VELOCITY_DENSITY = 0u;
const uint IMPULSE_VORTEX_BURST     = 1u;
const uint IMPULSE_AMBIENT_VENT     = 2u;

const uint INSPECT_SHADOW_MAP = 6u;
const uint INSPECT_JFA_SDF    = 7u;
const uint INSPECT_FINAL_CRT  = 12u;

float saturate(float x) {
	return clamp(x, 0.0, 1.0);
}

vec2 saturate(vec2 x) {
	return clamp(x, vec2(0.0), vec2(1.0));
}

vec3 saturate(vec3 x) {
	return clamp(x, vec3(0.0), vec3(1.0));
}

float safe_pow(float b, float e) {
	return pow(max(b, 0.0), e);
}

vec4 unpack_unorm4x8(uint p) {
	return vec4(
		float(p & 255u),
		float((p >> 8u) & 255u),
		float((p >> 16u) & 255u),
		float((p >> 24u) & 255u)
	) / 255.0;
}

vec2 quad_corner(int vid) {
	int i = vid % 6;
	if (i == 0 || i == 3) return vec2(0.0, 0.0);
	if (i == 1) return vec2(1.0, 0.0);
	if (i == 2 || i == 4) return vec2(1.0, 1.0);
	return vec2(0.0, 1.0);
}

vec4 uv_to_ndc_offscreen(vec2 uv) {
	return vec4(uv * 2.0 - 1.0, 0.0, 1.0);
}

float bayer4(ivec2 px) {
	int x = px.x & 3;
	int y = px.y & 3;
	int idx = y * 4 + x;
	const float m[16] = float[16](
		 0.0,  8.0,  2.0, 10.0,
		12.0,  4.0, 14.0,  6.0,
		 3.0, 11.0,  1.0,  9.0,
		15.0,  7.0, 13.0,  5.0
	);
	return (m[idx] / 16.0) - 0.5;
}

float ign_noise(vec2 px) {
	return fract(52.9829189 * fract(dot(px, vec2(0.06711056, 0.00583715))));
}

vec2 viewport_uv_from_screen(vec2 screen_uv, vec2 screen_size) {
	float target_aspect = INTERNAL_RES.x / INTERNAL_RES.y;
	float safe_h = screen_size.y > 1.0 ? screen_size.y : 1.0;
	float screen_aspect = screen_size.x / safe_h;
	vec2 uv = screen_uv;
	if (screen_aspect > target_aspect) {
		float scale = screen_aspect / target_aspect;
		uv.x = (uv.x - 0.5) * scale + 0.5;
	} else if (screen_aspect < target_aspect) {
		float scale = target_aspect / screen_aspect;
		uv.y = (uv.y - 0.5) * scale + 0.5;
	}
	return uv;
}
