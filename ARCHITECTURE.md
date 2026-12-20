# Architecture: `oregl`

`oregl` is an idiomatic Odin port of [regl](https://github.com/regl-project/regl), redesigned around WebGL2 / OpenGL ES 3.0 and Desktop OpenGL 3.3 Core. It eliminates leaked shared GL state through two core abstractions — **Resources** and **Commands** — plus a first-class **GPGPU** compute-emulation layer.

## Directory Layout

```
oregl/
├── oregl/                     # Core library (`package oregl`)
│   ├── types.odin             # Public generational handles, enums, formats, descriptors
│   ├── gl_internal.odin       # Package-private GL constants and enum/format mappers
│   ├── pool.odin              # Generational slot pool for O(1) safe handle storage
│   ├── backend.odin           # GL_Backend vtable interface and backend selection
│   ├── backend_webgl2.odin    # #+build js — WebGL2 backend (vendor:wasm/WebGL)
│   ├── backend_gl.odin        # #+build !js — Desktop OpenGL 3.3 Core (vendor:OpenGL)
│   ├── backend_mock.odin      # Recording mock backend for deterministic unit tests
│   ├── oregl.odin             # Context lifecycle, Validation_Mode, Debug_Callback, debug groups, *_is_valid, limits, stats, clear, read, blit, fences, queries, timers, poll, refresh
│   ├── state.odin             # Pipeline_State, State_Overrides, dirty diffing, scope stack
│   ├── shader.odin            # Virtual #include registry, GL_GOOGLE_include_directive strip, shader/program dedup cache, #define variants, GLSL 300 es <-> 330 core adapter, active uniform/UBO introspection, context restore
│   ├── shader_watch.odin      # #+build !js — Optional disk-polling Shader_Watcher for live dev hot-reload
│   ├── shader_watch_js.odin   # #+build js — Zero-cost Shader_Watcher no-op stubs for js_wasm32
│   ├── buffer.odin            # Buffer, Elements (persistent shadow copy), Transient_Buffer ring (+ transient_alloc_ubo), UBO, TF
│   ├── texture.odin           # Texture (2D, Cube, 2D Array, 3D, compressed, persistent shadow), PBO unpack upload, Sampler, copyTex, unit cache
│   ├── framebuffer.odin       # Renderbuffer, Framebuffer (MRT, depth/stencil, shared depth RB, layered, MSAA, invalidate), Framebuffer_Cube
│   ├── vao.odin               # Hardware VAO (incl. matrix_cols) + scratch_vao for zero-alloc dynamic attribute bindings + restore
│   ├── command.odin           # Compiled Command, pass_begin/pass_end (Pass_Desc), command_reload_shader, hoisted draw_batch, draw_scoped, scope_begin/end, profiling
│   └── gpgpu.odin             # Compute emulation: Ping_Pong, Ping_Pong_3D, Compute_Pass, Reduction_Pyramid (incl. reduction_run_gpu), Scatter_Pass, Prefix_Scan, TF_Ping_Pong (+ reload), FenceSync Async_Readback
├── tools/
│   └── shdc/                  # Optional pure-Odin Sokol-style GLSL ES 3.00 -> Odin reflection & std140 UBO codegen
├── tests/                     # Boundary & invariant test suite (`package oregl_tests`)
│   ├── oregl_unit_test.odin   # Deterministic mock-backend contract & leak tests
│   ├── gl_integration_test.odin # #+build !js — Real SDL3 + OpenGL 3.3 Core GPU verification
│   └── render2d_test.odin     # Simulation, fluid & Darkwood gameplay invariant tests
├── examples/
│   ├── index.html             # GitHub Pages gallery landing page linking featured WebGL2 demos (showcase, render3d_rt, render2d)
│   ├── demo_shared/           # Cross-platform GPGPU + instanced rendering demo logic
│   ├── wasm/                  # #+build js — WebGL2 entry point + index.html harness
│   ├── native/                # #+build !js — Desktop SDL3 + OpenGL 3.3 Core runner
│   ├── minimal/               # Minimal copy-paste starter renderer (rotating triangle)
│   ├── minimal_native/        # #+build !js — SDL3 + OpenGL 3.3 Core runner for minimal starter
│   ├── minimal_wasm/          # #+build js — WebGL2 runner + index.html for minimal starter
│   ├── render3d_rt/           # Cross-platform Hybrid G-Buffer + RT + XPBD showcase
│   ├── render3d_rt_wasm/      # #+build js — WebGL2 runner + Inspector UI for Render3D RT
│   ├── render3d_rt_native/    # #+build !js — Native SDL3 + OpenGL runner for Render3D RT
│   ├── render2d/              # Cross-platform 2D fluid, 4-mode lighting/GI & Darkwood horror showcase
│   ├── render2d_wasm/         # #+build js — WebGL2 runner for Render2D
│   ├── render2d_native/       # #+build !js — Native SDL3 + OpenGL runner for Render2D
│   ├── showcase/              # Cross-platform 11-scene interactive full-library showcase
│   ├── showcase_native/       # #+build !js — Native SDL3 + OpenGL 3.3 Core runner for Showcase
│   └── showcase_wasm/         # #+build js — WebGL2 runner + offline lil-gui + technique guides for Showcase
├── docs/
│   ├── README.md              # Documentation hub (Beginner Path vs. Advanced / Engine Path)
│   ├── getting_started.md     # Cross-platform setup, CLI builds, index.html, stb/image & core tutorials
│   ├── commands_and_state.md  # Precedence rules, commands, scopes, draw_batch, FBOs, profiling & Mock
│   ├── shader_pipeline.md     # Shader file conventions, glslangValidator, Shader_Watcher & multi-editor LSP setup
│   ├── troubleshooting.md     # "Why is my screen black?" FAQ, std140, HiDPI & WebGL2 gotchas
│   ├── architecture_and_perf.md # Enum defaults, caps, allocation model, ref-counting, ImGui refresh(), Mock API
│   ├── gpgpu_tutorial.md      # Ping_Pong, Ping_Pong_3D, Reductions, TF & Async_Readback
│   ├── modern_rendering.md    # PVP (EBO & zero-EBO), ubershaders, pseudo-bindless, visibility buffer, CSM & TBDR
│   ├── render_queue.md        # Frame-local 64-bit sorted render queue, draw_batch coalescing & auto-instancing
│   ├── api_reference.md       # Complete `package oregl` procedures, descriptors & Context telemetry
│   ├── snippets.md            # Copy-pasteable Odin snippets mirroring `api_reference.md`
│   ├── gpgpu_readback.md      # Pixel readback & PBO repacking deep dive
│   ├── limitations.md         # SDK bugs, audit log & regl parity notes
│   ├── platform_limits.md     # Hard WebGL2 / OpenGL 3.3 Core / browser spec limits
│   └── browser_compatibility.md # Tested browser matrix & browser-specific WebGL2 quirks/mitigations
├── scripts/
│   └── validate_shaders.ps1   # Vulkan SDK glslangValidator ES 3.00 + GL 330 + stage-link validator
├── build.ps1                  # Cross-platform PowerShell build script (Windows, Linux, macOS)
├── LICENSE                    # MIT License (including regl inspiration notice)
├── README.md                  # Project overview, quick start & documentation map
├── ARCHITECTURE.md            # This document
├── AGENTS.md                  # Agent instructions and conventions
└── CHANGELOG.md               # Notable changes
```

## Core Design Principles

### 1. Cross-Platform Backend Abstraction (`GL_Backend`)
All GPU calls route through a procedural function-pointer table (`GL_Backend`) stored on `Context`:
- **WebGL2 (`js_wasm32`)**: `backend_webgl2.odin` wraps `vendor:wasm/WebGL` and probes/enables `EXT_color_buffer_float`, `EXT_color_buffer_half_float`, `EXT_float_blend`, `OES_texture_float_linear`, `EXT_texture_filter_anisotropic`, `EXT_disjoint_timer_query_webgl2`, and compressed texture extensions (`WEBGL_compressed_texture_s3tc`, `WEBGL_compressed_texture_etc`, `WEBGL_compressed_texture_astc`) when available.
- **Desktop OpenGL 3.3 Core (`!js`)**: `backend_gl.odin` wraps `vendor:OpenGL` (initialized via SDL3 `sdl.gl_set_proc_address` or any loader) and enables `KHR_debug` / `GL_PROGRAM_POINT_SIZE` / `GL_TEXTURE_CUBE_MAP_SEAMLESS` for WebGL2 parity.
- **Mock (`backend_mock.odin`)**: Records calls, validates handle lifetimes and double-deletes, simulates GL limits/extensions/active uniforms, and enables fast leak-checked unit testing without a GPU context.

Cross-platform GLSL compatibility is handled automatically in `shader.odin`: shaders written in canonical WebGL2 `#version 300 es` (or versionless GLSL 3.00) expand virtual `#include` modules (`shader_register_include`), run directly on WebGL2, and are adapted to `#version 330 core` on Desktop OpenGL. An internal empty VAO is bound automatically for attribute-less draws (`gl_VertexID` fullscreen triangles) so Desktop OpenGL Core matches WebGL2 behavior.

### 2. Generational Handles & Explicit Ownership
Every GPU object (`Buffer_Handle`, `Elements_Handle`, `Texture_Handle`, `Sampler_Handle`, `Renderbuffer_Handle`, `Framebuffer_Handle`, `Framebuffer_Cube_Handle`, `VAO_Handle`, `Command_Handle`, `Query_Handle`, plus pool-tracked `Sync_Id` fences) is a generational handle backed by `Pool(T)`:
- Zero handle represents null / default (e.g. `Framebuffer_Handle{}` = default canvas/window framebuffer).
- Stale or double-destroyed handles fail safely without corrupting unrelated resources; callers can probe liveness via `*_is_valid`.
- `oregl.destroy(ctx)` tears down all live resources in reverse dependency order (`commands -> programs/shaders -> framebuffer_cubes -> framebuffers -> renderbuffers -> vaos -> samplers -> textures -> elements -> buffers -> queries -> fences -> shader_includes`) with zero leaks under Odin's tracking allocator.

### 3. Stateless Command Model, Render Passes & Scoped State Diffing
- `Pipeline_State` mirrors full WebGL2 rasterization state (depth, blend, stencil, cull, front face, polygon offset, color mask, dither, line width, sample coverage, scissor, viewport, framebuffer, rasterizer discard), paired with safe constructor helpers (`depth_state`, `blend_alpha`, `blend_additive`, `cull_state`, `scissor_state`, `viewport_state`, `viewport_full_fb`, `stencil_state`, `polygon_offset_state`, `sample_state`).
- `Context` maintains `current_state` (driver mirror) and `next_state` (active scoped defaults) plus a `state_dirty` flag.
- `State_Overrides` uses `Maybe(T)` fields: omitted fields inherit from the active scope.
- `pass_begin(ctx, Pass_Desc{...})` / `defer pass_end(ctx)` wraps scoped FBO binding, viewport/scissor setup, float or typed integer (`clear_color_i32`/`clear_color_u32`) clears, MSAA `resolve_fbo` blit, mobile TBDR `framebuffer_invalidate`, scope-balance validation, and GPU `debug_label` markers.
- `scope_begin(ctx, cmd, args)` / `defer scope_end(ctx)` pushes scoped state, uniforms, UBOs, attributes, shaders, and draw parameters onto a fixed `MAX_SCOPE_DEPTH` stack (cloning scoped uniform/UBO/attribute slices onto `ctx.allocator` and freeing them on `scope_end`).
- `command_create` pre-resolves static uniform locations and UBO block indices; `command_reload_shader` and `shader_reload_all_using_includes` hot-reload full or single-stage shaders atomically with full rollback on compile/link errors; `draw_batch` hoists invariant program, state, VAO, static uniforms, and UBOs once outside the draw loop; dynamic attributes reuse a persistent `scratch_vao` with an enabled-attribute bitmask instead of allocating temporary VAOs.
- `draw_scoped(ctx, args)` executes directly against active scoped state/shaders.

### 4. First-Class GPGPU Compute Emulation (`gpgpu.odin`)
`oregl` provides four complementary WebGL2-compatible compute workflows:
1. **Fragment Grid & Volumetric Compute (`Ping_Pong`, `Ping_Pong_3D`, `Compute_Pass`, `Reduction_Pyramid`)**:
   - Attribute-less fullscreen triangle (`gl_VertexID`) writing to single or MRT float/half-float/int FBOs (`R32F`, `RG32F`, `RGBA32F`, `RGBA16F`, `R32I`, `R32UI`, `RGBA8UI`, `RGBA16UI`, etc.), or layered 3D / 2D-Array textures (`Ping_Pong_3D` via `framebufferTextureLayer`).
   - `Ping_Pong` manages paired double-buffered FBOs with upload, swap, resize, clear, and CPU readback.
   - `Reduction_Pyramid` runs hierarchical halving passes down to `1x1` for GPU sum/min/max/average reductions (supporting NPOT dimensions), with both synchronous `reduction_run` and zero-stall GPU-only `reduction_run_gpu` + `reduction_result_fbo`/`reduction_result_texture`.
2. **Scatter Atomics & Parallel Prefix Scan (`Scatter_Pass`, `Prefix_Scan`)**:
   - `Scatter_Pass` dispatches `GL_POINTS` into arbitrary destination coordinates with `.Overwrite`, `.Add`, `.Min`, or `.Max` blending (format-aware clear sentinels and `EXT_float_blend` validation), enabling GPU histograms, splatting, and stream compaction scatter.
   - `Prefix_Scan` executes a Hillis-Steele parallel inclusive prefix sum over arbitrary 2D float textures (including NPOT and `1x1`), exposing the final scan FBO/texture for downstream GPU compaction.
3. **Vertex Buffer Compute (`TF_Ping_Pong`)**:
   - Uses WebGL2 / GL 3.3 **Transform Feedback** with `RASTERIZER_DISCARD` in both `Interleaved` and multi-buffer `Separate` (SOA) modes to transform input VBOs directly into output VBOs on the GPU, with live shader reload via `tf_ping_pong_reload_shader`.
   - Automatically unbinds all `TRANSFORM_FEEDBACK_BUFFER` slots after each step to satisfy WebGL2 simultaneous-binding validation.
4. **Async PBO Readback (`Async_Readback` + `Fence_Sync`)**:
   - 2-slot `PIXEL_PACK_BUFFER` FIFO ring paired with `Fence_Sync` (`async_readback_begin` / `async_readback_is_ready` / `async_readback_poll` / `async_readback_read`) using native PBO transfers, automatic WebGL2 format repacking, non-blocking readiness polling, and automatic stale-fence cleanup on WebGL2 context loss/restore.
   - Direct GPU-to-texture uploads via `PIXEL_UNPACK_BUFFER` (`texture_subimage_from_buffer`) and hardware queries (`Query_Handle`: occlusion, `Transform_Feedback_Primitives_Written`, `Time_Elapsed`, with `query_is_pending`).

### 5. Context-Loss Recovery (`notify_context_lost` / `notify_context_restored`)
- Buffers, elements, and textures with `persistent = true` retain a CPU shadow copy freed on destroy.
- `notify_context_restored` automatically re-enables extensions, recreates internal VAOs, recompiles live programs, rebuilds buffers/elements/textures/samplers/renderbuffers/framebuffers/VAOs/commands/queries, discards lost fences (including `Async_Readback` in-flight slots), refreshes GL state, and fires `on_context_restored`.

## Coding Conventions
- Imperative, procedural Odin code; explicit `^Context` parameter; no hidden global mutable state.
- Zero comments in `.odin` source files (per `AGENTS.md`).
- All dynamic allocations route through `ctx.allocator` and are verified leak-free under Odin's tracking allocator.
- Error handling returns explicit `bool` or `(Handle, bool)` values with diagnostic info stored on `ctx.last_error`, routed through `Validation_Mode` (`.Default` → `.Assert` in `-debug`, `.Strict` in release) and optional `Debug_Callback`.
