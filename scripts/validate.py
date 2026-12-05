#!/usr/bin/env python3
import json
import os
import sys

try:
    import tomllib
except ImportError:
    try:
        import tomli as tomllib
    except ImportError:
        import pip
        print("Error: tomllib or tomli required for validation", file=sys.stderr)
        sys.exit(1)


def validate():
    repo_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    index_path = os.path.join(repo_root, "index.json")

    with open(index_path, "rb") as f:
        data = json.load(f)

    assert "plugins" in data, "index.json must contain 'plugins' array"
    plugin_count = len(data["plugins"])
    print(f"✓ index.json is valid with {plugin_count} plugin(s)")

    for p in data["plugins"]:
        pid = p["id"]
        pdir = os.path.join(repo_root, "plugins", pid)
        assert os.path.isdir(pdir), f"Plugin directory not found: {pdir}"

        ptoml = os.path.join(pdir, "plugin.toml")
        assert os.path.isfile(ptoml), f"plugin.toml not found: {ptoml}"

        with open(ptoml, "rb") as pf:
            cfg = tomllib.load(pf)

        expected_id = cfg.get("id")
        assert expected_id == pid, f"ID mismatch in {ptoml}: expected '{pid}', got '{expected_id}'"

        expected_ver = cfg.get("version")
        assert expected_ver == p.get("version"), (
            f"Version mismatch for '{pid}': index.json has '{p.get('version')}', plugin.toml has '{expected_ver}'"
        )

        assert bool(cfg.get("experimental", False)) == bool(p.get("experimental", False)), (
            f"experimental flag mismatch for '{pid}' between index.json and plugin.toml"
        )

        toml_caps = cfg.get("capabilities", {})
        idx_caps = p.get("capabilities", {})
        for cap_key in ("outline_provider", "vcs_provider"):
            assert bool(toml_caps.get(cap_key, False)) == bool(idx_caps.get(cap_key, False)), (
                f"capabilities.{cap_key} mismatch for '{pid}' between index.json and plugin.toml"
            )

        ptype = cfg.get("type", p.get("type", "lua"))
        assert ptype in ("lua", "theme", "syntax", "locale"), (
            f"Unsupported plugin type '{ptype}' in {ptoml} (WASM plugins are retired; use 'lua', 'theme', 'syntax', or 'locale')"
        )
        entry = cfg.get("entry", "init.lua" if ptype == "lua" else f"{pid}.toml")
        entry_path = os.path.join(pdir, entry)
        assert os.path.isfile(entry_path), f"Plugin entry file missing: {entry_path}"

        if bool(toml_caps.get("vcs_provider", False)):
            with open(entry_path, "r", encoding="utf-8") as ef:
                lua_src = ef.read()
            for fn_name in ("vcs_status", "vcs_commit_details", "vcs_actions", "vcs_run"):
                assert f"function M.{fn_name}(" in lua_src, (
                    f"VCS provider plugin '{pid}' must define `function M.{fn_name}(...)` in {entry}"
                )

        print(f"✓ Validated plugin '{pid}' ({ptype}) -> entry: '{entry}'")

    print("\nAll plugins successfully validated!")


if __name__ == "__main__":
    validate()
