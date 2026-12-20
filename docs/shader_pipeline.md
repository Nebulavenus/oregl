# Shader Pipeline: Authoring, Validation, LSP & Live Hot-Reload

`oregl` provides a desktop-first, zero-overhead shader authoring workflow that works identically for single-binary **WebGL2 (`js_wasm32`)** and **Desktop OpenGL 3.3 Core** builds:

1. **Author shaders as real `.vert`, `.frag`, and `.glsl` files** for full editor syntax highlighting, LSP completion/navigation, and inline diagnostics.
2. **Generate type-safe Odin bindings (`tools/shdc` / `.\build.ps1 shdc`)** directly from GLSL (Sokol-style single source of truth): `#load` constants, `shdc_register_includes`/`shdc_unregister_includes`, exact `#align(16)` `std140` Odin UBO structs with compile-time `#assert(size_of/offset_of)`, `ATTR_*` / `UB_*` constants, typed `<Program>_Uniforms` + zero-alloc `<program>_bindings` builders, and `shdc_watch_*` helpers.
3. **Validate early at build time** (`.\build.ps1 shaders` / `.\build.ps1 check`) using `oregl_shdc -check` + Vulkan SDK's **`glslangValidator`** across WebGL2 ES 3.00, Desktop GL 3.30 Core, `#include` resolution, and vertex+fragment stage linking.
4. **Live hot-reload on file save** on desktop via `oregl.Shader_Watcher` (with reload event callbacks, directory/batch helpers, and zero-cost no-op stubs on `js_wasm32`).

---

## 1. File Conventions & Editor-Compatible `#include`

Organize shaders under a `shaders/` directory next to your Odin package (for example, [`examples/render3d_rt/shaders/`](../examples/render3d_rt/shaders) or [`examples/demo_shared/shaders/`](../examples/demo_shared/shaders)):

- `*.vert` — Vertex shaders (`#version 300 es`).
- `*.frag` — Fragment shaders (`#version 300 es`).
- `*.glsl` — Reusable `#include` snippet modules (UBOs, material evaluation, noise, tonemapping).
- `shaders.json` — Optional stage-linking manifest validated by `.\build.ps1 shaders`.

### Writing Portable `#include` Directives

In any `.vert` or `.frag` file that uses `#include`, declare `#extension GL_GOOGLE_include_directive : enable` right after `#version 300 es`:

```glsl
#version 300 es
#extension GL_GOOGLE_include_directive : enable
precision highp float;

#include "gothic_materials.glsl"
#include "pcg3d.glsl"
```

- **Editors & `glslangValidator`** resolve `#include` natively (go-to-definition, hover, autocomplete, diagnostics).
- **`oregl/shader.odin`** expands registered `#include` modules via `shader_register_include`, **automatically strips `#extension GL_GOOGLE_include_directive ...`** on both WebGL2 and Desktop GL 3.3 Core, and adapts `#version 300 es` → `#version 330 core` on Desktop GL.

---

## 2. Sokol-Style Shader Reflection Codegen (`tools/shdc`)

`tools/shdc` (`build/oregl_shdc.exe`) is a **pure-Odin, zero-dependency** build-time shader reflection generator inspired by `sokol-shdc`. It parses every `*.glsl`, `*.vert`, `*.frag`, and `shaders.json` in a shader folder and emits a single deterministic `shaders_gen.odin` file so GLSL remains the single source of truth.

> **100% Optional**: `package oregl` has zero dependency on `tools/shdc`. Skip codegen whenever you prefer inline GLSL strings, runtime-assembled shaders, or manual bindings — see [Section 5: Using `oregl` Without `tools/shdc`](#5-using-oregl-without-toolsshdc-100-optional) and the complete cookbook in [`docs/snippets.md`](snippets.md#shader-workflows-without-toolsshdc-manual-vs-with-toolsshdc).

### Pipeline Architecture

```mermaid
flowchart LR
    GLSL["shaders/*.glsl, *.vert, *.frag + shaders.json"] --> SHDC["oregl_shdc (tools/shdc)"]
    GLSL --> VAL["glslangValidator (validate_shaders.ps1)"]
    SHDC --> GEN["shaders_gen.odin (#load, std140 UBOs, Uniforms, Watchers)"]
    VAL -->|"ES 3.00 + GL 330 + stage link"| CHECK["build.ps1 check / shaders"]
    GEN -->|"compile-time #assert(size_of / offset_of)"| ODIN["Odin Compiler (native & js_wasm32)"]
    ODIN --> APP["Runtime oregl Context + optional Shader_Watcher"]
```

### CLI Commands

```powershell
# Build standalone oregl_shdc for an external project:
odin build path/to/oregl/tools/shdc -out:oregl_shdc

# Regenerate shaders_gen.odin in this repo (Windows / Linux & macOS PowerShell):
.\build.ps1 shdc
pwsh ./build.ps1 shdc

# Regenerate + validate all shaders with glslangValidator:
.\build.ps1 shaders

# Verify generated files are up to date (CRLF-safe; also run by .\build.ps1 check):
.\build.ps1 shdc -check

# External project usage:
# -all scans examples/ if present, otherwise scans '.' (skipping .*, build/, ref/, node_modules/)
oregl_shdc -root src -oregl shared:oregl/oregl
oregl_shdc -dir path/to/shaders -out path/to/shaders_gen.odin -pkg my_pkg -oregl shared:oregl/oregl
oregl_shdc -dir path/to/shaders -check
oregl_shdc -help
```

### How `tools/shdc` Works

1. **Discovery & Manifest (`shaders.json`)**:
   - `-all` scans `examples/**/shaders/` when `examples/` exists (or `.` otherwise), skipping hidden directories (`.*`), `build/`, `ref/`, and `node_modules/`. Use `-root <dir>` to pick another scan root, or `-dir <path>` to target specific folders directly.
   - `shaders.json` supports:
     ```json
     {
       "package": "my_renderer",
       "out": "../shaders_gen.odin",
       "oregl_import": "../../oregl",
       "defines": ["MAX_LIGHTS=16"],
       "links": [
         { "name": "gbuffer_inst", "vert": "gbuffer_inst.vert", "frag": "gbuffer.frag", "defines": ["USE_INSTANCING=1"] },
         { "name": "sim", "vert": "@fullscreen", "frag": "sim.frag" }
       ],
       "tf_shaders": [
         { "name": "particle_tf", "vert": "particle_tf.vert" }
       ]
     }
     ```
   - **Auto-linking parity**: Any matching `<stem>.vert` + `<stem>.frag` pair not listed in `links` is auto-paired as program `<stem>` (matching `validate_shaders.ps1`). Any remaining unpaired `.vert` file with top-level `out` varyings is automatically reflected as a Transform Feedback shader.
2. **Static Reflection & Hard Validation**:
   - Strips comments, recursively expands `#include "..."` files from disk (detecting cycles up to depth 16), and evaluates `#define`, `const int`/`uint`, and `shaders.json` `"defines"` integer expressions (`+`, `-`, `*`, `/`, `%`, `<<`, `>>`, hex, parentheses) for array lengths and `layout(location = EXPR)`.
   - Deduplicates `struct` and `layout(std140) uniform` blocks across stages and **fails loudly** on conflicting definitions, non-`std140` / `row_major` UBO qualifiers, unresolved UBO array constants, duplicate program names, keyword-sanitization collisions, or unknown uniform types.
   - Computes exact GLSL `std140` alignments/offsets (inserting collision-free `_padN` fields and rounding struct/array strides to 16 bytes) and emits compile-time `#assert(size_of(...))` and `#assert(offset_of(...))` checks verified by the Odin compiler itself.
3. **Generated Symbols (`shaders_gen.odin`)**:

| Generated Symbol | Purpose |
| --- | --- |
| `SHDC_SHADER_DIR` | Forward-slash relative path for `shader_watcher_set_base_dir` |
| `SHDC_INC_*`, `SHDC_VERT_*`, `SHDC_FRAG_*` | `#load("shaders/...", string)` embedded source constants |
| `shdc_register_includes(ctx)` / `shdc_unregister_includes(ctx)` | Registers/unregisters every `*.glsl` include in the directory |
| `UB_<BLOCK>` & `<Block>_UBO` (`<Struct>_Std140`) | Exact `#align(16)` `std140` UBO & nested structs with `#assert(size_of/offset_of)` |
| `ATTR_<PROG>_<NAME> :: i32(loc)` | Reflected `layout(location = N)` vertex attribute indices |
| `TF_<PROG>_VARYINGS :: [K]string{...}` | Transform Feedback vertex output varying names (ignoring function `out` params) |
| `U_<PROG>_<NAME> :: "<glsl_name>"` | Exact GLSL uniform name constants (for `compute_pass_step` / `draw_u`) |
| `<Prog>_Uniforms` & `<Struct>_Uniforms` | Typed partial-update structs with `Maybe(T)` fields, `Maybe(oregl.Sampled_Texture)` samplers, `[K]Maybe(oregl.Sampled_Texture)` sampler arrays, and nested struct uniforms |
| `<prog>_bindings(u) -> [N]oregl.Uniform_Binding` | Zero-allocation stack array packing set fields contiguously (flattening `"u_tex[i]"` and `"u_mat.field"` leaf names; unused slots are skipped by `oregl`) |
| `shdc_watch_<prog>(...)` | Overloaded `Shader_Watch_Entry` builder (`Compute_Pass` / `Command_Handle` for `@fullscreen`, `Command_Handle` / `Scatter_Pass` for vert+frag, `^TF_Ping_Pong` for TF) |

### What `tools/shdc` Simplifies (Before vs. After)

| Boilerplate Eliminated | Without `tools/shdc` (Manual) | With `tools/shdc` (`shaders_gen.odin`) |
| --- | --- | --- |
| Shader `#load` boilerplate | Hand-maintained `shaders.odin` list + manual `shader_register_include` per `.glsl` | Auto-generated `SHDC_*` constants + `shdc_register_includes(ctx)` |
| `std140` UBO layout drift | Manual `#align(16)` structs, `_pad` math, silent GPU misalignment on edit | Auto-generated `<Block>_UBO` with `#assert(size_of/offset_of)` |
| Uniform name & type typos | Raw `"u_texel"` strings + runtime `Uniform_Value` type mismatches | Typed `<Prog>_Uniforms` (`Maybe(T)`) checked by Odin at compile time |
| Static vs. dynamic split | Duplicate binding arrays or manual index tracking | Same `<prog>_bindings({...})` for `command_create`, `draw`, and `compute_pass_step` |
| Sampler / FBO / `Sampler_Handle` | Separate `Texture_Handle` vs `Framebuffer_Handle` + `sampler` field wiring | Unified `Maybe(oregl.Sampled_Texture)` (`{source = fbo, sampler = s}`) |
| Attribute & TF varyings | Magic `location = 4` integers and `{"v_pos", "v_vel"}` string arrays | `ATTR_<PROG>_*` and `TF_<PROG>_VARYINGS` |
| Hot-reload wiring | Manual `{command = cmd, vert_path = "...", frag_path = "..."}` entries | `shdc_watch_<prog>(cmd)` |

```odin
// BEFORE (manual): hand-maintained UBO padding, raw strings, magic locations
Camera_UBO :: struct #align(16) {
    view_proj: matrix[4, 4]f32,
    cam_pos:   [3]f32,
    _pad0:     f32,
}
cmd, _ := oregl.command_create(ctx, oregl.Command_Desc{
    vert     = #load("shaders/mesh.vert", string),
    frag     = #load("shaders/mesh.frag", string),
    ubos     = {{block_name = "CameraBlock", buffer = cam_buf}},
    uniforms = {{name = "u_albedo", value = albedo_tex, sampler = lin_samp}},
})
_ = oregl.draw_u(ctx, cmd, {name = "u_exposure", value = f32(1.2)}, {name = "u_shadow", value = shadow_fbo})

// AFTER (with tools/shdc): zero raw strings, compile-time checked types & UBO layout
static_u := mesh_bindings({u_albedo = {source = albedo_tex, sampler = lin_samp}})
cmd, _ := oregl.command_create(ctx, oregl.Command_Desc{
    vert     = SHDC_VERT_MESH,
    frag     = SHDC_FRAG_MESH,
    ubos     = {{block_name = UB_CAMERA_BLOCK, buffer = cam_buf}},
    uniforms = static_u[:],
})
dyn_u := mesh_bindings({u_exposure = f32(1.2), u_shadow = {source = shadow_fbo}})
_ = oregl.draw(ctx, cmd, {uniforms = dyn_u[:]})
```

### Scope & Trade-Offs

- **Static parser (no `#ifdef` branch evaluation)**: `tools/shdc` parses all top-level declarations in a shader without evaluating `#if`/`#ifdef` guards. Always pair it with `.\build.ps1 shaders` (`glslangValidator`) for full GLSL preprocessing and cross-stage semantic validation.
- **Fixed stack array return (`[N]oregl.Uniform_Binding`)**: `<prog>_bindings(u)` returns a zero-alloc fixed array sized to the program's total leaf uniform slots; omitted `Maybe(T)` fields leave trailing empty slots that `oregl` skips cleanly (`len(name) == 0`).
- **Only `std140` column-major UBOs**: `layout(shared)`, `layout(packed)`, and `layout(row_major)` UBO blocks are rejected with a clear error because their offsets are driver-dependent or non-canonical.

---

## 3. Build-Time Validation (`glslangValidator`)

### Why `glslangValidator` Instead of `glslc`?
Both tools ship with the Vulkan SDK (`%VULKAN_SDK%\Bin\glslangValidator.exe` on Windows, `$VULKAN_SDK/bin/glslangValidator` on Linux/macOS). `glslc --target-env=opengl` always compiles to SPIR-V, which rejects WebGL2 `#version 300 es` shaders (requiring `#version 310 es`+, explicit `layout(binding=...)` on every UBO/sampler, and `layout(location=...)` on every input/output/uniform). **`glslangValidator`** natively validates WebGL2 `#version 300 es`, Desktop `#version 330 core`, `#include` via `-I`, and vertex+fragment stage linking via `-l` without SPIR-V restrictions.

### Running Validation

```powershell
# Validate all shaders (ES 3.00, GL 330 core adaptation, #include, and stage linking)
.\build.ps1 shaders

# Full project check (runs shader validation + all native & js_wasm32 Odin targets)
.\build.ps1 check

# Fail hard if glslangValidator is missing:
.\build.ps1 shaders -Strict
```

### Stage Link Manifest (`shaders.json`)

Place an optional `shaders.json` inside any `shaders/` folder to validate multi-stage link pairs (catching mismatched `out`/`in` varying names, types, `flat` qualifiers, or UBO definitions at build time):

```json
{
  "links": [
    { "name": "gbuffer_inst", "vert": "gbuffer_inst.vert", "frag": "gbuffer.frag" },
    { "name": "sim", "vert": "@fullscreen", "frag": "sim.frag" }
  ]
}
```

- `"vert": "@fullscreen"` links a `Compute_Pass` fragment shader against `oregl.GPGPU_FULLSCREEN_VERT` (`out vec2 v_uv`).
- Optional `"defines": ["USE_SKINNING=1"]` passes `-D` defines to `glslangValidator`.
- Any matching `<name>.vert` + `<name>.frag` pair not listed in `shaders.json` is auto-linked automatically.

---

## 4. Dual `#load` + Live `Shader_Watcher` Hot-Reload

Use the generated `shaders_gen.odin` constants and attach `oregl.Shader_Watcher` so editing and saving any `.vert`, `.frag`, or `.glsl` file on desktop reloads the running GPU program automatically (while compiling to a zero-overhead no-op on `js_wasm32`):

```odin
shdc_register_includes(ctx)
cmd, _ := oregl.command_create(ctx, oregl.Command_Desc{
	vert = SHDC_VERT_GBUFFER_INST,
	frag = SHDC_FRAG_GBUFFER,
	vao  = mesh_vao,
})

watcher := oregl.shader_watcher_init(ctx, poll_interval_s = 0.25)
oregl.shader_watcher_set_base_dir(&watcher, SHDC_SHADER_DIR)
oregl.shader_watcher_set_callback(&watcher, on_shader_reload)
_ = oregl.shader_watcher_watch_includes_dir(&watcher)
_ = oregl.shader_watcher_watch_batch(&watcher, {
	shdc_watch_gbuffer_inst(cmd),
})

// Each frame:
reloaded, failed := oregl.shader_watcher_poll(&watcher, f64(dt))

// Cleanup:
oregl.shader_watcher_destroy(&watcher)
shdc_unregister_includes(ctx)
```

- When a watched `.glsl` include changes on disk, `shader_watcher_poll` re-registers it and automatically calls `shader_reload_all_using_includes` plus `tf_ping_pong_reload_shader` on any watched `TF_Ping_Pong` referencing `#include`.
- If a saved edit contains a GLSL syntax/link error, reload fails **atomically** (keeping the previous working shader active on screen) and reports the driver log via `ctx.last_error` / `Debug_Callback`.
- If a standalone release binary runs outside the source tree where disk paths don't exist, `Shader_Watcher` stays silently idle with zero errors.

---

## 5. Using `oregl` Without `tools/shdc` (100% Optional)

You never need `tools/shdc` to use `oregl`. Skip codegen whenever:
- You are writing a small single-file prototype or a handful of shaders (`examples/showcase/` uses inline GLSL strings with zero codegen).
- Your shaders are generated or concatenated dynamically at runtime.
- You prefer managing `#load(...)`, `Uniform_Binding`, `UBO_Binding`, `Shader_Watcher`, and `#align(16)` structs explicitly in Odin.

Every runtime feature — GLSL ES 3.00 → GL 3.3 Core adaptation, virtual `#include` modules, `#line`-mapped error snippets, global `Shader_Define`s, `Shader_Watcher` live hot-reload, `oregl.uniform_sampler` (`Sampled_Texture`), and link-time uniform/UBO validation — lives inside `package oregl` itself.

See [`docs/snippets.md`](snippets.md#shader-workflows-without-toolsshdc-manual-vs-with-toolsshdc) for complete copy-pasteable no-codegen snippets (inline strings, manual `#load` + `std140` UBOs, manual `Shader_Watcher` + global defines, and manual GPGPU `Compute_Pass` / `TF_Ping_Pong`) alongside their `tools/shdc` equivalents.

---

## 6. Editor Highlighting, LSP & Diagnostics Setup

### Installing `glsl_analyzer` (Optional Full GLSL LSP)
`glslangValidator` (from the Vulkan SDK) provides exact Khronos syntax/type/link checking; [`glsl_analyzer`](https://github.com/nolanderc/glsl_analyzer) adds fast LSP autocomplete, hover docs, signature help, and `#include` go-to-definition across all editors below.

- **Windows (GitHub Releases)**: Download `x86_64-windows.zip` from `https://github.com/nolanderc/glsl_analyzer/releases` and place `glsl_analyzer.exe` on `PATH` (or install via Scoop/Nix/building with Zig).

### VS Code / Cursor (Preconfigured in `.vscode/`)
This repository ships [`.vscode/extensions.json`](../.vscode/extensions.json) and [`.vscode/settings.json`](../.vscode/settings.json):
- **Extensions**: `nolanderc.glsl-analyzer` (LSP), `dtoplak.vscode-glsllint` (`glslangValidator` live squiggles), `slevesque.shader` (syntax highlighting).
- `glsllint.glslangValidatorArgs` includes `-l` and `-I` include directories so `glslangValidator` resolves `#include` directives inline.

### Neovim (`nvim-lspconfig` + `nvim-treesitter`)
Add to your Neovim Lua config (`init.lua`):

```lua
-- Tree-sitter highlighting: :TSInstall glsl
vim.filetype.add({
  extension = { vert = "glsl", frag = "glsl", glsl = "glsl" },
})

-- LSP via nvim-lspconfig (Neovim 0.11+ vim.lsp.enable or lspconfig.glsl_analyzer.setup)
if vim.lsp.enable then
  vim.lsp.enable("glsl_analyzer")
else
  require("lspconfig").glsl_analyzer.setup({})
end
```

### Zed (Preconfigured in `.zed/settings.json`)
[`.zed/settings.json`](../.zed/settings.json) maps `vert`, `frag`, and `glsl` to GLSL with `glsl_analyzer`. Install the **GLSL** extension from Zed's extension gallery for tree-sitter highlighting.

### Helix (Preconfigured in `.helix/languages.toml`)
[`.helix/languages.toml`](../.helix/languages.toml) wires `glsl_analyzer` to `["glsl", "vert", "frag"]`. Run `hx --grammar fetch && hx --grammar build` if the GLSL tree-sitter grammar is not yet compiled.
