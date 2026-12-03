# Changelog

## Unreleased

### Added
- **`oregl` core library (`oregl/`)**: Idiomatic Odin port of `regl` targeting WebGL2 (`js_wasm32`) and Desktop OpenGL 3.3 Core (`vendor:OpenGL` + `vendor:sdl3`), plus a recording `Mock` backend for deterministic unit tests:
  - Generational handle pool (`pool.odin`, `types.odin`) with O(1) lookup, stale-handle protection, and clean reverse-order teardown.
  - Backend abstraction (`backend.odin`, `backend_webgl2.odin`, `backend_gl.odin`, `backend_mock.odin`) with automatic GLSL ES 3.00 (`#version 300 es`) to Desktop GLSL 330 core (`#version 330 core`) shader adaptation (`shader.odin`).
  - Resources: buffers & elements (`buffer.odin`), 2D/Cube/2D-Array/3D textures & sampler objects with LRU texture-unit caching (`texture.odin`), renderbuffers & MRT/MSAA/layered framebuffers with ref-counted attachments (`framebuffer.odin`), and hardware VAOs with integer attributes and instancing (`vao.odin`).
  - Stateless command pipeline (`state.odin`, `command.odin`): `Pipeline_State`, `Maybe(T)` `State_Overrides`, dirty state diffing, `scope_begin`/`scope_end`/`scope_call` nesting, `draw`, and `draw_batch`.
  - First-class GPGPU compute emulation (`gpgpu.odin`): `Ping_Pong` double-buffered FBO grids (single & MRT), `Compute_Pass` attribute-less fullscreen-triangle kernels, `Reduction_Pyramid` hierarchical GPU reductions (`Sum`/`Min`/`Max`/`Avg`), and `TF_Ping_Pong` Transform Feedback (`RASTERIZER_DISCARD`) buffer-to-buffer compute.
- **Cross-platform demo (`examples/`)**:
  - `examples/demo_shared/`: Shared Gray-Scott reaction-diffusion GPGPU ping-pong simulation + 512-particle Transform Feedback GPU simulation + scoped additive instanced rendering + built-in GPU self-test.
  - `examples/wasm/`: WebGL2 WASM entry point and `index.html` runner.
  - `examples/native/`: Windows SDL3 + OpenGL 3.3 Core runner with `--smoke-test` headless verification and tracking allocator leak checks.
- **Test suite (`tests/`)**:
  - `tests/oregl_unit_test.odin`: Mock-backend contract, state-diffing, scoping, shader dedup, GPGPU invariants, and 100-iteration stress tests.
  - `tests/gl_integration_test.odin`: Real hidden SDL3 + OpenGL 3.3 Core GPU verification covering scissor, blending, depth, MRT float32, GPGPU ping-pong, NPOT reductions, Transform Feedback, and `demo_shared` self-test.
- **Documentation & Tooling**:
  - Added `ARCHITECTURE.md`.
  - Updated `AGENTS.md` for `oregl` cross-platform WASM + Windows SDL3/OpenGL workflow.
  - Updated `build.ps1` with `check`, `test`, `wasm`, `native`, `serve`, `run`, `release`, `debug`, and `clean` actions.
  - Restructured workspace by removing unused template `src/` and ignoring `ref/` (clones `regl` into `ref/regl` as reference).
