# `oregl` Documentation Hub

Welcome to the `oregl` documentation. Choose the path that matches where you are starting:

---

## Beginner Path (Zero → Cross-Platform App)

1. **[Getting Started](getting_started.md)** — Integrating `oregl` (`shared:`, `-collection`, `vendor/`), `examples/minimal` starter template, Native SDL3/GLFW + WebGL2 bootstrapping, standalone `index.html`, exact `odin build` CLI commands, Hello Fullscreen/Indexed Mesh/Textures/UBOs (`transient_alloc_ubo`), virtual `#include` modules & shader hot-reload, and `#load` + `vendor:stb/image` PNG loading.
2. **[Commands, State & Scopes](commands_and_state.md)** — Generational handle mental model, override precedence stack (`default < scope < Command_Desc < Draw_Args`), `pass_begin`/`pass_end` render passes, safe state builders, `draw_batch`, instancing, `Transient_Buffer`, live shader hot-reload, MRT/MSAA/Cube FBOs, `Validation_Mode`/`Debug_Callback`, and profiling.
3. **[Shader Pipeline: Authoring, Codegen, Validation & Hot-Reload](shader_pipeline.md)** — Organizing `.vert`/`.frag`/`.glsl` files with `#include`, optional Sokol-style `tools/shdc` standalone CLI (`-dir`, `-root`, `-oregl`, `-check`, `std140` UBOs, typed uniforms), Vulkan SDK `glslangValidator` (cross-platform PowerShell `.\build.ps1 shaders` / `pwsh ./build.ps1 shaders`), `#load` + `Shader_Watcher` live reload, and VS Code / Cursor / Neovim / Zed / Helix LSP configs.
4. **[Troubleshooting & "Why Is My Screen Black?"](troubleshooting.md)** — Top 8 rendering failure modes (`Validation_Mode`, `ctx.last_error`, FBO feedback loops, zero-initialized state structs, mipmaps, culling, `std140`, integer textures/clears, HiDPI) and WebGL2 capability gotchas.
5. **[API Snippets Cookbook](snippets.md)** — Copy-pasteable Odin usage examples mirroring every section of `api_reference.md`, including side-by-side shader workflows **without `tools/shdc`** and **with `tools/shdc`**.

---

## Advanced & Engine-Architect Path

1. **[Architecture, Performance & Testing Contracts](architecture_and_perf.md)** — Zero-value enum defaults, fixed `MAX_*` caps, allocation contract & uniform lookup cost, FBO attachment ref-counting, Dear ImGui/raw-GL `refresh()` interop, shader preprocessor & program cache keys, and headless `Mock` backend testing (`oregl.mock_state`).
2. **[Modern Rendering Patterns ("AZDO-Lite")](modern_rendering.md)** — Programmable Vertex Pulling (`RGBA32UI` + zero-EBO `R32UI` index pulling, flat wireframes, procedural wide lines/ribbons), ubershaders & single-stage scoping, pseudo-bindless `Tex_2D_Array`, Visibility Buffers, Cascaded Shadow Maps with hardware PCF, occlusion culling, and mobile TBDR `framebuffer_invalidate`.
3. **[Sorted Render Queue Pattern](render_queue.md)** — Building a ~70-line frame-local opaque/transparent sorting queue with 64-bit sort keys, `context.temp_allocator` lifetime safety, `oregl` scope integration, `draw_batch` coalescing, and auto-instancing via `Transient_Buffer`.
4. **[GPGPU Compute Tutorial](gpgpu_tutorial.md)** — 2D/MRT `Ping_Pong` + `Compute_Pass`, 3D `Ping_Pong_3D`, `Reduction_Pyramid` (`reduction_run_gpu`), `Scatter_Pass`, `Prefix_Scan`, `TF_Ping_Pong` (Interleaved, SOA & live reload), and `Async_Readback` + `Fence_Sync`.
5. **[GPGPU & Pixel Readback Deep Dive](gpgpu_readback.md)** — Internal mechanics of WebGL2 / Desktop GL `read_pixels`, PBO staging, and format repacking.

---

## Reference & Platform Specs

- **[API Reference](api_reference.md)** — Complete procedure signatures, descriptor structs, `Uniform_Value` union, and `Context` / `Limits` / `Stats` telemetry.
- **[Hard Platform & Specification Limits](platform_limits.md)** — Non-eliminable WebGL2, OpenGL 3.3 Core, browser privacy, and upstream Odin SDK limits.
- **[Browser & Backend Compatibility](browser_compatibility.md)** — Tested browser matrix (Chromium, Firefox, Edge, Safari), browser-specific WebGL2 quirks/mitigations, and cross-browser verification checklist.
- **[Limitations & Resolution Log](limitations.md)** — Upstream SDK tracking, deep-audit history, and `regl` parity notes.
- **[Repository Architecture](../ARCHITECTURE.md)** & **[Changelog](../CHANGELOG.md)**.
