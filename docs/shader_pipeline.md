# Shader Pipeline: Authoring, Validation, LSP & Live Hot-Reload

`oregl` provides a desktop-first, zero-overhead shader authoring workflow that works identically for single-binary **WebGL2 (`js_wasm32`)** and **Desktop OpenGL 3.3 Core** builds:

1. **Author shaders as real `.vert`, `.frag`, and `.glsl` files** for full editor syntax highlighting, LSP completion/navigation, and inline diagnostics.
2. **Generate type-safe Odin bindings (`tools/shdc` / `.\build.ps1 shdc`)** directly from GLSL (Sokol-style single source of truth): `#load` constants, `shdc_register_includes`/`shdc_unregister_includes`, exact `#align(16)` `std140` Odin UBO structs with compile-time `#assert(size_of/offset_of)`, `ATTR_*` / `UB_*` constants, typed `<Program>_Uniforms` + zero-alloc `<program>_bindings` builders, and `shdc_watch_*` helpers.
3. **Validate early at build time** (`.\build.ps1 shaders` / `.\build.ps1 check`) using `oregl_shdc -check` + Vulkan SDK's **`glslangValidator`** across WebGL2 ES 3.00, Desktop GL 3.30 Core, `#include` resolution, and vertex+fragment stage linking.
4. **Live hot-reload on file save** on desktop via `oregl.Shader_Watcher` (with reload event callbacks, directory/batch helpers, and zero-cost no-op stubs on `js_wasm32`).

---

## 1. File Conventions & Editor-Compatible `#include`

Organize shaders under a `shaders/` directory next to your Odin package (for example, [`examples/gothic_rt/shaders/`](../examples/gothic_rt/shaders) or [`examples/demo_shared/shaders/`](../examples/demo_shared/shaders)):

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

`tools/shdc` (`build/oregl_shdc.exe`) parses every `*.glsl`, `*.vert`, `*.frag`, and `shaders.json` in a shader directory and emits a single `shaders_gen.odin` file so GLSL stays the single source of truth:

```powershell
# Regenerate shaders_gen.odin for all examples/**/shaders directories:
.\build.ps1 shdc

# Regenerate + validate all shaders with glslangValidator:
.\build.ps1 shaders

# Verify generated files are up to date (also run automatically by .\build.ps1 check):
.\build.ps1 shdc -check

# Target a single custom shader directory:
.\build.ps1 shdc -dir path/to/shaders -out path/to/shaders_gen.odin -pkg my_pkg -oregl ../../oregl
```

What `shaders_gen.odin` generates:
- **`SHDC_SHADER_DIR`, `SHDC_INC_*`, `SHDC_VERT_*`, `SHDC_FRAG_*`**: `#load` shader source constants (no hand-maintained `shaders.odin`).
- **`shdc_register_includes(ctx)` / `shdc_unregister_includes(ctx)`**: one-call include registration for all `*.glsl` files in the directory.
- **Exact `std140` Odin UBO structs (`<Block>_UBO` + `UB_<BLOCK>`) and nested structs (`<Struct>_Std140`)**: resolves `#include`s, `#define`s, and `const int` array sizes, inserts explicit `_padN` fields for GLSL `std140` alignment gaps/tail padding, enforces `#align(16)`, rejects conflicting block definitions across shaders, and emits compile-time `#assert(size_of(...))` and `#assert(offset_of(...))` checks.
- **Per-program reflection**:
  - `ATTR_<PROG>_<NAME>` vertex attribute location constants and `U_<PROG>_<NAME>` uniform name constants (ideal for `compute_pass_step` state uniform names).
  - `TF_<PROG>_VARYINGS :: [K]string{...}` Transform Feedback varying name arrays for unpaired `.vert` TF shaders.
  - Partial-update `<Prog>_Uniforms` structs with `Maybe(T)` fields (and `Maybe(oregl.Sampled_Texture)` for samplers accepting `Texture_Handle`, `Framebuffer_Handle`, or `Framebuffer_Cube_Handle` + optional `Sampler_Handle`) paired with zero-allocation `<prog>_bindings(u)` returning `[N]oregl.Uniform_Binding` (empty trailing slots are skipped cleanly by `oregl`, so the same helper works for static subsets in `command_create`, per-frame subsets in `draw`, and `extra_uniforms` in `compute_pass_step`).
  - `shdc_watch_<prog>(...)` helpers for `shader_watcher_watch_batch`.

---

## 3. Build-Time Validation (`glslangValidator`)

### Why `glslangValidator` Instead of `glslc`?
Both tools ship with the Vulkan SDK (`%VULKAN_SDK%\Bin\`). `glslc --target-env=opengl` always compiles to SPIR-V, which rejects WebGL2 `#version 300 es` shaders (requiring `#version 310 es`+, explicit `layout(binding=...)` on every UBO/sampler, and `layout(location=...)` on every input/output/uniform). **`glslangValidator`** natively validates WebGL2 `#version 300 es`, Desktop `#version 330 core`, `#include` via `-I`, and vertex+fragment stage linking via `-l` without SPIR-V restrictions.

### Running Validation

```powershell
# Validate all shaders (ES 3.00, GL 330 core adaptation, #include, and stage linking)
.\build.ps1 shaders

# Full project check (runs shader validation + all 14 native & js_wasm32 Odin targets)
.\build.ps1 check

# Fail hard if glslangValidator is missing on a CI machine:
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

## 5. Editor Highlighting, LSP & Diagnostics Setup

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
