-- Zee Plugin: Git Easy (VCS Provider)
-- Simple, personal Git version control for Markdown documents and skills.
-- All Git logic lives cleanly inside this plugin using Zee's VCS-agnostic host API (`zee.*`).

local M = {}

-- ---------------------------------------------------------------------------
-- Constants & Templates
-- ---------------------------------------------------------------------------

local OS_SECTIONS = {
    {
        name = "macOS",
        patterns = {
            ".DS_Store",
            ".DS_Store?",
            "._*",
            ".Spotlight-V100",
            ".Trashes",
            ".AppleDouble",
            ".LSOverride",
        },
    },
    {
        name = "Windows",
        patterns = {
            "Thumbs.db",
            "Thumbs.db:encryptable",
            "ehthumbs.db",
            "ehthumbs_vista.db",
            "desktop.ini",
            "$RECYCLE.BIN/",
        },
    },
    {
        name = "Linux & Temporary Files",
        patterns = {
            "*~",
            ".fuse_hidden*",
            ".directory",
            "*.swp",
            "*.swo",
            "*.tmp",
            "*.bak",
            ".zee/",
        },
    },
}

local DEFAULT_GITIGNORE = [[# ==============================================================================
# OS Generated Files (macOS, Windows, Linux)
# ==============================================================================
# macOS
.DS_Store
.DS_Store?
._*
.Spotlight-V100
.Trashes
.AppleDouble
.LSOverride

# Windows
Thumbs.db
Thumbs.db:encryptable
ehthumbs.db
ehthumbs_vista.db
desktop.ini
$RECYCLE.BIN/

# Linux
*~
.fuse_hidden*
.directory

# ==============================================================================
# Editor & Temporary Files
# ==============================================================================
*.swp
*.swo
*.tmp
*.bak
.zee/

# ==============================================================================
# Build & Cache Artifacts
# ==============================================================================
target/
dist/
node_modules/
]]

-- ---------------------------------------------------------------------------
-- Localization Helpers
-- ---------------------------------------------------------------------------

local function is_ja(lang)
    return type(lang) == "string" and lang:sub(1, 2):lower() == "ja"
end

local function tr(lang, en, ja)
    if is_ja(lang) then
        return ja
    end
    return en
end

-- ---------------------------------------------------------------------------
-- Safe Subprocess & Path Helpers (using Zee host API, zero shell interpolation)
-- ---------------------------------------------------------------------------

local function trim(s)
    if not s then return "" end
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function git_run(root, args)
    local res = zee.exec("git", args, root)
    return res
end

local function git_stdout(root, args)
    local res = git_run(root, args)
    return trim(res.stdout), res.ok, trim(res.stderr)
end

local function resolve_repo_root(dir)
    if not dir or dir == "" then
        return nil
    end
    local top, ok = git_stdout(dir, { "rev-parse", "--show-toplevel" })
    if ok and top ~= "" then
        return top
    end
    -- Fallback when `.git` exists directly in `dir` (e.g. brand-new or unusual setup)
    if zee.path_exists(zee.join_path(dir, ".git")) then
        return dir
    end
    return nil
end

local function is_git_repo(root)
    return resolve_repo_root(root) ~= nil
end

-- Scans immediate and second-level child directories (skipping dotfiles & heavy build dirs)
-- to detect whether `dir` is a parent folder (e.g. `Documents/`) containing existing `.git`
-- repositories. Prevents accidental outer `git init` creating embedded repositories.
local SKIP_SCAN_DIRS = {
    [".git"] = true,
    ["node_modules"] = true,
    ["target"] = true,
    ["dist"] = true,
    ["build"] = true,
    [".venv"] = true,
    ["venv"] = true,
    ["Library"] = true,
}

local function has_child_git_repos_depth(dir, depth)
    if not dir or dir == "" or depth <= 0 or not zee.list_dir then
        return false
    end
    local entries = zee.list_dir(dir)
    if type(entries) ~= "table" then
        return false
    end
    for _, entry in ipairs(entries) do
        if entry.is_dir and entry.name and not entry.name:match("^%.") and not SKIP_SCAN_DIRS[entry.name] then
            if zee.path_exists(zee.join_path(entry.path, ".git")) then
                return true
            end
            if depth > 1 and has_child_git_repos_depth(entry.path, depth - 1) then
                return true
            end
        end
    end
    return false
end

local function has_child_git_repos(dir)
    return has_child_git_repos_depth(dir, 2)
end

local function get_current_branch(root)
    local branch, ok = git_stdout(root, { "branch", "--show-current" })
    if ok and branch ~= "" then
        return branch
    end
    local rev, rev_ok = git_stdout(root, { "rev-parse", "--short", "HEAD" })
    if rev_ok and rev ~= "" then
        return "(detached " .. rev .. ")"
    end
    return "main"
end

local function get_main_branch(root)
    local _, ok_main = git_stdout(root, { "rev-parse", "--verify", "refs/heads/main" })
    if ok_main then return "main" end
    local _, ok_master = git_stdout(root, { "rev-parse", "--verify", "refs/heads/master" })
    if ok_master then return "master" end
    return "main"
end

local function get_last_draft(root)
    local val, ok = git_stdout(root, { "config", "--local", "git-easy.last-draft" })
    if ok and val ~= "" then
        return val
    end
    local list_out, list_ok = git_stdout(root, { "branch", "--list", "draft/*", "--sort=-committerdate" })
    if list_ok and list_out ~= "" then
        for line in list_out:gmatch("[^\r\n]+") do
            local clean = trim(line:gsub("^%*", ""))
            if clean ~= "" then
                return clean
            end
        end
    end
    return nil
end

local function set_last_draft(root, branch_name)
    if branch_name and branch_name ~= "" then
        git_run(root, { "config", "--local", "git-easy.last-draft", branch_name })
    end
end

local function ensure_git_identity(root)
    local name, ok_name = git_stdout(root, { "config", "user.name" })
    if not ok_name or name == "" then
        git_run(root, { "config", "--local", "user.name", "Zee User" })
    end
    local email, ok_email = git_stdout(root, { "config", "user.email" })
    if not ok_email or email == "" then
        git_run(root, { "config", "--local", "user.email", "zee@local" })
    end
end

local function cleanup_tracked_os_garbage(root)
    local tracked, ok = git_stdout(root, { "ls-files" })
    if not ok or tracked == "" then return end
    for line in tracked:gmatch("[^\r\n]+") do
        local base = line:match("([^/\\]+)$") or line
        if base == ".DS_Store" or base == "Thumbs.db" or base == "desktop.ini" or base:match("^%._") then
            git_run(root, { "rm", "--cached", "--quiet", "--", line })
        end
    end
end

local function ensure_gitignore(root)
    local gitignore_path = zee.join_path(root, ".gitignore")
    local existing = zee.read_file(gitignore_path)
    if not existing then
        zee.write_file(gitignore_path, DEFAULT_GITIGNORE)
    else
        local existing_rules = {}
        for line in existing:gmatch("[^\r\n]+") do
            local t = trim(line)
            if #t > 0 and not t:match("^#") then
                existing_rules[t] = true
            end
        end

        local has_missing = false
        for _, section in ipairs(OS_SECTIONS) do
            for _, pat in ipairs(section.patterns) do
                if not existing_rules[pat] then
                    has_missing = true
                    break
                end
            end
            if has_missing then break end
        end

        if has_missing then
            local buf = { existing }
            if #existing > 0 and existing:sub(-1) ~= "\n" then
                table.insert(buf, "\n")
            end
            table.insert(buf, "\n# ==============================================================================\n")
            table.insert(buf, "# Protected by Git Easy (Cross-Platform OS & Editor Ignores)\n")
            table.insert(buf, "# ==============================================================================\n")
            for _, section in ipairs(OS_SECTIONS) do
                table.insert(buf, "# " .. section.name .. "\n")
                for _, pat in ipairs(section.patterns) do
                    if existing_rules[pat] then
                        table.insert(buf, "# " .. pat .. " (already in .gitignore)\n")
                    else
                        table.insert(buf, pat .. "\n")
                        existing_rules[pat] = true
                    end
                end
                table.insert(buf, "\n")
            end
            zee.write_file(gitignore_path, table.concat(buf, ""))
        end
    end
    cleanup_tracked_os_garbage(root)
end

local function normalize_rel_path(root, target_path)
    if not target_path or target_path == "" then
        return nil
    end
    local rel = zee.rel_path(root, target_path)
    if not rel or rel == "" or rel == "." then
        return nil
    end
    rel = rel:gsub("\\", "/"):gsub("^%./", "")
    return rel
end

local function is_path_ignored(root, target_path)
    local rel = normalize_rel_path(root, target_path)
    if not rel then return false end
    local res = git_run(root, { "check-ignore", "-q", "--", rel })
    return res.ok
end

local function take_snapshot_internal(root, allow_init, lang)
    local initialized_now = false
    if not is_git_repo(root) then
        if not allow_init then
            return false, tr(lang, "This folder is not a Git repository.", "このフォルダはGitリポジトリではありません。"), false
        end
        local init_res = git_run(root, { "init" })
        if not init_res.ok then
            return false, tr(lang, "Failed to initialize Git: ", "Gitの初期化に失敗しました: ") .. trim(init_res.stderr), false
        end
        git_run(root, { "branch", "-M", "main" })
        initialized_now = true
    end

    ensure_git_identity(root)
    ensure_gitignore(root)

    local add_res = git_run(root, { "add", "-A" })
    if not add_res.ok then
        return false, tr(lang, "git add failed: ", "git add に失敗しました: ") .. trim(add_res.stderr), initialized_now
    end

    local status_out, _ = git_stdout(root, { "status", "--porcelain" })
    local has_head = git_run(root, { "rev-parse", "--verify", "HEAD" }).ok
    if status_out == "" and has_head then
        return true, tr(lang, "No changes to save (working tree is already clean).", "保存する変更はありません（すでに最新の状態です）。"), initialized_now
    end

    local ts = zee.now_formatted()
    local msg = initialized_now
        and ("Initial snapshot: " .. ts)
        or ("Snapshot: " .. ts)

    local commit_args = { "commit", "-m", msg }
    if status_out == "" and not has_head then
        commit_args = { "commit", "--allow-empty", "-m", msg }
    end
    local commit_res = git_run(root, commit_args)
    if not commit_res.ok then
        local detail = trim(commit_res.stderr)
        if detail == "" then detail = trim(commit_res.stdout) end
        return false, tr(lang, "Commit failed: ", "コミットに失敗しました: ") .. detail, initialized_now
    end

    if initialized_now then
        return true, tr(
            lang,
            "Initialized Git repository and saved the first snapshot.\n(" .. msg .. ")",
            "Gitリポジトリを作成し、初回スナップショットを保存しました。\n(" .. msg .. ")"
        ), true
    else
        return true, tr(
            lang,
            "Snapshot saved.\n(" .. msg .. ")",
            "スナップショットを保存しました。\n(" .. msg .. ")"
        ), false
    end
end

-- ---------------------------------------------------------------------------
-- Generic Zee VCS Provider Contract
-- ---------------------------------------------------------------------------

--- 1. Probe repository status, resolved repo_root, current branch, and recent commits (background thread).
function M.vcs_status(probe_dir, max_commits)
    local limit = tonumber(max_commits) or 50
    local repo_root = resolve_repo_root(probe_dir)
    if not repo_root then
        return {
            is_repo = false,
            repo_root = "",
            has_nested_repos = has_child_git_repos(probe_dir),
            branch = "",
            commits = {},
        }
    end

    local branch = get_current_branch(repo_root)
    local commits = {}
    local sep = "\31" -- ASCII Unit Separator
    local fmt = "%h" .. sep .. "%an" .. sep .. "%cr" .. sep .. "%s"
    local log_res = git_run(repo_root, {
        "log",
        "-n", tostring(limit),
        "--pretty=format:" .. fmt,
    })

    if log_res.ok and log_res.stdout and log_res.stdout ~= "" then
        for line in log_res.stdout:gmatch("[^\r\n]+") do
            local parts = {}
            local start = 1
            while true do
                local idx = line:find(sep, start, true)
                if not idx then
                    table.insert(parts, line:sub(start))
                    break
                end
                table.insert(parts, line:sub(start, idx - 1))
                start = idx + 1
            end
            if #parts >= 4 then
                table.insert(commits, {
                    hash = parts[1],
                    author = parts[2],
                    time_ago = parts[3],
                    message = parts[4],
                })
            end
        end
    end

    return {
        is_repo = true,
        repo_root = repo_root,
        has_nested_repos = false,
        branch = branch,
        commits = commits,
    }
end

--- 2. Return commit details for a clicked history item (runs on background thread).
function M.vcs_commit_details(root, hash)
    if type(hash) ~= "string" or not hash:match("^[0-9a-fA-F]+$") then
        return "Invalid commit hash."
    end
    local repo_root = resolve_repo_root(root) or root
    local res = git_run(repo_root, {
        "show",
        "--stat",
        "--format=Commit: %H%nAuthor: %an <%ae>%nDate:   %ad%n%n%s%n%b",
        "--date=format:%Y-%m-%d %H:%M:%S",
        hash,
    })
    if res.ok then
        return trim(res.stdout)
    end
    return trim(res.stderr)
end

--- 3. Return context-menu actions legal for the right-clicked path (runs on background thread).
function M.vcs_actions(ctx)
    local lang = ctx.lang or "en"
    local actions = {}

    -- Always check live repository status (`.git` presence or enclosing repo) so a stale
    -- cached `ctx.is_repo = false` can NEVER offer `git init` on an already-initialized folder,
    -- and multi-repo parent folders (e.g. `Documents/` containing `blog-drafts/.git`) resolve
    -- each target to its own enclosing repository.
    local probe = ctx.is_dir and ctx.target_path or ctx.root
    local repo_root = resolve_repo_root(probe) or resolve_repo_root(ctx.root)

    -- Safe init rule: ONLY on an uninitialized custom workspace root folder with NO nested repos
    -- (never on subfolders, never inside an existing repo, never on default home dir, never
    -- wrapping existing child `.git` repositories).
    if not repo_root then
        if ctx.is_root and ctx.has_custom_root and not has_child_git_repos(ctx.root) then
            table.insert(actions, {
                id = "init_snapshot",
                label = tr(lang, "📸 Initialize Git (git init)", "📸 Git管理を開始 (git init)"),
            })
        end
        return actions
    end

    -- Inside an initialized Git repository:
    table.insert(actions, {
        id = "snapshot",
        label = tr(lang, "📸 Snapshot (Commit)", "📸 スナップショット (Commit)"),
    })

    if not ctx.is_root then
        table.insert(actions, {
            id = "add_file",
            label = tr(lang, "➕ Add to Git", "➕ Gitに追加 (Add File)"),
        })
        if is_path_ignored(repo_root, ctx.target_path) then
            table.insert(actions, {
                id = "unignore_file",
                label = tr(lang, "✅ Remove from .gitignore", "✅ .gitignoreから除外"),
            })
        else
            table.insert(actions, {
                id = "ignore_file",
                label = tr(lang, "🚫 Add to .gitignore", "🚫 .gitignoreに追加"),
            })
        end
    else
        table.insert(actions, {
            id = "new_draft",
            label = tr(lang, "📝 New Draft", "📝 ドラフト作成"),
        })
        table.insert(actions, {
            id = "switch_draft",
            label = tr(lang, "🔄 Switch Draft", "🔄 ドラフト切替"),
        })
        table.insert(actions, {
            id = "merge_draft",
            label = tr(lang, "🔀 Merge Draft", "🔀 mainにマージ"),
        })
        table.insert(actions, {
            id = "restore_latest",
            label = tr(lang, "⏪ Restore Latest", "⏪ 最新に復元"),
        })
        table.insert(actions, {
            id = "status",
            label = tr(lang, "📊 Status", "📊 状態確認"),
        })
    end

    table.insert(actions, {
        id = "history",
        label = tr(lang, "📜 History", "📜 変更履歴 (History)"),
    })

    return actions
end

local function tag_repo_title(title, root)
    if not title or title == "" then
        return ""
    end
    local name = zee.basename(root)
    if name and name ~= "" then
        return title .. " [" .. name .. "]"
    end
    return title
end

--- 4. Execute a VCS action (runs on background thread).
function M.vcs_run(action_id, ctx)
    local resolved = resolve_repo_root(ctx.root)
    local root = resolved or ctx.root
    local lang = ctx.lang or "en"

    -- Verify git binary exists
    local ver = git_run(root, { "--version" })
    if not ver.ok then
        return {
            title = "Git Easy",
            message = tr(
                lang,
                "git command was not found in PATH. Please install Git first.",
                "git コマンドが見つかりません。先に Git をインストールしてください。"
            ),
            refresh_tree = false,
            reload_buffers = false,
            open_history = false,
        }
    end

    if action_id == "init_snapshot" then
        if not ctx.is_root or not ctx.has_custom_root or ctx.is_repo or resolved ~= nil or has_child_git_repos(ctx.root) then
            local msg = has_child_git_repos(ctx.root)
                and tr(
                    lang,
                    "Subfolders already contain Git repositories. Open or right-click a subfolder instead of initializing the parent folder.",
                    "サブフォルダ内にすでに Git リポジトリが存在するため、親フォルダでの git init を中止しました。配下のフォルダを右クリックして操作してください。"
                )
                or tr(
                    lang,
                    "Open an uninitialized project folder first (File > Open Folder) to run git init safely.",
                    "誤初期化を防ぐため、未初期化のプロジェクトフォルダを開いてから Git 管理を開始してください。"
                )
            return {
                title = tr(lang, "Initialize Git", "Git管理を開始"),
                message = msg,
                refresh_tree = false,
                reload_buffers = false,
                open_history = false,
            }
        end
        local ok, msg = take_snapshot_internal(ctx.root, true, lang)
        return {
            title = tag_repo_title(ok and tr(lang, "Git Initialized", "Git管理を開始しました") or tr(lang, "Git Init Error", "Git初期化エラー"), ctx.root),
            message = msg,
            refresh_tree = ok,
            reload_buffers = false,
            open_history = ok,
        }

    elseif action_id == "snapshot" then
        local ok, msg = take_snapshot_internal(root, false, lang)
        return {
            title = tag_repo_title(ok and tr(lang, "Snapshot Saved", "スナップショット保存") or tr(lang, "Snapshot Error", "スナップショットエラー"), root),
            message = msg,
            refresh_tree = ok,
            reload_buffers = false,
            open_history = false,
        }

    elseif action_id == "new_draft" then
        local ok_snap, snap_msg = take_snapshot_internal(root, false, lang)
        if not ok_snap then
            return { title = tr(lang, "New Draft Error", "ドラフト作成エラー"), message = snap_msg, refresh_tree = false, reload_buffers = false, open_history = false }
        end
        local stamp = zee.now_formatted():gsub("[%s:]", "-")
        local branch_name = "draft/rev-" .. stamp
        local res = git_run(root, { "checkout", "-b", branch_name })
        if not res.ok then
            return { title = tr(lang, "New Draft Error", "ドラフト作成エラー"), message = trim(res.stderr), refresh_tree = false, reload_buffers = false, open_history = false }
        end
        set_last_draft(root, branch_name)
        return {
            title = tr(lang, "New Draft", "ドラフト作成"),
            message = tr(
                lang,
                "Created and switched to draft branch: " .. branch_name,
                "新しいドラフトブランチを作成して切り替えました: " .. branch_name
            ),
            refresh_tree = true,
            reload_buffers = false,
            open_history = false,
        }

    elseif action_id == "switch_draft" then
        local ok_snap, snap_msg = take_snapshot_internal(root, false, lang)
        if not ok_snap then
            return { title = tr(lang, "Switch Draft Error", "ドラフト切替エラー"), message = snap_msg, refresh_tree = false, reload_buffers = false, open_history = false }
        end
        local current = get_current_branch(root)
        local main_branch = get_main_branch(root)
        local target
        if current:match("^draft/") then
            set_last_draft(root, current)
            target = main_branch
        else
            local last = get_last_draft(root)
            if last then
                target = last
            else
                return M.vcs_run("new_draft", ctx)
            end
        end
        local res = git_run(root, { "checkout", target })
        if not res.ok then
            return { title = tr(lang, "Switch Draft Error", "ドラフト切替エラー"), message = trim(res.stderr), refresh_tree = false, reload_buffers = false, open_history = false }
        end
        return {
            title = tr(lang, "Switch Draft", "ドラフト切替"),
            message = tr(lang, "Switched to branch: " .. target, "ブランチを切り替えました: " .. target),
            refresh_tree = true,
            reload_buffers = true,
            open_history = false,
        }

    elseif action_id == "merge_draft" then
        local current = get_current_branch(root)
        local main_branch = get_main_branch(root)
        if current == main_branch or not current:match("^draft/") then
            return {
                title = tr(lang, "Merge Draft", "mainにマージ"),
                message = tr(
                    lang,
                    "You are currently on '" .. current .. "'. Switch to a draft branch first.",
                    "現在は '" .. current .. "' ブランチです。ドラフトブランチ上で実行してください。"
                ),
                refresh_tree = false,
                reload_buffers = false,
                open_history = false,
            }
        end
        local ok_snap, snap_msg = take_snapshot_internal(root, false, lang)
        if not ok_snap then
            return { title = tr(lang, "Merge Draft Error", "マージエラー"), message = snap_msg, refresh_tree = false, reload_buffers = false, open_history = false }
        end
        local sw = git_run(root, { "checkout", main_branch })
        if not sw.ok then
            return { title = tr(lang, "Merge Draft Error", "マージエラー"), message = trim(sw.stderr), refresh_tree = false, reload_buffers = false, open_history = false }
        end
        local merge_msg = string.format("Apply draft '%s' into %s", current, main_branch)
        local mg = git_run(root, { "merge", "--no-ff", current, "-m", merge_msg })
        if not mg.ok then
            return { title = tr(lang, "Merge Conflict / Error", "マージエラー"), message = trim(mg.stderr ~= "" and mg.stderr or mg.stdout), refresh_tree = true, reload_buffers = true, open_history = false }
        end
        return {
            title = tr(lang, "Merge Draft", "mainにマージ"),
            message = tr(
                lang,
                string.format("Merged '%s' into '%s'.", current, main_branch),
                string.format("'%s' を '%s' にマージしました。", current, main_branch)
            ),
            refresh_tree = true,
            reload_buffers = true,
            open_history = false,
        }

    elseif action_id == "restore_latest" then
        local rel = (not ctx.is_root) and normalize_rel_path(root, ctx.target_path) or nil
        local res
        if rel then
            res = git_run(root, { "checkout", "HEAD", "--", rel })
        else
            res = git_run(root, { "checkout", "HEAD", "--", "." })
        end
        if not res.ok then
            return { title = tr(lang, "Restore Error", "復元エラー"), message = trim(res.stderr), refresh_tree = false, reload_buffers = false, open_history = false }
        end
        return {
            title = tr(lang, "Restore Latest", "最新に復元"),
            message = rel
                and tr(lang, "Restored '" .. rel .. "' to latest snapshot.", "'" .. rel .. "' を最新スナップショットに戻しました。")
                or tr(lang, "Restored workspace files to latest snapshot.", "ワークスペースを最新スナップショットの状態に戻しました。"),
            refresh_tree = true,
            reload_buffers = true,
            open_history = false,
        }

    elseif action_id == "add_file" then
        local rel = normalize_rel_path(root, ctx.target_path)
        local res
        if rel then
            res = git_run(root, { "add", "--", rel })
        else
            res = git_run(root, { "add", "-A" })
        end
        if not res.ok then
            return { title = tr(lang, "Git Add Error", "Git追加エラー"), message = trim(res.stderr), refresh_tree = false, reload_buffers = false, open_history = false }
        end
        local name = rel or zee.basename(root)
        return {
            title = tr(lang, "Add to Git", "Gitに追加"),
            message = tr(lang, "Added '" .. name .. "' to Git staging.", "'" .. name .. "' を Git の管理対象に追加しました。"),
            refresh_tree = true,
            reload_buffers = false,
            open_history = false,
        }

    elseif action_id == "ignore_file" then
        local rel = normalize_rel_path(root, ctx.target_path)
        if not rel then
            return { title = tr(lang, "Ignore File", ".gitignoreに追加"), message = tr(lang, "No target path selected.", "対象が選択されていません。"), refresh_tree = false, reload_buffers = false, open_history = false }
        end
        local entry = ctx.is_dir and (rel .. "/") or rel
        local gitignore_path = zee.join_path(root, ".gitignore")
        local existing = zee.read_file(gitignore_path) or DEFAULT_GITIGNORE
        local already = false
        for line in existing:gmatch("[^\r\n]+") do
            local t = trim(line)
            if t == entry or t == rel or t == ("/" .. entry) or t == ("/" .. rel) then
                already = true
                break
            end
        end
        if not already then
            local sep = (#existing > 0 and existing:sub(-1) ~= "\n") and "\n" or ""
            zee.write_file(gitignore_path, existing .. sep .. entry .. "\n")
        end
        git_run(root, { "rm", "--cached", "-r", "--ignore-unmatch", "--", rel })
        return {
            title = tr(lang, "Add to .gitignore", ".gitignoreに追加"),
            message = tr(lang, "Added '" .. entry .. "' to .gitignore.", "'" .. entry .. "' を .gitignore に追加しました。"),
            refresh_tree = true,
            reload_buffers = false,
            open_history = false,
        }

    elseif action_id == "unignore_file" then
        local rel = normalize_rel_path(root, ctx.target_path)
        if not rel then
            return { title = tr(lang, "Unignore File", ".gitignoreから除外"), message = tr(lang, "No target path selected.", "対象が選択されていません。"), refresh_tree = false, reload_buffers = false, open_history = false }
        end
        local entry = ctx.is_dir and (rel .. "/") or rel
        local gitignore_path = zee.join_path(root, ".gitignore")
        local existing = zee.read_file(gitignore_path)
        if existing then
            local kept = {}
            for line in (existing .. "\n"):gmatch("([^\r\n]*)\r?\n") do
                local t = trim(line)
                if t ~= rel and t ~= entry and t ~= ("/" .. rel) and t ~= ("/" .. entry) then
                    table.insert(kept, line)
                end
            end
            -- Drop trailing empty element introduced by appended sentinel newline
            if #kept > 0 and kept[#kept] == "" then
                table.remove(kept)
            end
            zee.write_file(gitignore_path, table.concat(kept, "\n") .. "\n")
        end
        return {
            title = tr(lang, "Remove from .gitignore", ".gitignoreから除外"),
            message = tr(lang, "Removed '" .. rel .. "' from .gitignore.", "'" .. rel .. "' を .gitignore から除外しました。"),
            refresh_tree = true,
            reload_buffers = false,
            open_history = false,
        }

    elseif action_id == "status" then
        local branch = get_current_branch(root)
        local last_log, ok_log = git_stdout(root, { "log", "-1", "--pretty=format:[%h] %s (%cr)" })
        if not ok_log or last_log == "" then
            last_log = tr(lang, "No commits yet", "まだコミットがありません")
        end
        local st_out, _ = git_stdout(root, { "status", "--short" })
        local changes = (st_out == "")
            and tr(lang, "Clean (no uncommitted changes)", "クリーン（未保存の変更なし）")
            or ("\n" .. st_out)
        local msg = string.format(
            "%s: %s\n%s: %s\n%s: %s",
            tr(lang, "Branch", "ブランチ"), branch,
            tr(lang, "Latest", "最新"), last_log,
            tr(lang, "Changes", "変更状態"), changes
        )
        return {
            title = tag_repo_title(tr(lang, "Git Status", "Git 状態確認"), root),
            message = msg,
            refresh_tree = false,
            reload_buffers = false,
            open_history = false,
        }

    elseif action_id == "history" then
        return {
            title = "",
            message = "",
            refresh_tree = false,
            reload_buffers = false,
            open_history = true,
        }
    end

    return {
        title = "Git Easy",
        message = "Unknown action: " .. tostring(action_id),
        refresh_tree = false,
        reload_buffers = false,
        open_history = false,
    }
end

-- ---------------------------------------------------------------------------
-- Legacy Text-Transform Entry Points (kept for TUI / backwards compatibility)
-- ---------------------------------------------------------------------------

function M.execute_command(command, content)
    local root = os.getenv("ZEE_WORKSPACE_ROOT") or "."
    local map = {
        git_easy_snapshot = "snapshot",
        git_easy_new_draft = "new_draft",
        git_easy_merge_draft = "merge_draft",
        git_easy_switch_draft = "switch_draft",
        git_easy_restore_latest = "restore_latest",
        git_easy_add_file = "add_file",
        git_easy_ignore_file = "ignore_file",
        git_easy_unignore_file = "unignore_file",
        git_easy_history = "history",
        git_easy_status = "status",
    }
    local action = map[command]
    if action then
        M.vcs_run(action, {
            root = root,
            target_path = root,
            is_root = true,
            is_dir = true,
            has_custom_root = true,
            is_repo = is_git_repo(root),
            lang = "en",
        })
    end
    return content
end

function M.transform_text(command, content)
    return M.execute_command(command, content)
end

return M
