# Architecture, Performance & Testing Contracts

This guide documents `oregl`'s internal contracts for engine authors: zero-value defaults, fixed caps, allocation boundaries, FBO ref-counting, raw-GL interop, shader preprocessing, and headless `Mock` backend testing.

---

## 1. Zero-Value Enum & Descriptor Defaults

Odin zero-initializes omitted struct fields. `oregl` orders its enums so zero values are safe, predictable defaults:

| Enum / Field | Zero-Value Default | Notes |
| --- | --- | --- |
| `Backend_Kind` | `.Auto` | Selects `.WebGL2` on `js`, `.OpenGL` on `!js`. |
| `Buffer_Target` | `.Array` | Vertex buffer. |
| `Buffer_Usage` | `.Static_Draw` | Use `.Dynamic_Draw` or `.Stream_Draw` for per-frame updates. |
| `Primitive` | `.Triangles` | Standard triangle list. |
| `Data_Type` | `.F32` | 32-bit float attribute component. |
| `Index_Type` | `.U16` | 16-bit unsigned index. |
| `Texture_Target` | `.Tex_2D` | Standard 2D texture. |
| `Texture_Format` | `.RGBA8` | 8-bit normalized RGBA. |
| `Filter_Mode` | `.Nearest` | Explicit `.Linear` / `.Linear_Mipmap_Linear` required for filtering. |
| `Wrap_Mode` | `.Clamp_To_Edge` | Safe for NPOT and FBO render targets. |
| `Compare_Func` | `.Less` | Standard depth test. |
| `Blend_Factor` | `.One` | **Always** use `blend_alpha()` / `blend_additive()` / `blend_disabled()` instead of raw `Blend_State{enable = true}`. |
| `Blend_Equation` | `.Add` | Standard additive equation. |
| `Cull_Face` / `Front_Face` | `.Back` / `.CCW` | Backface culling with CCW front faces. |
| `Transform_Feedback_Mode` | `.Interleaved` | Single AOS buffer (`.Separate` for SOA). |
| `Validation_Mode` | `.Default` | Resolves to `.Assert` in `-debug` (`ODIN_DEBUG`), `.Strict` in release. |
| `Scatter_Op` | `.Overwrite` | Blendless scatter (`.Add`/`.Min`/`.Max` for emulated float atomics). |
| `Query_Target` | `.Any_Samples_Passed` | Standard occlusion query. |
| `Ping_Pong_3D_Desc.target` | `nil` → `.Tex_3D` | `Maybe(Texture_Target)`; accepts `.Tex_3D` or `.Tex_2D_Array`. |
| `Init_Options.{antialias,depth,alpha}` | `nil` → `true` | Pass explicit `false` to disable. |
| `Texture_Desc.alignment` | `0` → `1` | GL pixel unpack alignment (`1`, `2`, `4`, `8`). |

---

## 2. Fixed Internal Caps (`oregl/types.odin`)

`oregl` avoids dynamic heap allocations on the render hot path by using fixed stack/struct capacities:

| Constant | Value | Meaning |
| --- | --- | --- |
| `MAX_COLOR_ATTACHMENTS` | `8` | Max MRT color attachments per `Framebuffer`. |
| `MAX_TEXTURE_UNITS` | `32` | Max tracked LRU texture units (clamped to driver `ctx.limits.max_texture_units`). |
| `MAX_UBO_BINDINGS` | `16` | Max active UBO slots per draw/scope. |
| `MAX_TF_BUFFERS` | `8` | Max separate Transform Feedback buffers in `TF_Ping_Pong`. |
| `MAX_VERTEX_ATTRIBS` | `16` | Max vertex attributes merged into `scratch_vao` or a VAO. |
| `MAX_SCOPE_DEPTH` | `32` | Max nested `scope_begin` / `scope_end` depth. |
| `MAX_PASS_DEPTH` | `16` | Max nested `pass_begin` / `pass_end` depth. |
| `MAX_SHADER_INCLUDE_DEPTH` | `16` | Max recursive `#include` nesting depth in `resolve_shader_includes`. |

---

## 3. Allocation Contract & Hot-Path Performance

### Where `oregl` Allocates (on `ctx.allocator`)
- **Resource creation, updates & shader hot-reload**: `*_create`, `*_update` (when resizing persistent CPU shadow copies), `shader_register_include`, `command_create`, `command_reload_shader`, and `tf_ping_pong_reload_shader` (deep-clones shader sources, uniform names/slices, UBO bindings, and attributes so caller slices need not outlive creation).
- **Scoped overrides**: `scope_begin` and `pass_begin` clone any scoped `uniforms`, `ubos`, or named `attributes` onto `ctx.allocator` (and free them in `scope_end`/`pass_end`) so stack-allocated slices remain safe across the entire scope/pass. State-only / shader-only scopes and passes without UBOs perform zero allocations.
- **Rare heap fallbacks**:
  - `[]bool` uniform slices exceeding `64` elements.
  - `compute_pass_step` / `compute_pass_step_mrt` / `compute_pass_step_3d` exceeding `32` total uniform bindings.
  - `draw_batch_count` exceeding `64` draws (falls back to a temporary slice).
  - Synchronous `read_pixels` repacking on WebGL2 for narrow/half-float formats (whereas `Async_Readback` pre-allocates its staging buffer once at creation time — zero per-frame allocations).

### Zero-Allocation Hot Path
Once resources and commands are created, **`draw`, `draw_batch`, `draw_scoped`, `pass_begin`/`pass_end`, `transient_alloc`, `transient_alloc_ubo`, `poll_timers`, and `async_readback_poll` perform zero heap allocations** (when validation passes cleanly and composed single-stage programs are cached).

### Strict Validation & Link-Time Introspection
- **Validation Modes (`Validation_Mode`)**: `.Default` resolves to `.Assert` under `-debug` (`ODIN_DEBUG`) and `.Strict` (reject with `false` + `ctx.last_error`, no panic) in release. Override via `Init_Options.validation` or `set_validation_mode(ctx, mode)` (`.Off`, `.Warn`, `.Strict`, `.Assert`).
- **Link-Time Uniform & UBO Introspection**: Every linked shader program populates `active_uniforms` (`glGetActiveUniform`) and caches UBO block data sizes (`GL_UNIFORM_BLOCK_DATA_SIZE`), enabling draw-time validation of Odin-to-GLSL uniform types, array lengths, sampler/texture target & format & `compare_mode` compatibility, and UBO offset alignment (`limits.uniform_buffer_offset_alignment`) + block size bounds.
- **No Silent Fallbacks**: Invalid handles, stale FBOs, zero-initialized `Depth_State`/`Stencil_State` traps, non-positive viewport/scissor/texture/FBO sizes, negative draw offsets/instances, mipmap filters on 1-level or integer textures, overlapping `buffer_copy`, full `Async_Readback` rings, and zero-FBO `compute_pass_dispatch` are explicitly rejected instead of coerced.
- **Package Boundary Enforcement**: Internal pool helpers (`pool_*`), GL enum/format mappers (`oregl/gl_internal.odin`), backend factories (`create_*backend`), ref-counting, texture-unit pinning, state-sync, and context-restore helpers are locked with `@(private="package")` (`#+private package`).
- **GPU Object Labels & Diagnostics**: All 8 resource/command descriptors accept `label: string` (wired to `glObjectLabel` on Desktop GL, no-op on WebGL2, counted via `Mock_Backend_State.label_calls` in Mock); shader compile/link diagnostics emit under `Debug_Category.Shader`; `Command_Stats` tracks both cumulative (`cpu_time_ns`, `gpu_time_ns`, `gpu_samples`) and latest resolved per-frame durations (`last_cpu_time_ns`, `last_gpu_time_ns`).

### Uniform Lookup Cost
- **`Command_Desc.uniforms` & `Command_Desc.ubos`**: Locations and UBO block indices are pre-resolved once in `command_create` (`uniform_locs` / `ubo_indices`) — **O(1) array index** at draw time.
- **`Draw_Args.uniforms` & scoped uniforms**: Resolved via a per-program `map[string]i32` location cache (still zero GL queries after first lookup, but one string hash lookup per uniform per draw).
- **Best practice for 1,000+ draws/frame**: Put per-frame/per-object data in **UBOs** (`UBO_Binding` sub-ranges) or **instanced attributes** (`Transient_Buffer` + `divisor = 1`) rather than passing dozens of `Draw_Args.uniforms` per draw.

### Texture Unit LRU Cache & Pinning
- `oregl` tracks all texture units in an LRU table and pins every unit bound during a single draw call via a `u32` `pinned_mask` bitmask.
- When a draw binds more unique `(Texture_Handle, Sampler_Handle)` pairs than `min(ctx.limits.max_texture_units, MAX_TEXTURE_UNITS)`, `oregl` reports `"all texture units are pinned"` on `ctx.last_error`.
- Pinned units are released immediately after the draw call finishes; subsequent draws reuse cached bindings without redundant `glBindTexture` / `glBindSampler` calls.

---

## 4. FBO Attachment Ref-Counting & Raw-GL Interop

### Shared Attachment Ref-Counting
Attaching an external `Texture_Handle` or `Renderbuffer_Handle` to a `Framebuffer` (e.g., sharing a G-Buffer's depth renderbuffer via `framebuffer_depth_renderbuffer` with a forward VFX FBO) increments the attachment's internal `ref_count`:
- Calling `texture_destroy` or `renderbuffer_destroy` while an FBO still references that handle **defers GPU deletion** until every referencing FBO is destroyed or updated. Calling `*_destroy` a second time on that already-destroyed user handle is rejected via `user_destroyed` tracking so the FBO's live reference can never be corrupted.
- As a result, `ctx.stats.texture_count` / `ctx.stats.renderbuffer_count` only decrements once the final owner releases the attachment.

### Integrating Third-Party Raw-GL Libraries (Dear ImGui, Nuklear, FontStash)
If you render a UI overlay or debug tool directly through `vendor:OpenGL` or `vendor:wasm/WebGL`:
1. Make sure no `oregl` scope is currently open (or call raw GL between passes).
2. Render your external library normally.
3. Call **`oregl.refresh(ctx)`** before issuing your next `oregl` draw.

`oregl.refresh(ctx)` resets cached program, VAO, active texture units, samplers, and driver pipeline state (and re-enables desktop `GL_PROGRAM_POINT_SIZE` and `GL_TEXTURE_CUBE_MAP_SEAMLESS`) so `oregl`'s state tracker stays 100% synchronized with the GPU.

---

## 5. Exact Shader Preprocessor & Program Deduplication Contract

Handled in `oregl/shader.odin` (`resolve_shader_includes`, `prepare_shader_source`, and `program_acquire`):

1. **Virtual `#include` Expansion (Both Backends)**:
   - Before adaptation or cache lookup, `resolve_shader_includes` recursively expands `#include "name"` lines against `Context.shader_includes` (`shader_register_include`, `shader_unregister_include`, `shader_clear_includes`) up to `MAX_SHADER_INCLUDE_DEPTH` (`16`), rejecting cycles and missing includes while respecting `//` and `/* ... */` comments (including block comments opened on the same line after an `#include`).
   - `Context.include_gen` increments on every registry mutation so single-stage composed commands hit an O(1) `dynamic_prog_idx` fast path without per-draw re-expansion while still invalidating automatically when includes change.
2. **WebGL2 (`Backend_Kind.WebGL2`)**:
   - **Versionless shader** (does not start with `#version`): `oregl` prepends `#version 300 es`, hoists any `#extension` directives immediately after `#version`, injects `Command_Desc.defines`, and emits 17 `precision highp` declarations (`float`, `int`, `sampler2D`, `samplerCube`, `sampler3D`, `sampler2DArray`, `isampler2D`, `usampler2D`, `isamplerCube`, `usamplerCube`, `isampler3D`, `usampler3D`, `isampler2DArray`, `usampler2DArray`, `sampler2DShadow`, `samplerCubeShadow`, `sampler2DArrayShadow`).
   - **Explicit `#version 300 es` shader**: `oregl` keeps your header, injects `defines` immediately after line 1, and **does not inject `precision highp` lines** — declare any required integer/3D/shadow sampler precisions yourself.
3. **Desktop OpenGL 3.3 Core (`Backend_Kind.OpenGL` / `Mock`)**:
   - Always emits `#version 330 core`, followed by `defines`, and automatically strips all `precision ...;` lines (including multiple `precision` statements on one line and multi-line statements).
4. **Program Cache Key & Ref-Counting**:
   - Programs are deduplicated by the **post-`#include` expanded** tuple `(vert_src, frag_src, defines, attrib_locations, tf_varyings, tf_mode)` while retaining `raw_vert_src`/`raw_frag_src` for hot-reload and composed-cache matching. Destroying the last command referencing a program deletes the GL program cleanly.

---

## 6. Headless `Mock` Backend Testing Reference

`oregl` includes a deterministic recording `Mock` backend (`oregl/backend_mock.odin`) for fast CI unit tests without a window or GPU driver. Retrieve its live state with `ms := oregl.mock_state(ctx)`:

```odin
ctx, ok := oregl.init(oregl.Init_Options{backend = .Mock, width = 320, height = 240, profile = true})
defer oregl.destroy(ctx)

ms := oregl.mock_state(ctx)
```

### Key `Mock_Backend_State` Fields & Helpers

| Category | Fields / Helpers |
| --- | --- |
| **Live Object & Integrity Tracking** | `live_buffers`, `live_textures`, `live_samplers`, `live_renderbuffers`, `live_framebuffers`, `live_vaos`, `live_shaders`, `live_programs`, `live_syncs`, `live_queries`, `live_*_ids` maps, `double_delete_count`, `error_queue`, `tf_active`, `active_query_targets` |
| **GL Call Counters** | `draw_arrays_calls`, `draw_elements_calls`, `draw_instanced_calls`, `use_program_calls`, `bind_fbo_calls`, `bind_vao_calls`, `bind_texture_calls`, `bind_sampler_calls`, `sampler_param_calls`, `enable_calls`, `disable_calls`, `viewport_calls`, `scissor_calls`, `uniform_calls`, `clear_calls`, `blit_calls`, `copy_tex_calls`, `compressed_tex_calls`, `pbo_read_calls`, `pbo_unpack_calls`, `invalidate_calls`, `tf_begin_calls`, `tf_end_calls`, `begin_query_calls`, `end_query_calls`, `vao_create_calls`, `debug_group_pushes`, `debug_group_depth` |
| **Last Bound State** | `last_program`, `last_fbo`, `last_vao`, `last_sampler`, `last_viewport`, `last_draw_mode`, `last_draw_count`, `last_draw_instances`, `last_ubo_bindings`, `enabled_caps` |
| **Failure & Hardware Injection** | `fail_next_compile`, `fail_next_link`, `fail_fbo_status`, `mock_sync_ready`, `mock_query_available`, `mock_query_result`, `mock_query_result_u64`, `mock_timer_supported`, `mock_timer_disjoint`, `mock_color_buffer_float`, `mock_color_buffer_half_float`, `mock_float_blend`, `mock_texture_float_linear`, `mock_compressed_s3tc`, `mock_compressed_etc`, `mock_compressed_astc`, `mock_max_anisotropy` |
| **Introspection & Name Tables** | `attrib_name_map`, `uniform_name_map`, `ubo_name_map`, `ubo_block_sizes`, `mock_active_uniforms`, plus helpers `mock_register_active_uniform`, `mock_clear_active_uniforms`, `mock_set_ubo_block_size`, `mock_push_error` |

### Example: Asserting State Diffing, Failure Recovery & Zero Leaks

```odin
ms := oregl.mock_state(ctx)

// Inject shader compile failure and verify zero leaked shaders/programs:
ms.fail_next_compile = true
_, ok := oregl.command_create(ctx, oregl.Command_Desc{vert = V, frag = F, count = 3})
assert(!ok && ms.live_shaders == 0 && ms.live_programs == 0)

// Simulate WebGL2 timer disjoint event:
ms.mock_timer_disjoint = true
_ = oregl.poll_timers(ctx)
```

See [`tests/oregl_unit_test.odin`](../tests/oregl_unit_test.odin) for full boundary and stress test patterns.
