# agent-plugins 维护规则（AI 必读）

本文件是 `@yyqrc/dsh-agent-plugins` 的维护规则 Owner。任何 AI 修改本目录前，先完整读取本文件与 `README.md`；修改行为后必须同步更新本文件、`README.md`、`INSTALL.md` 和对应测试。

## 源码权威与运行链

- **本仓库（独立仓库 `https://github.com/yyqrc/dsh-agent-plugins`）是源码权威**，已脱离 DSH 源码 monorepo，独立维护。
- 本地开发时，DSH 通过 profile 内的 junction 读取本仓库的 `lib/index.js`：
  `~/.dsh/profiles/<profile>/node_modules/@yyqrc/dsh-agent-plugins` → 本仓库（由 `install-desktop.ps1` 创建）。
- 依赖在仓库根目录独立通过 `pnpm install` 管理（`pnpm-workspace.yaml` 维护 `@deepseek-ai/dsh-*` 预发布包的 `minimumReleaseAgeExclude`）。
- `lib/` 是构建产物，被 `.gitignore` 忽略；**运行中的 DSH 只认 `lib/`**，改完 `src/` 必须重新构建。

## 迭代工作流

```powershell
pnpm install       # 首次或依赖变更时
npm run verify     # tsc --noEmit && build (tsc + tsdown) && vitest run
```

- 如尚未建立链接，运行 `pwsh -File .\install-desktop.ps1`（不改 `cordis.patch.yml`）。
- 改动 loader 行为后重启 DSH 验证运行时技能目录与 MCP 挂载。
- 验证全绿后提交改动（`lib/` 不提交）；发包时 `prepublishOnly` 会自动执行 `npm run verify`。

### 运行态验证

重启 DSH 后，检查活跃会话的技能目录：全局 `enable` 的插件技能出现、`disable` 的不出现、`workspaces` 按 cwd 前缀合并。若技能目录不对，先查 DSH 进程启动时间是否晚于 lib 构建时间（旧进程读的是旧 lib）。

## 这个插件是什么（一句话）

把 agent-plugins.org 1.0 目录格式的插件（`plugin.json` + `mcp.json` + `skills/` + `commands/`）翻译到 DeepSeek Harness 的注册表：skills 进 `ctx.skills`、commands 进 `ctx.commands`、MCP servers 动态挂载为 `dsh-mcp-client` 子实例。

## 这个插件不是什么（禁止改偏的边界）

- 不是插件市场、不是远程安装器：默认只扫描本地目录（`Config.pluginDirs`，默认 `<dsh home>/agent-plugins`），不读任何市场清单，不做远程安装与版本管理。唯一例外：`sourcesFile`（默认 `<dsh home>/agent-plugins/sources.yml`，`false` 禁用）存在时，激活前按该 DSH 侧声明文件的 `plugins` map（name → source：本地绝对路径/相对声明文件的路径/git URL，`git+<url>#<子路径>` 选择仓库内子目录作插件根）把插件同步进安装根（git 源 fetch 到远端默认分支最新，无版本 pin）；同步先于扫描加载，加载阶段仍只读。
- 不是 Claude Code / Codex / CodeBuddy 插件系统的运行时兼容层：只读它们的**部署清单**来取名称、skills 根与 MCP 声明（见「核心设计决策 9」），**不读** `hooks.json`、`AGENTS.md` 代理文件，也不实现它们的 hook、agent、命令方言。`.codebuddy-plugin/` 不读。hook 与代理文件属于其他包（如 `hooks-claude-code`）的职责，不要合并进来。
- 不实现 Agent Plugins 1.0 的 `agents/`、`hooks/` 目录面——只消费 skills、commands、MCP 三样。
- 不写插件目录本身：loader 只读插件文件，**绝不修改已加载的插件**。唯一例外：`autoUpdate` 显式开启（默认关）时，激活前按各根目录 `installed.json` 记录刷新插件目录（版本字符串不等即整目录重拷 + 回写记录）；刷新先于扫描加载，加载阶段仍只读。

## 核心设计决策（每个都有测试，改前必须看后果）

1. **命名空间默认 `'auto'`**：`namespaceSkills` 默认 `'auto'`（无重名时保留裸名，发生重名时按 `minimalPluginPrefixes()` 自动加最短区分前缀；`true` 始终加 `<plugin>-<skill>`，`false` 始终保留裸名）。`namespaceCommands` 默认 `true`。
2. **过滤语义**：全局文件 `<dsh home>/agent-plugins.yml`。`enable` 是非空白名单；`disable` **恒胜**于 enable；`workspaces` 按 cwd 路径前缀（边界安全匹配）把该条目的 enable/disable **合并**到全局。`filterForWorkspace()` 是唯一合并点，改过滤必须同步改它和 `isPluginEnabled()`。
3. **MCP 挂载过滤**：MCP tools 挂在进程级 `ctx.tools`，不按单次会话动态过滤；激活时由 `isPluginEnabledForMcp()` 判定：显式全局 `disable` 不挂载；全局 `enable` 非空时仅挂载全局启用或至少被一个未同时 `disable` 的 workspace 启用的插件。
4. **插件根变量与 stdio `cwd`**：`${PLUGIN_ROOT}`（标准）和 `${CLAUDE_PLUGIN_ROOT}`（Claude Code 方言）都展开为插件根目录绝对路径。stdio server 声明了 `cwd` 时以它为准（插件相对路径解析到插件根之下，如 `cwd: "${PLUGIN_ROOT}/server"`）；**未声明 `cwd` 才回退插件根**。HTTP headers 支持 `headers` 内 `${ENV_VAR}` 展开与 Codex 风格 `env_http_headers`。
5. **serverName 规范化**：先剥离 `serverKey` 中与 `pluginName` 重复的前缀，再拼为 `ap_<plugin>_<effectiveKey>`，非法字符替换为 `_`，截断 32 字符；重名时后者跳过并警告（不自动改名）。
6. **fail-soft 边界**：单个 skill/command/mcp 条目坏 → 跳过该条目 + 日志警告；**所有**清单都坏或都不存在 → 拒绝整个插件（只有一个坏方言清单、标准清单完好时，只记 problem 并继续用标准清单）；跨根同名插件 → 先者赢。不要改成"一个坏条目拖垮整个插件"。
7. **技能注册走 cwd 敏感 provider**（`PluginSkillProvider`）：因为要按会话 workspace 过滤，不能用一次性 `ctx.skills.register()`。provider 的 `list()` 每次读全局过滤文件并按 `options.cwd` 合并。
8. **内置刷新先于加载**（`autoUpdate`，默认关）：`apply()` 在 `discoverPlugins()` 之前对每个 `pluginDirs` 根读 `installed.json`（`source`/`version`），source 的 `plugin.json` 版本与记录**字符串不等**即刷新——staging 目录整树复制（排除 `.git`/`.temp`/`__pycache__`/`node_modules`/`installed.json`/`*.pyc`，深度上限 64 防符号环）→ 删旧目录 → rename 落位；成功才回写记录（保留未知字段，只改 `version`/`installedAt`）。任何失败 fail-soft 跳过该插件并 warn，绝不破坏旧安装、不阻断启动。刷新先于扫描，因此本次激活直接用新文件；刷新只在激活时跑一次，不做进程间锁（并发启动最后写者赢，均为完整快照）。改刷新语义必须同步改 `refreshInstalledPlugins()` 和 `auto-update.spec.ts`。
9. **方言清单回退（`.codex-plugin` → `.claude-plugin`）**：一个插件目录可由标准 `plugin.json` 或任一方言清单提供身份与配置。排名是 `plugin.json` > `.codex-plugin/plugin.json` > `.claude-plugin/plugin.json`；**每项贡献（名称、skills 根、MCP 声明）各自取排名最高且提供了该项的清单**，方言只补标准没给的那一项，不做字段级深合并、不整体接管。发现阶段任一清单存在即可加载（因此只带方言的插件不会被跳过）。方言 `skills` 支持字符串或数组（插件相对路径，缺省回退 `skills/`）；方言 `mcpServers` 支持内联 map 或**插件相对 JSON 路径**（Claude Code 写法）。`${CLAUDE_PLUGIN_ROOT}` 与 `${PLUGIN_ROOT}` 都展开为插件根。`.codebuddy-plugin/` 不读。改方言语义必须同步改 `readManifestFace()`、`loadMcpServers()` 与 `manifest.spec.ts` 的 dialect 用例。
10. **MCP 传输类型归一**：`stdio` / `http` / `streamable-http` 三种拼写都接受（插件自带的 `mcp.json` 用 `streamable-http`；Claude Code 用 `http`），统一归一到 `streamable-http` 传输；`type` 可省略，按 `command`（stdio）或 `url`（http）推断——Codex 方言对内联 HTTP 服务器不写 `type`。两者都缺才拒绝。

编译报错速查见 `INSTALL.md` 的「编译报错速查表」。

## 测试必须覆盖的行为面

- `manifest.spec.ts`：plugin.json 校验、skill/command frontmatter 解析、`${PLUGIN_ROOT}`/`${CLAUDE_PLUGIN_ROOT}` 展开、stdio `cwd`（声明值解析到插件根之下、未声明回退插件根）、stdio/http/streamable-http 三种 MCP 归一、省略 `type` 的传输推断、junction 目录发现、坏条目 fail-soft；方言面必须覆盖：只带 Codex 清单可加载、只带 Claude 清单可加载（含 `mcpServers` 指向外部 JSON）、标准清单压过方言、Codex 压过 Claude、方言 `skills` 声明决定 skills 根、方言指向的 MCP 文件缺失时 fail-soft、只有坏方言清单时仍拒绝整个插件。
- `agent-plugins.spec.ts`：命名空间（开/关）、`isPluginEnabled` 语义、全局过滤文件解析、`filterForWorkspace` 前缀合并、命令注入、被禁用插件的技能隐藏与命令报错。
- `mcp-mount.spec.ts`：MCP 子插件挂载、config 传递、重名跳过。
- `auto-update.spec.ts`：installed.json 缺失/坏 JSON/非对象跳过、记录 key 与 source 校验（相对路径、缺 plugin.json、无版本）、版本相同不动文件、版本不同重拷+回写（未知字段保留）、排除名单剥离、拷贝失败旧安装完好且无 staging 残留、`autoUpdate` 默认关零写入、开启后本次激活即加载新版本（集成在 agent-plugins.spec.ts）。
- `marketplace.spec.ts`：声明文件缺失/坏 YAML fail-soft、坏条目跳过且不拖垮其余条目、相对/绝对/git 三种 source、git 源真实 clone/fetch（file:// 本地仓库）、版本相同不重拷、版本不同重拷+回写、git 失败（clone/fetch 失败）跳过且旧安装完好、排除名单剥离、拷贝深度超限旧安装完好、省略 source 保留 installed.json 记录源（apply 层在 agent-plugins.spec.ts 的 mount 显式传 `sourcesFile: false` 隔离）。

新增行为 = 新增测试，不要在已有用例上凑合。
