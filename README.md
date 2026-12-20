# `oregl`

An idiomatic Odin port of [regl](https://github.com/regl-project/regl) targeting **WebGL2 (`js_wasm32`)** and **Desktop OpenGL 3.3 Core (`vendor:OpenGL` + `vendor:sdl3`)**, with a recording **Mock** backend for headless unit testing and first-class **GPGPU** compute primitives.

`oregl` replaces OpenGL's error-prone global state machine with two explicit abstractions — **Resources** (generational handles) and **Commands** (declarative draw calls with `Maybe(T)` state overrides and stackable scopes) — verified leak-free under Odin's tracking allocator.

## Highlights

| Area | Capabilities |
| --- | --- |
| **Targets** | WebGL2 (`js_wasm32` via `vendor:wasm/WebGL`), Desktop OpenGL 3.3 Core (`!js` via `vendor:OpenGL` + `vendor:sdl3`), and headless `Mock` backend. |
| **Safe Handles** | Generational `{id, gen}` handles (`Buffer_Handle`, `Texture_Handle`, `Framebuffer_Handle`, `VAO_Handle`, `Command_Handle`, etc.) prevent use-after-free and tear down cleanly in reverse dependency order on `oregl.destroy`. |
| **Stateless Pipeline** | Full WebGL2 pipeline state diffing (`Pipeline_State`), `Maybe(T)` `State_Overrides`, scoped `pass_begin`/`pass_end` render passes (`Pass_Desc` with float/i32/u32 clears, MSAA resolve, and TBDR invalidate), composable `scope_begin`/`scope_end`/`scope_call`, invariant-hoisted `draw_batch`, hardware instancing, matrix attributes, and `Transient_Buffer` vertex/index/auto-aligned UBO (`transient_alloc_ubo`) streaming rings. |
| **Portable Shaders** | Write canonical GLSL ES 3.00 (`#version 300 es`) once — `oregl` resolves virtual `#include` modules (`shader_register_include`), adapts to `#version 330 core` on Desktop GL, maps compile/link errors back to original files/lines, supports context-wide global `Shader_Define`s, atomic live hot-reload (`Shader_Watcher` + callbacks), and optional Sokol-style GLSL→Odin codegen (`tools/shdc` / `.\build.ps1 shdc`) for `std140` UBOs and typed uniforms. |
| **Textures & FBOs** | 2D, Cube, 2D-Array, 3D, compressed (`ETC2`/`BC1`/`BC3`/`ASTC`), integer/float/depth formats (incl. `.RGBA8UI`/`.RGBA16UI`), hardware `Sampler` objects, LRU texture-unit caching, MRT/MSAA/layered `Framebuffer`s, shared depth renderbuffers (`framebuffer_depth_renderbuffer`), `Framebuffer_Cube`, and PBO unpack uploads. |
| **GPGPU Toolkit** | `Ping_Pong` (2D / MRT), `Ping_Pong_3D` (layered 3D / 2D-Array), `Compute_Pass`, `Reduction_Pyramid` (`Sum`/`Min`/`Max`/`Avg` incl. NPOT and non-blocking `reduction_run_gpu`), `Scatter_Pass` (`GL_POINTS` scatter & emulated `.Add`/`.Min`/`.Max` atomics), `Prefix_Scan` (Hillis-Steele parallel inclusive prefix sum), `TF_Ping_Pong` (Interleaved & SOA Transform Feedback + live reload), and `Fence_Sync`-backed `Async_Readback` PBO rings. |
| **Validation, Profiling & Recovery** | Strict validation (`Validation_Mode`: `.Assert` in `-debug`, `.Strict` in release) with link-time uniform/UBO introspection, FBO feedback-loop detection, `Debug_Callback` / `KHR_debug` / `push_debug_group`, per-command CPU + GPU timer profiling (`EXT_disjoint_timer_query_webgl2` / GL 3.3 `TIME_ELAPSED`), hardware occlusion/TF queries (`query_is_pending`), and automatic WebGL2 context-loss resource recovery. |

---

## Using `oregl` in Your Project

`oregl` is **versionless** (track the latest commit) and targets **latest Odin**. It has **zero windowing-library dependency** — on `!js` it only depends on `vendor:OpenGL` (works with SDL3, SDL2, GLFW, Sokol, or any GL 3.3 Core loader), and on `js_wasm32` it only depends on `vendor:wasm/WebGL`.

### Option 1: Clone into Odin's `shared:` collection (Simplest)

```bash
git clone <repo-url> "$(odin root)/shared/oregl"
```

```odin
import oregl "shared:oregl/oregl"
```

### Option 2: `-collection` flag

```bash
odin build my_app -collection:oregl=path/to/oregl
```

```odin
import oregl "oregl:oregl"
```

*(Or point `-collection:oregl=path/to/oregl/oregl` directly if preferred.)*

### Option 3: Git submodule / vendoring

```bash
git submodule add <repo-url> vendor/oregl
```

```odin
import oregl "vendor/oregl/oregl"
```

---

## Quick Start

### Prerequisites
- **Latest [Odin](https://odin-lang.org/)** compiler on `PATH`.
- PowerShell (`.\build.ps1` on Windows, or `pwsh ./build.ps1` with PowerShell 7 on Linux/macOS). SDL3 is shipped with Odin's `vendor:sdl3` and staged into `build/` automatically on Windows.

### Build, Test, and Run Demos

```powershell
# Show all actions, flags, and demos (use `pwsh ./build.ps1 ...` on Linux/macOS)
.\build.ps1 help

# Library-only check (oregl native + js_wasm32, tools/shdc, tests)
.\build.ps1 check-lib

# Full check: library + shdc -check + GLSL validation (ES 3.00 + GL 330 + linking) + all examples
.\build.ps1 check
.\build.ps1 shdc                            # Optional Sokol-style GLSL -> shaders_gen.odin reflection codegen
.\build.ps1 shaders                         # Run shdc + glslangValidator ES 3.00 / GL 330 / stage-link check

# Run unit tests (Mock backend) + native SDL3/OpenGL GPU integration tests (0 leaks)
.\build.ps1 test

# Smoke-test all 5 native examples (--smoke-test + leak check) and build all native + WASM examples
.\build.ps1 smoke
.\build.ps1 examples
.\build.ps1 examples -Release

# Minimal starter template (rotating triangle, shared + native + wasm)
.\build.ps1 run-native -Demo minimal
.\build.ps1 run-native -Demo minimal --smoke-test
.\build.ps1 run-wasm -Demo minimal -Port 8080

# Full-Library Interactive Showcase (11 scenes, native SDL3/GL & WebGL2 + lil-gui)
.\build.ps1 run-native -Demo showcase
.\build.ps1 run-native -Demo showcase --smoke-test
.\build.ps1 run-wasm -Demo showcase -Port 8080
.\build.ps1 serve -Demo showcase -Port 8080

# Default demo (Gray-Scott reaction-diffusion GPGPU + Transform Feedback particles)
.\build.ps1 run-native                      # Native SDL3 + OpenGL 3.3 Core
.\build.ps1 run-native --smoke-test         # Headless GPU smoke test + leak check
.\build.ps1 run-wasm -Port 8080             # Build WebGL2 WASM and open in browser

# Render3D RT (Hybrid G-Buffer + Ray Tracing + XPBD Physics Engine)
.\build.ps1 run-native -Demo render3d_rt
.\build.ps1 run-native -Demo render3d_rt --smoke-test
.\build.ps1 run-wasm -Demo render3d_rt -Port 8080

# Render2D Pixel-Art Fluid + 4-Mode 2D Lighting/GI (Raymarch / JFA SDF / Radiance Cascades / Darkwood)
.\build.ps1 run-native -Demo render2d
.\build.ps1 run-native -Demo render2d --smoke-test
.\build.ps1 run-wasm -Demo render2d -Port 8080

# Optimized release builds (native + WASM for selected demo)
.\build.ps1 release
.\build.ps1 release -Demo showcase
.\build.ps1 release -Demo render3d_rt
.\build.ps1 release -Demo render2d

# GitHub Pages multi-demo gallery (release WASM builds -> build/pages/ and local orphan gh-pages branch)
.\build.ps1 pages
.\build.ps1 serve-pages -Port 8080
.\build.ps1 gh-pages                        # Updates local gh-pages branch (does not push)
```

---

## Minimal Example: Hello Triangle

The same rendering code runs unchanged on WebGL2 and Desktop OpenGL 3.3 Core:

```odin
package app

import "oregl"

VERT :: `#version 300 es
precision highp float;
layout(location = 0) in vec2 a_pos;
layout(location = 1) in vec3 a_col;
out vec3 v_col;
void main() {
    v_col = a_col;
    gl_Position = vec4(a_pos, 0.0, 1.0);
}
`

FRAG :: `#version 300 es
precision highp float;
in vec3 v_col;
out vec4 out_color;
void main() {
    out_color = vec4(v_col, 1.0);
}
`

Vertex :: struct {
    pos: [2]f32,
    col: [3]f32,
}

Renderer :: struct {
    vbo: oregl.Buffer_Handle,
    vao: oregl.VAO_Handle,
    cmd: oregl.Command_Handle,
}

renderer_init :: proc(ctx: ^oregl.Context) -> (r: Renderer, ok: bool) {
    verts := [3]Vertex{
        {pos = {-0.6, -0.5}, col = {1, 0.2, 0.2}},
        {pos = { 0.6, -0.5}, col = {0.2, 1, 0.2}},
        {pos = { 0.0,  0.6}, col = {0.2, 0.4, 1}},
    }

    r.vbo, ok = oregl.buffer_create_slice(ctx, verts[:], .Array, .Static_Draw, persistent = true)
    if !ok { return }

    attrs := [2]oregl.Attribute_Desc{
        {location = 0, buffer = r.vbo, size = 2, type = .F32, stride = size_of(Vertex), offset = offset_of(Vertex, pos)},
        {location = 1, buffer = r.vbo, size = 3, type = .F32, stride = size_of(Vertex), offset = offset_of(Vertex, col)},
    }
    r.vao, ok = oregl.vao_create(ctx, oregl.VAO_Desc{attributes = attrs[:], count = 3})
    if !ok { return }

    r.cmd, ok = oregl.command_create(ctx, oregl.Command_Desc{
        vert  = VERT,
        frag  = FRAG,
        vao   = r.vao,
        state = oregl.State_Overrides{
            depth = oregl.depth_state(enable = false, mask = false),
            cull  = oregl.cull_state(enable = false),
        },
    })
    return r, ok
}

renderer_frame :: proc(ctx: ^oregl.Context, r: ^Renderer, dt: f64) {
    oregl.begin_frame(ctx, dt)
    oregl.clear(ctx, oregl.Clear_Options{
        color = [4]f32{0.08, 0.09, 0.12, 1.0},
    })
    _ = oregl.draw(ctx, r.cmd)
}
```

See [docs/getting_started.md](docs/getting_started.md) for the complete native SDL3 and WebGL2 WASM entrypoints.

---

## Included Showcases

Live WebGL2 gallery (once `gh-pages` is pushed and enabled in GitHub Pages settings): <https://nebulavenus.github.io/oregl/>

0. **Minimal Starter Template** ([`examples/minimal`](examples/minimal), [`examples/minimal_native`](examples/minimal_native), [`examples/minimal_wasm`](examples/minimal_wasm)):
   - Clean copy-paste starting point: shared rotating-triangle renderer using `Backend_Kind.Auto`, `attributes_from_struct`, `buffer_create_slice`, and `draw_u`, with thin SDL3 native (`--smoke-test`) and WebGL2 WASM entrypoints.
1. **Full-Library Interactive Showcase** ([`examples/showcase`](examples/showcase), [`examples/showcase_native`](examples/showcase_native), [`examples/showcase_wasm`](examples/showcase_wasm)):
   - 11 interactive scenes on both Native SDL3 + OpenGL 3.3 Core (`.\build.ps1 run-native -Demo showcase`) and WebGL2 with offline-bundled `lil-gui`, live telemetry, capability inspection, and embedded technique guides (`.\build.ps1 run-wasm -Demo showcase`).
   - Covers Instanced PBR (`matrix_cols`, scopes, transparent sorting, live `command_reload_shader`), MRT Deferred + Post-Process (`pass_begin`, `transient_alloc_ubo`), PCF Shadow Maps + Samplers + `Tex_2D_Array`, Dynamic `Framebuffer_Cube` + Stencil Portals + `query_is_pending` Occlusion Queries, Programmable Vertex Pulling + Wide Lines + `R32UI` Visibility Buffer (`Pass_Desc.clear_color_u32`), 2D `Ping_Pong` + `reduction_run_gpu` + `Async_Readback`, 3D `Ping_Pong_3D` Raymarching, `TF_Ping_Pong` (`.Separate` SOA) Particles, `Scatter_Pass` Physarum + 64-Bin GPU Histogram, `Prefix_Scan` GPU Stream Compaction, and MSAA `resolve_fbo` + `texture_copy_from_framebuffer` + `Pixel_Unpack` PBO Streaming + 2-layer compressed `.Tex_2D_Array` partial-offset CPU/PBO `CompressedTexSubImage3D` verification + live `WEBGL_lose_context` recovery.
2. **Default GPGPU Demo** ([`examples/demo_shared`](examples/demo_shared), [`examples/native`](examples/native), [`examples/wasm`](examples/wasm)):
   - Gray-Scott reaction-diffusion PDE on a `Ping_Pong` `RGBA32F` grid (`Compute_Pass`).
   - 512 GPU-simulated particles via `TF_Ping_Pong` Transform Feedback rendered with scoped additive instancing.
   - `Reduction_Pyramid` GPU sum verification and built-in GPU self-test.
3. **Render3D RT (Hybrid G-Buffer + Ray Tracing + XPBD Physics Engine)** ([`examples/render3d_rt`](examples/render3d_rt), [`examples/render3d_rt_native`](examples/render3d_rt_native), [`examples/render3d_rt_wasm`](examples/render3d_rt_wasm)):
   - Instanced 4-MRT G-Buffer (`RGBA32F` + 3× `RGBA16F` + `Depth24`) with unjittered motion vectors.
   - Binned SAH 2-level BVH (`BLAS` + `TLAS`) for triangle-mesh braziers, `16×8×16` `.RGBA8UI` 3D light grid, and Lightweight ReSTIR DI.
   - Blue-noise disk-sampled soft sun and torch/orb area shadows, 1-bounce GI + screen-space radiance feedback, volumetric god-rays, depth-weighted TAA with toggleable sub-pixel jitter, shared-depth forward sparks (`Transient_Buffer`), deterministic XPBD rigid-body + cloth physics, and live GPU/CPU telemetry.
4. **Render2D Pixel-Art Fluid & 4-Mode 2D Lighting/GI** ([`examples/render2d`](examples/render2d), [`examples/render2d_native`](examples/render2d_native), [`examples/render2d_wasm`](examples/render2d_wasm)):
   - `320×180` pixel-art 2D fluid smoke simulation (`160×90` advection + vorticity + wall deflection), 4-MRT instanced sprites, mirrored water reflections, and multi-stage bloom + CRT/film-grain presentation.
   - 4 selectable lighting/GI engines (`Raymarch_28`, `JFA_SDF`, 2-level/4-level `Radiance_Cascades`, and `Generic_Raymarch`) plus a 4-room interactive Darkwood horror showcase.

---

## Documentation

Browse the full **[Documentation Hub](docs/README.md)**, or jump straight to a guide:

### Tutorials & Guides
- **[Getting Started](docs/getting_started.md)** — Bootstrapping WebGL2 & Native SDL3, CLI build commands, standalone `index.html`, PNG asset loading, indexed meshes, textures/samplers, UBOs, and context-loss recovery.
- **[Commands, State & Scopes](docs/commands_and_state.md)** — Precedence rules, `State_Overrides`, `pass_begin`/`pass_end` render passes, nested scopes, `draw_batch`, instancing, `Transient_Buffer` (vertex/index & `transient_alloc_ubo`), live shader hot-reload, MRT/MSAA/Cube framebuffers, strict validation, profiling, and Mock unit testing.
- **[Shader Pipeline, LSP & Hot-Reload](docs/shader_pipeline.md)** — Authoring `.vert`/`.frag`/`.glsl` files with `#include`, Vulkan SDK `glslangValidator` validation (`.\build.ps1 shaders`), `#load` + `Shader_Watcher` live reload, and VS Code / Cursor / Neovim / Zed / Helix LSP setup.
- **[Troubleshooting FAQ](docs/troubleshooting.md)** — "Why is my screen black?" checklist, `Validation_Mode` & `KHR_debug` diagnostics, `std140` rules, HiDPI, integer clears, and WebGL2 capability gotchas.
- **[GPGPU Compute Tutorial](docs/gpgpu_tutorial.md)** — 2D/MRT `Ping_Pong`, 3D `Ping_Pong_3D`, `Reduction_Pyramid` (`reduction_run_gpu`), `Scatter_Pass`, `Prefix_Scan`, `TF_Ping_Pong` (Interleaved, SOA & live reload), and `Async_Readback`.
- **[Modern Rendering Patterns](docs/modern_rendering.md)** — Programmable Vertex Pulling (EBO & zero-EBO `R32UI`, wide lines/wireframes), ubershaders & single-stage scoping, pseudo-bindless `Tex_2D_Array`, Visibility Buffers, CSM hardware PCF, occlusion culling, and TBDR invalidation.
- **[Sorted Render Queue Pattern](docs/render_queue.md)** — 64-bit opaque/transparent sorting, `context.temp_allocator` safety, `oregl` scope passes, `draw_batch` coalescing, and `Transient_Buffer` auto-instancing.
- **[API Reference](docs/api_reference.md)** — Complete `package oregl` procedures, descriptor structs, `Uniform_Value`, and `Context`/`Limits`/`Stats`.
- **[API Snippets Cookbook](docs/snippets.md)** — Copy-pasteable Odin usage examples mirroring every section of `api_reference.md`.

### Architecture, Contracts & Platform Reference
- **[Architecture, Performance & Testing Contracts](docs/architecture_and_perf.md)** — Enum defaults, fixed caps, allocation boundaries, FBO ref-counting, raw-GL `refresh()` interop, shader preprocessor contract, and `Mock` backend testing.
- **[Repository Architecture](ARCHITECTURE.md)** — Module breakdown, backend vtable, handle pool, state diffing, and coding conventions.
- **[GPGPU & Pixel Readback Deep Dive](docs/gpgpu_readback.md)** — How WebGL2/Desktop GL `read_pixels`, PBO `Async_Readback`, and format repacking work.
- **[Limitations & Resolution Log](docs/limitations.md)** — Upstream SDK notes, audit history, and `regl` parity status.
- **[Hard Platform & Spec Limits](docs/platform_limits.md)** — Non-eliminable WebGL2, OpenGL 3.3 Core, and browser constraints.
- **[Browser & Backend Compatibility](docs/browser_compatibility.md)** — Tested browser/ANGLE matrix, browser-specific WebGL2 quirks (e.g., Chromium PBO shadow-copy warning, Firefox timer gating), and cross-browser verification checklist.
- **[Changelog](CHANGELOG.md)** — Notable additions and fixes.

---

## License

MIT License — see [LICENSE](LICENSE). The declarative resource and command design was inspired by [regl](https://github.com/regl-project/regl) (original MIT notice included in [LICENSE](LICENSE)).
