# zee-plugins

Official plugin registry and showcase for the [Zee](https://github.com/kh813/zee) text editor.

Zee supports extensible plugins written in **Lua 5.4** (for text transformation, outlines, and custom workflows) alongside declarative TOML extensions for themes, syntax definitions, and UI localization packs.

> **Note**: WebAssembly (`.wasm`) plugins were retired in Zee `v0.4.0` in favor of Lua 5.4.

---

## 📦 Featured Plugins

| Plugin ID | Type | Description | Commands |
| :--- | :--- | :--- | :--- |
| **`git-easy`** | `Lua` | [Experimental] Simple personal Git version control for Markdown notes & docs | `git_easy_snapshot`, `git_easy_new_draft`, `git_easy_merge_draft`, `git_easy_history`, ... |
| **`lorem-ipsum`** | `Lua` | Generate and insert placeholder text (sentences, paragraphs) | `lorem_sentence`, `lorem_paragraph`, `lorem_paragraphs_3` |
| **`case-converter`** | `Lua` | Convert selection or word to camelCase, snake_case, kebab-case, or CONSTANT_CASE | `to_camel_case`, `to_snake_case`, `to_kebab_case`, `to_constant_case` |
| **`markdown-toc`** | `Lua` | Generate a Table of Contents from Markdown headings | `generate_toc` |
| **`text-tools`** | `Lua` | Line sorting/reversing, case conversion, JSON formatting/minifying, and Markdown outline | `format_json`, `minify_json`, `sort_lines`, `reverse_lines`, `to_uppercase`, `to_lowercase`, `to_snake_case`, `to_camel_case` |

---

## 🚀 How to Install Plugins

### Option 1: Via Zee Plugin Manager (GUI & TUI)
In Zee, open **Plugins > Manage Plugins** (or run `:plugin install <plugin-id>` in command mode).

### Option 2: Manual Installation
Clone or copy the plugin folder into your Zee plugins directory:

- **macOS / Linux**: `~/.config/zee/plugins/<plugin-id>/`
- **Windows**: `%APPDATA%\zee\plugins\<plugin-id>\`

Example:
```bash
mkdir -p ~/.config/zee/plugins
git clone https://github.com/kh813/zee-plugins.git /tmp/zee-plugins
cp -r /tmp/zee-plugins/plugins/case-converter ~/.config/zee/plugins/
```

---

## ✍️ Authoring a Plugin

### Lua Plugins (`type = "lua"`)

A Lua plugin consists of:
1. `plugin.toml`: Metadata and declared commands
2. `init.lua`: Lua script handling commands or buffer transformations

#### Example `plugin.toml`:
```toml
id = "case-converter"
name = "Case Converter"
version = "0.1.0"
type = "lua"
entry = "init.lua"
description = "Text case transformation utilities"
languages = ["*"]

[capabilities]
commands = [
    "to_camel_case",
    "to_snake_case",
    "to_kebab_case"
]
```

#### Example `init.lua`:
```lua
local M = {}

-- Handler called by Zee when running commands or transforming text
function M.execute_command(command, text)
    if command == "to_snake_case" then
        return text:gsub("(%u)", "_%1"):lower():gsub("^_", "")
    elseif command == "to_camel_case" then
        return text:gsub("_(%l)", function(c) return c:upper() end)
    end
    return text
end

return M
```

---

### Host API (`zee` global table)

Zee exposes built-in host helpers to every Lua plugin:
- `zee.version`: Zee editor version string
- `zee.log(msg)`: Write a log message to stderr
- `zee.format_json(text)`: Pretty-print JSON (returns input unchanged if invalid)
- `zee.minify_json(text)`: Minify JSON (returns input unchanged if invalid)

Plugins can also export `M.parse_outline(content)` returning a JSON array of `OutlineNode` objects to populate the Outline sidebar (see [`plugins/text-tools/init.lua`](plugins/text-tools/init.lua)).

---

## 🤝 Contributing & Submitting Plugins

We welcome community plugins! To add your plugin to the registry:

1. Fork this repository.
2. Place your plugin under `plugins/<your-plugin-id>/` (including `plugin.toml`, code, and `README.md`).
3. Add an entry to `index.json`.
4. Open a Pull Request!

---

## 📄 License

This repository is licensed under the [MIT License](LICENSE).
