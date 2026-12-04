# Architecture: `oregl`

`oregl` is an idiomatic Odin port of [regl](https://github.com/regl-project/regl), redesigned around WebGL2 / OpenGL ES 3.0 and Desktop OpenGL 3.3 Core. It eliminates leaked shared GL state through two core abstractions — **Resources** and **Commands** — plus a first-class **GPGPU** compute-emulation layer.

## Directory Layout

```
oregl/
├── oregl/                     # Core library (`package oregl`)
│   ├── types.odin             # Generational handles, enums, formats, descriptors
│   ├── pool.odin              # Generational slot pool for O(1) safe handle storage
│   ├── backend.odin           # GL_Backend vtable interface and backend selection
│   ├── backend_webgl2.odin    # #+build js — WebGL2 backend (vendor:wasm/WebGL)
│   ├── backend_gl.odin        # #+build !js — Desktop OpenGL 3.3 Core (vendor:OpenGL)
│   ├── backend_mock.odin      # Recording mock backend for deterministic unit tests
│   ├── oregl.odin             # Context lifecycle, limits, stats, clear, read, blit, poll, refresh
│   ├── state.odin             # Pipeline_State, State_Overrides, dirty diffing, scope stack
│   ├── shader.odin            # Shader/program dedup cache, #define variants, GLSL 300 es <-> 330 core adapter, context restore
│   ├── buffer.odin            # Buffer, Elements (persistent shadow copy), Transient_Buffer streaming ring, UBO, TF
│   ├── texture.odin           # Texture (2D, Cube, 2D Array, 3D, compressed), PBO unpack upload, Sampler, copyTex, unit cache
│   ├── framebuffer.odin       # Renderbuffer, Framebuffer (MRT, depth/stencil, layered, MSAA, invalidate), Framebuffer_Cube
│   ├── vao.odin               # Hardware VAO + scratch_vao for zero-alloc dynamic attribute bindings + restore
│   ├── command.odin           # Compiled Command, hoisted draw_batch, draw_scoped, scope_begin/end, profiling
│   └── gpgpu.odin             # Compute emulation: Ping_Pong, Ping_Pong_3D, Compute_Pass, Reduction_Pyramid, TF_Ping_Pong (interleaved & SOA), FenceSync Async_Readback
├── tests/                     # Boundary & invariant test suite (`package oregl_tests`)
│   ├── oregl_unit_test.odin   # Deterministic mock-backend contract & leak tests
│   └── gl_integration_test.odin # #+build !js — Real SDL3 + OpenGL 3.3 Core GPU verification
├── examples/
│   ├── demo_shared/           # Cross-platform GPGPU + instanced rendering demo logic
│   ├── wasm/                  # #+build js — WebGL2 entry point + index.html harness
│   ├── native/                # #+build !js — Windows SDL3 + OpenGL 3.3 Core runner
│   ├── gothic_rt/             # Cross-platform Hybrid G-Buffer + RT + XPBD showcase
│   ├── gothic_rt_wasm/        # #+build js — WebGL2 runner + Inspector UI for Gothic RT
│   └── gothic_rt_native/      # #+build !js — Native SDL3 + OpenGL runner for Gothic RT
├── docs/
│   ├── README.md              # Documentation hub (Beginner Path vs. Advanced / Engine Path)
│   ├── getting_started.md     # Cross-platform setup, CLI builds, index.html, stb/image & core tutorials
│   ├── commands_and_state.md  # Precedence rules, commands, scopes, draw_batch, FBOs, profiling & Mock
│   ├── troubleshooting.md     # "Why is my screen black?" FAQ, std140, HiDPI & WebGL2 gotchas
│   ├── architecture_and_perf.md # Enum defaults, caps, allocation model, ref-counting, ImGui refresh(), Mock API
│   ├── gpgpu_tutorial.md      # Ping_Pong, Ping_Pong_3D, Reductions, TF & Async_Readback
│   ├── modern_rendering.md    # PVP (EBO & zero-EBO), ubershaders, pseudo-bindless, visibility buffer, CSM & TBDR
│   ├── render_queue.md        # Frame-local 64-bit sorted render queue, draw_batch coalescing & auto-instancing
│   ├── api_reference.md       # Complete `package oregl` procedures, descriptors & Context telemetry
│   ├── snippets.md            # Copy-pasteable Odin snippets mirroring `api_reference.md`
│   ├── gpgpu_readback.md      # Pixel readback & PBO repacking deep dive
│   ├── limitations.md         # SDK bugs, audit log & regl parity notes
│   └── platform_limits.md     # Hard WebGL2 / OpenGL 3.3 Core / browser spec limits
├── build.ps1                  # Unified build, check, test, wasm, native, serve, release, clean script
├── README.md                  # Project overview, quick start & documentation map
├── ARCHITECTURE.md            # This document
├── AGENTS.md                  # Agent instructions and conventions
└── CHANGELOG.md               # Notable changes
```

## Core Design Principles

### 1. Cross-Platform Backend Abstraction (`GL_Backend`)
All GPU calls route through a procedural function-pointer table (`GL_Backend`) stored on `Context`:
- **WebGL2 (`js_wasm32`)**: `backend_webgl2.odin` wraps `vendor:wasm/WebGL` and enables `EXT_color_buffer_float` / `OES_texture_float_linear` when available.
- **Desktop OpenGL 3.3 Core (`!js`)**: `backend_gl.odin` wraps `vendor:OpenGL` (initialized via SDL3 `sdl.gl_set_proc_address` or any loader).
- **Mock (`backend_mock.odin`)**: Records calls, validates handle lifetimes, simulates GL limits, and enables fast leak-checked unit testing without a GPU context.

Cross-platform GLSL compatibility is handled automatically in `shader.odin`: shaders written in canonical WebGL2 `#version 300 es` (or versionless GLSL 3.00) run directly on WebGL2 and are adapted to `#version 330 core` on Desktop OpenGL. An internal empty VAO is bound automatically for attribute-less draws (`gl_VertexID` fullscreen triangles) so Desktop OpenGL Core matches WebGL2 behavior.

### 2. Generational Handles & Explicit Ownership
Every GPU object (`Buffer_Handle`, `Elements_Handle`, `Texture_Handle`, `Sampler_Handle`, `Renderbuffer_Handle`, `Framebuffer_Handle`, `VAO_Handle`, `Command_Handle`) is a `{ id: u32, gen: u32 }` generational handle backed by `Pool(T)`:
- Zero handle represents null / default (e.g. `Framebuffer_Handle{}` = default canvas/window framebuffer).
- Stale or double-destroyed handles fail safely without corrupting unrelated resources.
- `oregl.destroy(ctx)` tears down all live resources in reverse dependency order (`commands -> programs/shaders -> framebuffers -> renderbuffers -> vaos -> samplers -> textures -> elements -> buffers`) with zero leaks under Odin's tracking allocator.

### 3. Stateless Command Model & Scoped State Diffing
- `Pipeline_State` mirrors full WebGL2 rasterization state (depth, blend, stencil, cull, front face, polygon offset, color mask, dither, line width, sample coverage, scissor, viewport, framebuffer, rasterizer discard), paired with safe constructor helpers (`depth_state`, `blend_alpha`, `blend_additive`, `cull_state`, `scissor_state`, `viewport_state`, `stencil_state`).
- `Context` maintains `current_state` (driver mirror) and `next_state` (active scoped defaults) plus a `state_dirty` flag.
- `State_Overrides` uses `Maybe(T)` fields: omitted fields inherit from the active scope.
- `scope_begin(ctx, cmd, args)` / `defer scope_end(ctx)` pushes scoped state, uniforms, UBOs, attributes, shaders, and draw parameters onto a stack without per-call heap allocations.
- `command_create` pre-resolves static uniform locations and UBO block indices; `draw_batch` hoists invariant program, state, VAO, static uniforms, and UBOs once outside the draw loop; dynamic attributes reuse a persistent `scratch_vao` with an enabled-attribute bitmask instead of allocating temporary VAOs.
- `draw_scoped(ctx, args)` executes directly against active scoped state/shaders.

### 4. First-Class GPGPU Compute Emulation (`gpgpu.odin`)
`oregl` provides three complementary WebGL2-compatible compute workflows:
1. **Fragment Grid & Volumetric Compute (`Ping_Pong`, `Ping_Pong_3D`, `Compute_Pass`, `Reduction_Pyramid`)**:
   - Attribute-less fullscreen triangle (`gl_VertexID`) writing to single or MRT float/half-float/int FBOs (`R32F`, `RG32F`, `RGBA32F`, `RGBA16F`, `R32I`, `R32UI`, etc.), or layered 3D / 2D-Array textures (`Ping_Pong_3D` via `framebufferTextureLayer`).
   - `Ping_Pong` manages paired double-buffered FBOs with upload, swap, resize, clear, and CPU readback.
   - `Reduction_Pyramid` runs hierarchical halving passes down to `1x1` for GPU sum/min/max/average reductions (supporting NPOT dimensions).
2. **Vertex Buffer Compute (`TF_Ping_Pong`)**:
   - Uses WebGL2 / GL 3.3 **Transform Feedback** with `RASTERIZER_DISCARD` in both `Interleaved` and multi-buffer `Separate` (SOA) modes to transform input VBOs directly into output VBOs on the GPU.
   - Automatically unbinds all `TRANSFORM_FEEDBACK_BUFFER` slots after each step to satisfy WebGL2 simultaneous-binding validation.
3. **Async PBO Readback (`Async_Readback` + `Fence_Sync`)**:
   - 2-slot `PIXEL_PACK_BUFFER` FIFO ring paired with `Fence_Sync` (`async_readback_begin` / `async_readback_is_ready` / `async_readback_poll` / `async_readback_read`) using native PBO transfers and non-blocking readiness polling on both Desktop OpenGL 3.3 Core and WebGL2 (via local patched `examples/wasm/odin.js`).
   - Direct GPU-to-texture uploads via `PIXEL_UNPACK_BUFFER` (`texture_subimage_from_buffer`) and hardware queries (`Query_Handle`: occlusion & `Transform_Feedback_Primitives_Written`).

### 5. Context-Loss Recovery (`notify_context_lost` / `notify_context_restored`)
- Buffers and elements with `persistent = true` retain a CPU shadow copy freed on destroy.
- `notify_context_restored` automatically re-enables extensions, recreates internal VAOs, recompiles live programs, rebuilds buffers/elements/textures/samplers/renderbuffers/framebuffers/VAOs/commands/queries, refreshes GL state, and fires `on_context_restored`.

## Coding Conventions
- Imperative, procedural Odin code; explicit `^Context` parameter; no hidden global mutable state.
- Zero comments in `.odin` source files (per `AGENTS.md`).
- All dynamic allocations route through `ctx.allocator` and are verified leak-free under Odin's tracking allocator.
- Error handling returns explicit `bool` or `(Handle, bool)` / `Error` values with diagnostic info stored on `ctx.last_error`.
