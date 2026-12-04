# Standard Text Tools (Lua) for Zee

A lightweight Lua 5.4 plugin for [Zee](https://github.com/kh813/zee). Provides text sorting, reversing, case conversion, JSON formatting/minification, and a Markdown heading outline provider—with zero compilation required.

## Commands

- `format_json`: Pretty-print and format JSON text with 2-space indentation (via `zee.format_json`).
- `minify_json`: Compact JSON text into a single continuous line (via `zee.minify_json`).
- `sort_lines`: Alphabetically sort lines in the selection.
- `reverse_lines`: Invert the order of lines in the selection.
- `to_uppercase`: Convert text to UPPERCASE.
- `to_lowercase`: Convert text to lowercase.
- `to_snake_case`: Convert identifiers to `snake_case`.
- `to_camel_case`: Convert identifiers to `camelCase`.

## Capabilities

- **Outline Provider**: Extracts hierarchical Markdown headings (`#`–`######`, ignoring fenced code blocks) into Zee's Outline view.

## Installation

Install from Zee's in-app **Plugin Manager** (`Plugins` → `Manage Plugins...`), or run in Zee command mode:
```text
:plugin install text-tools
```
Or copy this folder (`plugin.toml` and `init.lua`) into `~/.config/zee/plugins/text-tools/`.
