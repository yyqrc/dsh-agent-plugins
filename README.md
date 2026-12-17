# @yyqrc/dsh-agent-plugins

Agent Plugins 1.0 compatibility layer.

Discovers agent-plugins.org plugin directories under the configured roots and mounts each plugin's contributions on the harness registries: skills from the plugin's `skills` directory register on `ctx.skills`, slash commands from the plugin's `commands` directory register on `ctx.commands`, and MCP servers from `mcp.json` mount as `dsh-mcp-client` instances whose tools surface under the `mcp__<serverName>__<tool>` namespace. Plugins shipping the Codex (`.codex-plugin/`) or Claude Code (`.claude-plugin/`) deployment manifests are read through the same path, so a plugin that declares its skills and MCP servers only in a dialect manifest still loads.

This package is a compatibility bridge for directory-form plugins. It does not implement the Claude Code / Codex hook, agent, or command surfaces, and its source declaration support is opt-in directory sync (see Source declarations) rather than a remote installer with version pinning.

## Plugin

Requires `ctx.skills`, `ctx.commands`, and `ctx.agents` (`inject: ['skills', 'commands', 'agents']`).

### Config

| Field | Default | Meaning |
|---|---|---|
| `pluginDirs` | `[<dsh home>/agent-plugins]` | Absolute directories scanned for plugin subdirectories, in priority order. Earlier roots win duplicate plugin names. The default root sits under the DeepSeek Harness home (`~/.dsh/agent-plugins`, or `$DSH_HOME/agent-plugins` when configured). |
| `namespaceSkills` | `'auto'` | Skill naming strategy: `'auto'` keeps bare names when unique in the active workspace and adds the shortest distinguishing plugin prefix only on collisions; `true` always prefixes (`<plugin>-<skill>`); `false` always keeps bare names (first-wins). |
| `namespaceCommands` | `true` | Prefix command names the same way (`<plugin>-<command>`). |
| `projectFilter` | `true` | Honor the global filter file at `<dsh home>/agent-plugins.yml` (see Plugin filter). |
| `autoUpdate` | `false` | Before discovery, refresh each root's plugins recorded in its `installed.json`: when the source directory's `plugin.json` version differs from the record, re-copy the source tree into the install root and rewrite the record (see Auto-refresh). |
| `sourcesFile` | `<dsh home>/agent-plugins/sources.yml` | Before discovery, sync the plugins declared in this DSH-side `sources.yml` file: each entry maps a plugin name to its source (absolute path, path relative to the file, or git URL) and is copied into `pluginDirs[0]`, refreshing only entries whose `plugin.json` version differs from the `installed.json` record. Git sources are fetched to the remote's default branch tip (no version pinning). Set to `false` to disable declaration sync entirely — then the loader never runs git or touches the network (see Source declarations). |

### Plugin filter

When `projectFilter` is true, the global filter file `<dsh home>/agent-plugins.yml` selects which installed plugins are enabled:

```yaml
# Global whitelist: when non-empty, only these plugins are visible
# everywhere. This is also the default whitelist for every workspace.
enable:
  - example-suite
  - demo-mcp
# Global blacklist: explicit disable; always wins over enable.
disable: []

# Per-workspace additions: a session whose cwd is under one of these
# path prefixes merges the entry's enable/disable onto the global lists.
workspaces:
  - paths:
      - D:/projects/alpha
      - E:/projects/beta
    enable:
      - demo-toolkit
  - paths:
      - E:/projects/gamma
    enable:
      - sample-engine
```

Skills are filtered at catalog time with the workspace-merged filter, so disabled plugins disappear from the skill catalog and from `skill` lookups for that session. Commands stay registered but answer an error when their plugin is disabled in the session's workspace. MCP servers are process-wide and only mount when not in global `disable` and (when global `enable` is non-empty) admitted globally or by at least one workspace entry that does not also disable them.

### Auto-refresh

With `autoUpdate: true`, activation refreshes installed plugins before scanning them. Each configured root may carry an `installed.json` bookkeeping file (written by a plugin installer) mapping a plugin name to its install facts:

```json
{
  "demo-toolkit": {
    "source": "D:/plugin-sources/demo-toolkit",
    "version": "0.5.13",
    "installedAt": "2026-08-20 14:38:02"
  }
}
```

For each record, the source directory's `plugin.json` `version` is compared with the recorded `version` by string equality. When they differ (including missing records or downgrades), the source tree is re-copied into `<root>/<name>` through a staging directory and the record is rewritten (`version`, `installedAt`; `source` and unknown fields survive). Because the refresh runs before discovery, the same activation loads the fresh copies — one DSH restart makes an update effective. `.git`, `.temp`, `__pycache__`, `node_modules`, `installed.json`, and `*.pyc` are never copied.

Records require an absolute `source` path and a plain directory name as key; anything else is skipped. Every failure inside one plugin's refresh (unreadable source, copy error, exceeded copy depth) skips that plugin with a warning and leaves the previous install intact — the refresh never blocks startup and never destroys a working plugin. Enable it through the profile patch:

```yaml
- insert:
    - id: agent-plugins
      name: '@yyqrc/dsh-agent-plugins'
      config:
        autoUpdate: true
```

### Source declarations

With `sourcesFile` set (the default `<dsh home>/agent-plugins/sources.yml`), activation syncs the plugins declared in that file before scanning them. The declaration file is the DSH-side installation decision — it does not depend on any marketplace manifest:

```yaml
# <dsh home>/agent-plugins/sources.yml
plugins:
  demo-toolkit:
    source: D:/plugin-sources/demo-toolkit   # absolute path
  sample-engine:
    source: ./market-plugins/sample-engine        # path relative to this file
  demo-mcp:
    # git URL; several plugins can share one repository via #subpath
    source: git+https://git.example.com/team/plugin-sources.git#demo_mcp
  example-suite:
    # source omitted: keep the installed record's source
```

For each declared entry, the source's `plugin.json` `version` is compared with the `installed.json` record by string equality; only a difference re-copies the tree (through the same staging replacement) and rewrites the record, with the source kept as `source`. A declared source may be an absolute path, a path relative to the declaration file, or a git URL (`git+https://...` / `git@...`) — git sources are fetched to the remote's default branch tip (no version pinning), cloned into a cache under the install root (`.marketplace-git/`) on first sync and fetched thereafter. A `#subpath` suffix (as in `git+<url>#<subdir>`) selects a subdirectory inside the repository as the plugin root, so several plugins can share one marketplace repository (a single clone per repository URL is cached). Entries without a `source` keep the installed record's source (declaration-only, so a plugin stays managed without re-pointing it).

Because the sync runs before discovery, the same activation loads the fresh copies. Every failure (unreadable declaration, git failure, missing version, copy error) skips that plugin with a warning and leaves the previous install intact. Enable it through the profile patch (or rely on the default):

```yaml
- insert:
    - id: agent-plugins
      name: '@yyqrc/dsh-agent-plugins'
      config:
        sourcesFile: C:/Users/<you>/.dsh/agent-plugins/sources.yml
```

Set `sourcesFile: false` to disable declaration sync entirely — then the loader never reads a declaration file, runs git, or touches the network, and behaves exactly as before.

## Discovery

Each configured root is scanned one level deep for directories containing a plugin manifest. A directory is loadable when it carries the standard `plugin.json`, the Codex dialect `.codex-plugin/plugin.json`, or the Claude Code dialect `.claude-plugin/plugin.json`; a directory carrying none of them is rejected.

Manifests rank `plugin.json` > `.codex-plugin/plugin.json` > `.claude-plugin/plugin.json`, and each contribution is resolved independently: the identity, the skills root, and the MCP declaration each come from the highest-ranking manifest that supplies it. A dialect therefore only fills in what the standard manifest leaves out — it never merges field-by-field and never takes over wholesale. The standard `plugin.json` must be a JSON object with a non-empty string `name`; a missing or invalid standard manifest is reported as a problem but does not reject the plugin while a valid dialect manifest exists.

Within one plugin directory:

- `skills/<name>/SKILL.md` files parse YAML frontmatter with `name` (kebab-case), `description`, optional `whenToUse`, and optional `metadata`; the body becomes the skill content and the skill directory is its resource base. The scanned root defaults to `skills/` and follows a dialect `skills` declaration (a single path or a list of plugin-relative paths) when one is present. Registered skill names carry the plugin prefix by default (`<plugin>-<name>`).
- `commands/<name>.md` files parse frontmatter `description` and optional `argument-hint`; the body is a prompt template where `$ARGUMENTS` is replaced with the invocation input. The rendered template is injected into the receiving agent as `instructions`-form plugin context. Registered command names carry the plugin prefix by default.
- MCP servers come from the first source that declares any: the standard `mcp.json` (`{ "mcpServers": { ... } }`), or a dialect manifest's `mcpServers` — either inline (`{ "mcpServers": { ... } }`) or a plugin-relative path to a JSON file (the Claude Code spelling, e.g. `"./.claude-mcp.json"`). Servers declare `stdio` (`command`, `args`, `env`, all with `${PLUGIN_ROOT}` and `${CLAUDE_PLUGIN_ROOT}` expanded against the plugin root, `cwd` forced to the plugin root) or HTTP (`http` or `streamable-http`, both mapped to the bridge's `streamable-http` transport); `type` may be omitted and is then inferred from `command` vs `url`. Each server mounts as a child `dsh-mcp-client` instance whose `serverName` is `ap_<plugin>_<serverKey>` normalized to the bridge namespace grammar and truncated to 32 characters.

The Codex and Claude Code **hook, agent, and command dialects are not implemented**, and `.codebuddy-plugin/` is not read; only the deployment manifests participate, for identity, skills roots, and MCP declarations.

Per-file problems (malformed frontmatter, invalid names, unsupported transport types) are logged and skip only that file; a plugin whose every manifest is invalid or absent is skipped whole. Duplicate plugin names resolve to the earliest root; duplicate normalized MCP server names skip later servers with a warning.

MCP child instances are awaited during this plugin's activation, so the loader reports a failed initial connection as a warning and leaves the rest of the plugin mounted.

## Installation

This package is standalone and no longer requires a DeepSeek Harness source checkout.

### From npm (recommended once published)

```powershell
cd $env:USERPROFILE\.dsh\profiles\desktop
pnpm add @yyqrc/dsh-agent-plugins
```

### From a local clone (Windows Desktop profile)

```powershell
git clone https://github.com/yyqrc/dsh-agent-plugins.git
cd dsh-agent-plugins
pnpm install
npm run build
pwsh -File .\install-desktop.ps1
```

`install-desktop.ps1` creates a directory junction at `~/.dsh/profiles/<profile>/node_modules/@yyqrc/dsh-agent-plugins` pointing to this checkout (pass `-Profile` or `-DshHome` to override). It does not edit `cordis.patch.yml` or `package.json`.

Then register the plugin in `~/.dsh/profiles/desktop/cordis.patch.yml` (and add `"@yyqrc/dsh-agent-plugins": "link:<path-to-repo>"` to the profile's `package.json` `dependencies` when installing from a local clone) and restart DSH:

```yaml
- insert:
    - id: agent-plugins
      name: '@yyqrc/dsh-agent-plugins'
```

## Model Experience

### Skill catalog entries

#### What the model sees

Each mounted skill contributes its `name`, `description`, and `whenToUse` to the session skill catalog that `dsh-tool-skill` publishes, and its body plus resource-base guidance to the `skill` tool result. The exact fields and framing belong to `@deepseek-ai/dsh-tool-skill`; this package supplies the registration content.

#### Token effect

Conditional: each discovered skill adds one catalog line plus its body on demand, proportional to the plugin author's frontmatter and body length.

#### KV Cache effect

Skill bodies enter retained tool history; a later plugin reload publishes a replacement catalog when the catalog digest changes.

### Injected command context

#### What the model sees

When a user runs a mounted slash command, the rendered command template is injected as a `plugin`-sourced `instructions`-form user message wrapped in an `<agent-plugin-command>` frame naming the command and plugin.

#### Token effect

Conditional: one injected message per command invocation, sized by the command template plus the user's argument text.

#### KV Cache effect

Append-only: each invocation appends one instruction message to the request history; repeated invocations of the same command do not deduplicate.

## Known Limitations and Deferred Work

- **Source declaration sync is opt-in, unclocked, and without version pinning** — it reads only the DSH-side `sourcesFile` (default `<dsh home>/agent-plugins/sources.yml`; disable with `false`), fetches git sources to the remote's default branch tip with no tag/commit pinning, runs once per activation with no cross-process lock, and skips a failing plugin instead of blocking startup. Enable/disable per plugin remains the job of the `agent-plugins.yml` filter.
- **No live re-discovery** — the configured roots are scanned once at plugin activation; adding or editing a plugin requires a plugin reload.
- **No hook or agent-file support** — the Agent Plugins hook and agent surfaces (and the Claude Code / Codex hook dialects) are not mapped; commands are the only executable contribution besides skills and MCP tools.
- **Dialect support covers the deployment manifest only** — `.codex-plugin/` and `.claude-plugin/` are read for identity, skills roots, and MCP declarations, and `.codebuddy-plugin/` is not read at all. Dialect-specific contributions beyond those three (hooks, agent definitions, command dialects, marketplace metadata) are ignored, the two dialects are not merged field-by-field, and a dialect `plugin.json` schema is not validated beyond the fields this loader consumes.
- **Command rendering is a literal template substitution** — `$ARGUMENTS` is replaced verbatim without shell quoting, and no structured-argument schema from the manifest is honored.
- **Normalized MCP server names can collide** — later colliding servers are skipped with a warning instead of being renamed.
- **Auto-refresh is bookkeeping-file driven and unclocked** — it reads only local `installed.json` records, runs once per activation with no cross-process lock, so concurrent DSH starts on the same root race with last-writer-wins on full snapshots; a running session keeps the version it loaded until the next activation.
- **Refreshed plugins still need an activation boundary** — the refresh happens before discovery, so new versions load on the next DSH restart or plugin reload; a long-running process never re-reads its plugin directories.
