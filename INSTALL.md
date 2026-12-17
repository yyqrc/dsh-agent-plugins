# agent-plugins 安装与故障速查（独立包）

本文面向把 `@yyqrc/dsh-agent-plugins` 装进 DeepSeek Harness（DSH）的人或 AI。从 `0.3.0` 起本包已完全脱离 DSH 源码 monorepo，直接依赖已发布的 `@deepseek-ai/*` 包，可独立安装、构建与测试。

## 前置条件

1. **Node ≥ 22**。
2. **pnpm 11.7.0**（`pnpm-workspace.yaml` 已包含 `@deepseek-ai/dsh-*@0.3.0-rc.2` 的 `minimumReleaseAgeExclude`）。
3. 已安装的 DSH profile 目录（Windows Desktop 默认 `~/.dsh/profiles/desktop`）。
4. DSH profile 装配文件（`~/.dsh/profiles/desktop/cordis.patch.yml`）中注册 loader：
   ```yaml
   - insert:
       - id: agent-plugins
         name: '@yyqrc/dsh-agent-plugins'
   ```
   修改后重启 DSH 生效。

## 安装步骤

### A. 从 npm 安装（发布后推荐）

```powershell
cd $env:USERPROFILE\.dsh\profiles\desktop
pnpm add @yyqrc/dsh-agent-plugins
```

### B. 从本地仓库构建并链接（Windows Desktop）

```powershell
git clone https://github.com/yyqrc/dsh-agent-plugins.git
cd dsh-agent-plugins
pnpm install
npm run verify
pwsh -File .\install-desktop.ps1
```

`install-desktop.ps1` 会在 `~/.dsh/profiles/desktop/node_modules/@yyqrc/dsh-agent-plugins` 创建指向本仓库的 junction（支持 `-DshHome` 与 `-Profile` 参数），并清理已失效的旧 `@deepseek-ai` junction。脚本不会自动修改 profile 的 `package.json` 或 `cordis.patch.yml`；本地链接时请在 `~/.dsh/profiles/desktop/package.json` 的 `dependencies` 中加入：

```json
"@yyqrc/dsh-agent-plugins": "link:<path-to-repo>"
```

### C. 源码改动后重新构建

```powershell
npm run verify   # 等价于 tsc --noEmit && build (tsc + tsdown) && vitest run
```

运行中的 DSH 只读取 `lib/index.js`，改动 `src/` 后必须重新执行 `npm run build`（或 `npm run verify`）并重启 DSH。

### D. 重启 DSH 验证

重启后新开/恢复会话，检查技能目录里是否出现已启用插件的技能（`namespaceSkills` 默认为 `'auto'`：无重名时保留裸名，发生重名时自动加最短区分前缀）。看不到就先按下面排查。

## 插件目录要满足什么（发现与清单）

每个扫描根下一层的目录，只要带下面**任一**清单就会被加载：

- 标准 `plugin.json`（Agent Plugins 1.0）
- `.codex-plugin/plugin.json`（Codex 部署清单）
- `.claude-plugin/plugin.json`（Claude Code 部署清单）

三者排名 `plugin.json` > `.codex-plugin` > `.claude-plugin`，且**每项配置各自取排名最高且提供了该项的清单**：名称、skills 根、MCP 声明互不牵连，方言只补标准没给的那一项（不做字段级合并，也不整体接管）。所以"标准 `plugin.json` 只写 name、skills 和 MCP 都写在 `.codex-plugin` 里"是受支持的常见形态。

- skills 根缺省是 `skills/`；方言声明了 `skills`（字符串或数组，插件相对路径）时以它为准。
- MCP 取**第一个有内容的来源**：标准 `mcp.json`，或方言的 `mcpServers`（内联 map，或插件相对 JSON 路径，如 `"./.claude-mcp.json"`）。
- `type` 可省略（按 `command`/`url` 推断）；`stdio`、`http`、`streamable-http` 三种拼写都接受，后两者都归一到 `streamable-http`。
- `${PLUGIN_ROOT}` 与 `${CLAUDE_PLUGIN_ROOT}` 都展开为插件根目录，`cwd` 强制为插件根。
- 只读**部署清单**：方言的 hook、agent、command、市场元数据都不实现，`.codebuddy-plugin/` 不读。

### 过滤名单按清单 `name` 匹配，不是目录名

`~/.dsh/agent-plugins.yml` 的 `enable`/`disable` 匹配的是 `plugin.json` 的 `name` 字段。**目录名与 `name` 不一致时，必须写 `name`**，否则插件虽已加载却会在技能目录里消失。例如：目录 `sample_mcp` 的清单 `name` 是 `sample-mcp`，名单里写 `sample_mcp` 会静默隐藏该插件。

排查手法：打印每个已装插件的清单名，与 `agent-plugins.yml` 的名单逐条比对。

## 编译报错速查表

| 报错 | 原因 | 处理 |
|---|---|---|
| `ERR_PNPM_NO_OFFLINE_META ... node-addon-require-builtin` | 离线缓存缺包 | 去掉 `--offline` 直接 `pnpm install`（需要网络） |
| `This project is configured to use 11.7.0 of pnpm. Your current pnpm is vX.Y.Z` | pnpm 版本不对 | 按「前置条件 2」装 11.7.0 |
| `error TS1443: Module declaration names may only use ' or " quoted strings` | 文件头 `@module` JSDoc 里用了反引号或 `/*` | 把 `@module` 注释里的反引号/斜线星号改写成普通文字 |
| `noImplicitAny / TS7006: Parameter 'x' implicitly has an 'any' type` | 严格模式 | 给参数补显式类型（DSH 全仓 `strict: true`，不允许 any 隐式） |
| `oxlint @stylistic(max-len): This line has a length of N. Maximum allowed is 140` | 行长超 140 | 换行拆开，别用 `// oxlint-disable` 除非有注释说明理由 |
| `oxlint typescript(no-unnecessary-type-assertion)` | 多余类型断言 | 删掉断言（DSH 规则：typed 同进程边界信任 TS，不加运行时防御） |
| `@deepseek-ai/dsh-invariants must be a workspace:^ peerDependency`（package-invariants gate） | 新包缺 invariant 配套 | package.json 的 peer/dev 都加 `@deepseek-ai/dsh-invariants: workspace:^`，tsconfig references 加 `../../runtime-diagnostics/invariants` |
| `package.json version must match root version X`（constraints gate） | 插件版本没跟 DSH 根版本同步 | 把 `version` 改成根 package.json 的版本 |
| `expected a package here (no package.json found)`（constraints gate） | DSH 仓库里存在没有 package.json 的残留目录（如被合并掉的 `client/web-react`） | 删除该残留目录（这不是插件的问题） |
| `session header cwd must be an absolute path`（测试失败） | 测试里 fake session 的 cwd 给了空串 | 用 `process.cwd()` 或绝对路径 |
| 测试全绿但运行中 DSH 看不到插件技能 | `lib/` 是旧的（改 src 后没跑 tsdown） | 重新跑「步骤 C」的 tsdown，然后重启 DSH |
| 技能目录里有插件技能，但模型工具表里看不到该插件的 MCP 工具 | 宿主工具可见性策略收口了工具面，MCP 工具已注册但默认 `hidden` | 见下方「MCP 工具默认不进模型工具表」——这是宿主部署策略，不是挂载失败 |
| `ERR_MODULE_NOT_FOUND` 从独立插件仓的 `lib/` 报缺少 workspace 包 | 独立仓 `node_modules` 未 junction 到 DSH 编译锚点 | 先在 DSH 根运行 `pnpm install`，再运行 `install.ps1` 创建依赖 junction |

## MCP 工具默认不进模型工具表（不是故障）

改完 loader 重启后，常见误判是「技能出现了、但 MCP 工具没出现 = 挂载失败」。实际上**挂载、注册、进工具表是三件事**：

1. **挂载**：loader 把 `mcp.json` / 方言 `mcpServers` 的每个 server 作为 `dsh-mcp-client` 子插件拉起 → 看子进程是否存在（如 `python.exe .../demo_mcp.py`）、http 型看端口是否从仅 Listen 变为 Established。
2. **注册**：工具以 `mcp__ap_<plugin>_<server>__<tool>` 进 `ctx.tools` 注册表 → 用宿主的工具目录接口按关键字查得到即已注册。
3. **进工具表**：`request/header` 里模型实际看到的列表。部分宿主部署会默认把 MCP 工具收口为 `hidden`（仅暴露少量常驻工具），所以注册表里有、工具表里没有是正常的策略结果。

判定方法：先按顺序确认 1、2 成立；若宿主启用了工具延迟解锁，显式解锁目标工具后，**下一个** `request/header` 才会带上它。

> 该可见性策略属于宿主部署，不归本 loader 管；loader 的职责只到第 2 步「注册进 `ctx.tools`」。如果第 1 或第 2 步就不成立，才回来查本插件（方言清单是否被读到、`serverName` 是否规范化、类型是否可识别）。

## 验证与迭代

```powershell
npm run typecheck   # tsc --noEmit
npm run build       # tsc -p tsconfig.build.json && tsdown
npm test            # vitest run
npm run verify      # 以上三步一次跑完
```

三条全绿且 `lib/index.js` 已生成才算构建与测试通过；运行态验证需要重启 DSH 后检查会话技能目录与 MCP 挂载。`lib/` 与 `node_modules/` 均在 `.gitignore` 中，不提交到 Git；执行 `npm publish` 时 `prepublishOnly` 会自动跑一次 `npm run verify`。

## 可选：启动时自动更新已装插件

在 profile patch（`~/.dsh/profiles/web/cordis.patch.yml`）的 agent-plugins 行上加 `config.autoUpdate: true`：

```yaml
- insert:
    - id: agent-plugins
      name: '@yyqrc/dsh-agent-plugins'
      config:
        autoUpdate: true
```

开启后每次 DSH 启动会在扫描前读 `~/.dsh/agent-plugins/installed.json`，对比每个记录的 `source` 目录 `plugin.json` 版本与记录版本，不等就整目录重拷（排除 `.git`/`node_modules` 等）并回写记录；本次启动即加载新版本。任何失败只告警并跳过该插件，不影响启动。验证：把某个源目录的 `plugin.json` 版本号改大，重启 DSH，看日志出现 `auto-update refreshed "<name>" <old> -> <new>` 且 `installed.json` 的版本已更新。

## 可选：DSH 侧声明安装（sourcesFile）

`autoUpdate` 只处理「已装插件按 installed.json 的 source 刷新」。要**声明装哪些插件、每个从哪装**（本地路径或 git URL），用 `config.sourcesFile` 指向一个 DSH 侧声明文件（默认 `<dsh home>/agent-plugins/sources.yml`，存在即启用）：

```yaml
# ~/.dsh/agent-plugins/sources.yml —— DSH 侧安装声明，不依赖任何市场清单
plugins:
  demo-toolkit:
    source: D:/plugin-sources/demo-toolkit      # 本地绝对路径
  sample-engine:
    source: ./market/plugins/sample-engine       # 相对本文件的路径
  demo-mcp:
    # git URL；#子路径 选择仓库内子目录作为插件根（多插件共享一个仓库）
    source: git+https://git.example.com/team/plugin-sources.git#demo_mcp
```

默认路径已生效，无需改 patch；要显式指定或禁用，在 profile patch 里配置：

```yaml
- insert:
    - id: agent-plugins
      name: '@yyqrc/dsh-agent-plugins'
      config:
        sourcesFile: C:/Users/<you>/.dsh/agent-plugins/sources.yml
        # sourcesFile: false   # 完全禁用声明同步（不读文件、不碰 git、无网络）
```

每次 DSH 启动在扫描前读取声明文件，对每个声明的插件按 `source` 同步到 `pluginDirs[0]`（默认 `~/.dsh/agent-plugins`）：

- `source` 为绝对路径或相对声明文件的路径 → 本地复制，与 `autoUpdate` 同语义；
- `source` 为 git URL（`git+https://...` / `git+git@...`，`git+` 前缀可选）→ 先 `git clone`（首次）或 `git fetch`（已有缓存，缓存在 `~/.dsh/agent-plugins/.marketplace-git/`，同一仓库 URL 只克隆一份），取远端默认分支最新（**无版本 pin**），再按 `plugin.json` 版本与 `installed.json` 记录比较，不等才重拷 + 回写记录；`#子路径`（如 `git+https://...git#demo-toolkit`）把仓库内子目录作为插件根；
- 省略 `source` → 保留 installed.json 记录的 source（只声明"继续托管"）。

任何失败（git 不可用/网络错误/版本缺失/拷贝失败）只告警并跳过该插件，不破坏旧安装、不阻断启动。验证：把某插件的源版本改大后重启 DSH，看日志出现 `sources sync updated "<name>" <old> -> <new>`，`installed.json` 记录同步更新，本次会话加载新版本。

> 注意：声明文件不存在时同步为空（不报错）；`sourcesFile: false` 才完全禁用。未声明（或禁用）的插件即使已安装也保持不动。现有 `install-dsh-plugins.ps1` 手动流程仍可用，两者共用 `installed.json` 簿记格式。

## 常见误操作

- **只改 `src/` 不重建 `lib/`** → 运行中的 DSH 用的是旧代码，改了半天不生效。
- **手动复制目录而不是 junction / `pnpm add`** → 源码更新后要重新复制，junction 会自动跟随。
- **忘了重启 DSH** → 插件清单和 `lib/index.js` 在激活边界加载，重启后生效。
