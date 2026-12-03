# Changelog

## Unreleased

### Added
- **`oregl` core library (`oregl/`)**: Idiomatic Odin port of `regl` targeting WebGL2 (`js_wasm32`) and Desktop OpenGL 3.3 Core (`vendor:OpenGL` + `vendor:sdl3`), plus a recording `Mock` backend for deterministic unit tests:
  - Generational handle pool (`pool.odin`, `types.odin`) with O(1) lookup, stale-handle protection, and clean reverse-order teardown.
  - Backend abstraction (`backend.odin`, `backend_webgl2.odin`, `backend_gl.odin`, `backend_mock.odin`) with automatic GLSL ES 3.00 (`#version 300 es`) to Desktop GLSL 330 core (`#version 330 core`) shader adaptation (`shader.odin`).
  - Resources: buffers & elements (`buffer.odin`), 2D/Cube/2D-Array/3D textures & sampler objects with LRU texture-unit caching (`texture.odin`), renderbuffers & MRT/MSAA/layered framebuffers with ref-counted attachments (`framebuffer.odin`), and hardware VAOs with integer attributes and instancing (`vao.odin`).
  - Stateless command pipeline (`state.odin`, `command.odin`): `Pipeline_State`, safe state builder helpers (`depth_state`, `blend_*`, `cull_state`, `scissor_state`, `viewport_state`, `stencil_state`), `Maybe(T)` `State_Overrides`, dirty state diffing, pre-resolved static uniform/UBO locations, persistent `scratch_vao` for zero-alloc dynamic attributes, invariant-hoisted `draw_batch`, `draw_scoped`, `scope_begin`/`scope_end`/`scope_call`, debug FBO feedback-loop detection, and command CPU profiling (`set_profiling`, `command_stats`).
  - Core rendering parity: `Framebuffer_Cube` (6 face FBOs sharing depth/stencil RB, auto-unwrapped for `samplerCube`), `texture_copy_from_framebuffer` (`copyTexSubImage2D`), `texture_subimage_from_buffer` (`PIXEL_UNPACK_BUFFER`), `texture_update`, `elements_update`, `Transient_Buffer` streaming vertex/index ring, `Shader_Define` conditional shader variant caching, `Query_Handle` (occlusion & TF primitive counts), `Fence_Sync` (`fence_create`/`fence_is_signaled`/`fence_wait`/`fence_destroy`), `framebuffer_invalidate`, `clear_depth_stencil`, `current_viewport`/`current_framebuffer_size`, hardware shadow-map depth compare (`compare_mode`/`compare_func`), anisotropic filtering (`limits.max_anisotropy`), compressed textures (`ETC2`, `BC1`, `BC3`, `ASTC`), extended uniform types (`[]matrix[3,3]f32`, `[]matrix[4,4]f32`, non-square WebGL2 matrices `mat2x3`..`mat4x3`, `[]u32`, `[][2..4]i32`), `stats.renderbuffer_bytes`, and full automatic WebGL2 context loss/restore resource recovery (`persistent` buffers/elements, `notify_context_lost`/`notify_context_restored`).
  - First-class GPGPU compute emulation (`gpgpu.odin`): `Ping_Pong` double-buffered FBO grids (single & MRT), `Ping_Pong_3D` volumetric/2D-array layered compute, `Compute_Pass` attribute-less fullscreen-triangle kernels, `Reduction_Pyramid` hierarchical GPU reductions (`Sum`/`Min`/`Max`/`Avg`), `TF_Ping_Pong` Transform Feedback (`RASTERIZER_DISCARD`) in both interleaved and multi-buffer SOA (`Separate`) modes, and `Fence_Sync`-backed non-blocking `Async_Readback` 2-slot PBO ring (`async_readback_is_ready`/`async_readback_poll`).
- **Cross-platform demo (`examples/`)**:
  - `examples/demo_shared/`: Shared Gray-Scott reaction-diffusion GPGPU ping-pong simulation + 512-particle Transform Feedback GPU simulation + scoped additive instanced rendering + built-in GPU self-test.
  - `examples/wasm/`: WebGL2 WASM entry point, `index.html` runner, and local patched `odin.js` fixing upstream `BindBuffer(PIXEL_PACK_BUFFER)`, `ReadnPixels` PBO byte-offset handling, and `DeleteSync`.
  - `examples/native/`: Windows SDL3 + OpenGL 3.3 Core runner with `--smoke-test` headless verification and tracking allocator leak checks.
- **Test suite (`tests/`)**:
  - `tests/oregl_unit_test.odin`: Mock-backend contract, state-diffing, scoping, shader dedup, GPGPU invariants, and 100-iteration stress tests.
  - `tests/gl_integration_test.odin`: Real hidden SDL3 + OpenGL 3.3 Core GPU verification covering scissor, blending, depth, MRT float32, GPGPU ping-pong, NPOT reductions, Transform Feedback, and `demo_shared` self-test.
- **Documentation & Tooling**:
  - Added `ARCHITECTURE.md`.
  - Updated `AGENTS.md` for `oregl` cross-platform WASM + Windows SDL3/OpenGL workflow.
  - Updated `build.ps1` with `check`, `test`, `wasm`, `native`, `serve`, `run`, `release`, `debug`, and `clean` actions.
  - Restructured workspace by removing unused template `src/` and ignoring `ref/` (clones `regl` into `ref/regl` as reference).
