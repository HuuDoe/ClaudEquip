# Research: how gsd https github com gsd build get shit done w

*Generated: 3/11/2026, 2:43:09 PM*

---

# How GSD Works, Why It Uses `npx`, How It Adapts Across AI Agents, and What ClaudEquip Should Learn

## Executive Summary

[GSD](https://github.com/gsd-build/get-shit-done) is not primarily a “plugin package” in the narrow Claude/Copilot sense; it is an **npm-distributed installer plus a shared workflow corpus**. The npm package exposes a single executable, `get-shit-done-cc`, whose job is to copy commands, agents, workflows, hooks, and helper scripts into the target runtime’s config directory, then rewrite those files and settings for that runtime.[^1][^2]

That packaging choice explains why installation happens through `npx get-shit-done-cc@latest` rather than a host-native “plugin install” command. GSD needs to do more than drop in a static manifest: it prompts for runtime and install scope, writes into different config roots for Claude/OpenCode/Gemini/Codex, mutates settings files, injects hooks, generates Codex `config.toml` plus per-agent `.toml` files, and applies runtime-specific content rewrites.[^2][^3][^4]

Compatibility is handled through a **single source-of-truth authoring format** that looks closest to Claude Code markdown, plus a set of install-time adapters that flatten commands for OpenCode, convert commands to skills for Codex, rewrite frontmatter and tool names for Gemini/OpenCode, rewrite `~/.claude` paths for each host, and add host-specific config such as Gemini experimental agents and OpenCode permissions.[^5][^6][^7][^8]

For ClaudEquip, the big lessons are architectural rather than cosmetic: keep one canonical content format, do host translation at install/render time, merge into user-owned config with markers instead of overwriting it, verify installs and preserve local patches, and build explicit portability shims for cross-platform/path-size/runtime mismatches.[^9][^10][^11][^12]

## Architecture / System Overview

```text
                npm package: get-shit-done-cc
                           │
                           ▼
                  bin/install.js (installer)
                           │
        ┌──────────────────┼──────────────────┬──────────────────┐
        ▼                  ▼                  ▼                  ▼
   Claude Code         OpenCode            Gemini CLI          Codex
   ~/.claude           ~/.config/          ~/.gemini           ~/.codex
                       opencode
        │                  │                  │                  │
        │                  │                  │                  ├─ skills/gsd-*/SKILL.md
        │                  │                  │                  ├─ agents/*.md + agents/*.toml
        │                  │                  │                  └─ config.toml merge
        │                  │                  │
        ├─ commands/gsd    ├─ command/gsd-*   ├─ commands/gsd    ├─ no settings.json path
        ├─ agents/*.md     ├─ agents/*.md     ├─ agents/*.md     │
        ├─ hooks/*.js      ├─ no session hook ├─ hooks/*.js      │
        └─ settings.json   └─ opencode.json   └─ settings.json   │
                           permissions            + experimental agents

Shared source content:
- commands/gsd/*.md
- agents/gsd-*.md
- get-shit-done/workflows/*.md
- get-shit-done/bin/lib/*.cjs
- hooks/dist/*.js
```

At runtime, the installed command file is only a thin entry point. For example, `/gsd:quick` declares the user-facing command, then delegates to `@~/.claude/get-shit-done/workflows/quick.md`. That workflow calls `gsd-tools.cjs init quick ...`, creates or locates planning files under `.planning/`, and spawns named subagents such as `gsd-planner` and `gsd-plan-checker` to execute the work.[^13][^14]

Underneath those workflows is a Node helper layer in `get-shit-done/bin/lib/*.cjs`. That layer carries model-profile defaults, file/state helpers, roadmap/phase lookup, and output logic. One notable portability shim is the `@file:` protocol: when JSON output exceeds roughly 50 KB, `core.cjs` writes the payload to a temp file and returns `@file:/tmp/...` so workflows can re-read it instead of overrunning the host tool buffer.[^15]

## Why GSD Uses `npx` Instead of “plugin install”

The short answer is: **because GSD is shipping an installer, not just shipping static plugin assets**.[^1][^2]

The npm package advertises a single executable binary mapping, `get-shit-done-cc -> bin/install.js`, and the README’s only supported install/update path is `npx get-shit-done-cc@latest`.[^1][^16] That means the supported distribution contract is “run my installer,” not “copy this plugin directory into one host-specific registry.”[^1][^16]

Source-wise, `install.js` is doing a lot of host-aware work that a generic plugin installer would not necessarily do for multiple runtimes:

- it parses runtime flags for `--claude`, `--opencode`, `--gemini`, `--codex`, and `--all`;[^17]
- it resolves different config roots per runtime, including env-var overrides like `CLAUDE_CONFIG_DIR`, `OPENCODE_CONFIG_DIR`, `GEMINI_CONFIG_DIR`, and `CODEX_HOME`;[^18]
- it installs different directory layouts depending on the runtime (`commands/gsd/` for Claude/Gemini, `command/gsd-*` for OpenCode, `skills/gsd-*` for Codex);[^3]
- it copies hooks, writes a local `package.json` forcing CommonJS mode, updates `settings.json`, updates `opencode.json`, and generates Codex `config.toml` and per-agent TOML files.[^4][^8][^11]

So the practical reason you “have to” use `npx` is that **GSD’s install step is materially transformative**. It is not just downloading assets; it is selecting a target host, rendering host-specific variants, and merging them into user config safely-ish and idempotently.[^3][^4][^10]

A second reason is cross-host scope. GSD supports Claude Code, OpenCode, Gemini CLI, and Codex in one package, while the README explicitly documents different invocation syntaxes and layouts for each host. Codex alone is called out as “skills-first” and installed as `skills/gsd-*/SKILL.md` rather than command prompts.[^16] A single npm installer is a natural fit for that host-agnostic distribution model; a host-native plugin install path would be narrower and would not solve Codex/OpenCode/Gemini installation in the same mechanism.[^3][^16]

One notable non-feature: at this commit, I found **no Copilot-specific install path** in the installer. The runtime selector only includes `claude`, `opencode`, `gemini`, and `codex`, and the README advertises those same four runtimes.[^16][^17]

## How GSD Works Internally

### 1. Thin command stubs point at workflows

The command files are intentionally thin. `/gsd:quick` defines the command, allowed tools, and then sets its `execution_context` to `@~/.claude/get-shit-done/workflows/quick.md`; the command body says to execute that workflow end-to-end.[^13]

That means the real logic lives in shared workflow markdown rather than being duplicated across commands. This keeps user-facing commands small and makes the workflow documents the real source of orchestration behavior.[^13]

### 2. Workflows call helper binaries to initialize state

The `quick.md` workflow first runs:

```bash
INIT=$(node "$HOME/.claude/get-shit-done/bin/gsd-tools.cjs" init quick "$DESCRIPTION")
if [[ "$INIT" == @file:* ]]; then INIT=$(cat "${INIT#@file:}"); fi
```

and then parses the returned JSON to find models, directories, flags, and state. Later in the same workflow it spawns a `gsd-planner` subagent and optionally a `gsd-plan-checker` loop.[^14]

The same pattern appears in `new-project.md`: it runs `gsd-tools.cjs init new-project`, uses the result to decide whether the project is greenfield or brownfield, and only then continues into questioning/research/roadmap flow.[^19]

### 3. The helper library owns durable state logic

`core.cjs` exposes model profiles, config loading, filesystem helpers, and output behavior. Model selection is table-driven by agent name (`gsd-planner`, `gsd-executor`, etc.), and `loadConfig()` merges defaults with project config while preserving backward compatibility, such as migrating `depth` to `granularity`.[^20][^21]

The tests show that this helper layer is treated as product surface, not throwaway glue: `core.test.cjs` validates defaults, nested config handling, override precedence, and migration behavior, while `init.test.cjs` checks quick-task numbering/slug generation and brownfield detection for `new-project`.[^22][^23]

### 4. Hooks add “operational UX” on top of the workflows

For Claude/Gemini-like runtimes, the installer deploys three hooks:

- `gsd-check-update.js` checks npm for newer package versions in the background and stores the result in a cache file;[^24]
- `gsd-statusline.js` renders the model/current task/context bar and writes context metrics to `/tmp/claude-ctx-{session}.json`;[^25]
- `gsd-context-monitor.js` reads that bridge file on `PostToolUse`/`AfterTool` and injects low-context warnings back into the agent conversation as `additionalContext`.[^26]

Those hooks are then wired into `settings.json` by the installer, with Gemini using `AfterTool` instead of `PostToolUse`, and with Gemini also enabling `experimental.enableAgents` because custom sub-agents require it.[^8]

## How GSD Handles Compatibility Across Agents

## Shared strategy: author once, transform at install time

The most important compatibility pattern is that GSD appears to **author its source content in a Claude-ish superset**, then rewrite it during install for other runtimes.[^5][^6][^7]

Examples:

- `copyWithPathReplacement()` rewrites `~/.claude/`, `$HOME/.claude/`, and `./.claude/` references to the target runtime path before writing installed files.[^5]
- It conditionally converts content for OpenCode, Gemini, and Codex rather than maintaining four separate source trees.[^5]
- After installation, the installer even scans non-Claude installs for leaked `~/.claude` references and warns if any escaped conversion.[^8]

That is the core pattern: **single content source, multiple rendering passes**.[^5][^8]

### Claude Code

Claude is the baseline/source format. For Claude installs, GSD writes nested `commands/gsd/`, copies agents largely as-authored, installs bundled hooks, and merges hook/statusline configuration into `settings.json`.[^3][^4][^8]

The workflows and commands themselves assume Claude-style primitives such as `Task(...)`, `AskUserQuestion(...)`, `allowed-tools`, and slash-command syntax like `/gsd:quick`.[^13][^14][^19]

### OpenCode

OpenCode compatibility is handled as a file-layout and frontmatter transformation problem.

The installer flattens `commands/gsd/*.md` into `command/gsd-*.md`, because OpenCode expects flat command files like `/gsd-help` rather than nested `commands/gsd/help.md`.[^3][^27] During conversion it rewrites tool names (`AskUserQuestion -> question`, `SlashCommand -> skill`, `TodoWrite -> todowrite`), converts `/gsd:` command references to `/gsd-`, rewrites Claude paths to `~/.config/opencode`, and maps `subagent_type="general-purpose"` to OpenCode’s `general`.[^7]

OpenCode also has explicit permission needs. `configureOpencodePermissions()` modifies `opencode.json` to allow reading the installed `get-shit-done/*` reference docs and to allow `external_directory` access for those paths; importantly, it first parses existing JSONC and refuses to overwrite the file if parsing fails.[^12]

### Gemini CLI

Gemini compatibility is deeper than path/layout changes because the command/agent schema differs.

For agents, `convertClaudeToGeminiAgent()` rewrites frontmatter so `tools:` becomes a YAML array, remaps tool names to Gemini’s built-ins, removes unsupported `color:` fields, excludes `mcp__*` tools, strips HTML `<sub>` tags, and rewrites `${VAR}` shell patterns to `$VAR` because Gemini would otherwise treat `${...}` as unresolved template parameters.[^6]

For commands, Gemini gets TOML rather than markdown prompts through `convertClaudeToGeminiToml()`.[^27] The installer also flips Gemini’s post-tool hook event name from `PostToolUse` to `AfterTool` and enables `settings.experimental.enableAgents = true`, which the source comment says is required for custom sub-agents.[^8]

### Codex

Codex is the most structurally different target, and GSD treats it that way.

First, command markdown is not installed as commands at all. Instead, the installer converts each Claude command into a **Codex skill directory** with `SKILL.md` via `copyCommandsAsCodexSkills()`, and the README explicitly documents that Codex installs use `skills/gsd-*/SKILL.md` rather than custom prompts.[^16][^28]

Second, the body of those skills gets a Codex adapter header explaining how to translate Claude concepts into Codex ones: `AskUserQuestion -> request_user_input`, `Task(...) -> spawn_agent(...)`, and parallel waits/cleanup via `wait(ids)` and `close_agent(id)`.[^29][^30] This is not just documentation theater; the tests assert that these adapter sections are present and include the expected mappings.[^30]

Third, agent files are converted to Codex-specific markdown with a `<codex_agent_role>` block and stripped-down frontmatter, then each agent gets a generated `.toml` config file containing `sandbox_mode` and `developer_instructions` from the markdown body.[^11][^31]

Fourth, GSD merges its own feature flags and agent registrations into Codex `config.toml` rather than replacing the whole file. The generated block enables `multi_agent` and `default_mode_request_user_input`, adds `[agents]` defaults, and defines each GSD agent in `[agents.<name>]` with a `config_file`. The merge logic is marker-based and idempotent, and the tests explicitly verify preservation of user sections and repeated-merge safety.[^31][^32]

### What compatibility is *not*

GSD’s compatibility strategy is **not** “write one perfect portable prompt and hope every host interprets it the same way.” It is closer to a mini build system:

- source files are canonical in one format;[^5]
- install-time transforms rewrite syntax, paths, metadata, and layout per host;[^3][^5][^6][^7][^28]
- runtime config is merged host-by-host (`settings.json`, `opencode.json`, `config.toml`);[^8][^12][^32]
- tests lock down these adapters, especially for Codex config behavior.[^30][^32]

## Why This Design Works

GSD keeps the **workflow semantics** stable while treating host integration as an adapter problem. The workflow still means “initialize state, spawn planner, maybe spawn checker/verifier, update planning artifacts”; what changes is command syntax, skill packaging, hook event names, frontmatter schema, and config location.[^13][^14][^19]

That separation is what makes the system maintainable. The tests reinforce this: compatibility tests focus on adapter correctness (frontmatter conversion, Codex config generation/merge), while core/init tests focus on domain behavior such as config loading, task numbering, and brownfield detection.[^22][^23][^30][^32]

## What ClaudEquip Should Learn from GSD

### 1. Keep one canonical source format; render host variants at install time

This is GSD’s strongest reusable idea. ClaudEquip should avoid maintaining separate command/skill trees for Claude, Copilot, Codex, etc. Instead, keep a canonical markdown/shell source format and add a small renderer/installer that emits host-specific layouts and metadata.[^5][^28]

For ClaudEquip specifically, that means your `dispatch`, `status`, `stop`, and worker instructions can remain logically single-source, while install-time adapters flatten/rename/render for each host. GSD proves this is viable across meaningfully different hosts.[^3][^5][^28]

### 2. Treat install as a merge problem, not a copy problem

GSD does not just overwrite host config. For Codex it appends or replaces only the GSD-managed block in `config.toml` using a marker, preserving user-owned sections and ensuring idempotent re-runs.[^10][^32] For OpenCode it refuses to overwrite an unreadable `opencode.json`.[^12]

ClaudEquip should do the same for any future `settings.json`, `hooks.json`, `config.toml`, or Copilot-equivalent integration: mark your owned block, merge into the file, and keep uninstall symmetrical.[^10][^12][^32]

### 3. Build explicit host adapters for syntax differences

GSD does not hide host differences; it codifies them. OpenCode gets flattened commands and renamed tools; Gemini gets different frontmatter and hook events; Codex gets skills plus TOML plus a role header.[^6][^7][^8][^11][^28]

For ClaudEquip, this argues against hoping one `plugin.json`/command format will magically work everywhere. A data-driven adapter layer is safer than ad hoc conditionals scattered through scripts.[^3][^7][^8]

### 4. Add verification passes for portability leaks

A subtle but excellent pattern: after non-Claude installs, GSD scans the installed files for leaked `~/.claude` references and warns if any remain.[^8] That is the kind of cheap invariant check ClaudEquip should copy.

Good candidates for ClaudEquip post-install validation:

- no leaked host-specific paths in non-native installs;
- all generated hooks/commands point at real script paths;
- worker binary references resolve;
- per-host config blocks are present exactly once.

### 5. Preserve local user modifications across upgrades

GSD writes a file manifest, computes hashes, saves local patches before reinstalling, and reports how to reapply them after install.[^9] That is a useful pattern for ClaudEquip if you expect users to tweak generated commands or config templates.

Especially for a tool that may install into user config directories, “upgrade without nuking local edits” is a real product feature, not a nice-to-have.[^9]

### 6. Bake in cross-platform escape hatches early

The `@file:` output protocol exists because host output buffers and Windows temp-path behavior caused real failures; the repo even has a dedicated commit fixing workflows that forgot to resolve `@file:` responses.[^15][^33]

ClaudEquip already cares about filesystem signaling and background workers, so you should assume similar portability seams will matter: long outputs, path normalization, tmux/non-tmux environments, Windows temp/quoting behavior, and different hook event names. GSD’s lesson is to make those seams explicit and test them, not bury them in “should work” assumptions.[^8][^15][^33]

### 7. Do not copy GSD’s exact trust model blindly

One thing **not** to cargo-cult: the README recommends running Claude with `--dangerously-skip-permissions` for smoother automation.[^34] That may be aligned with GSD’s philosophy, but ClaudEquip’s PRD explicitly treats safety and shell-boundary hardening as non-negotiable. The transferable pattern is the adapter/install architecture, not the blanket permission posture.[^34]

## Bottom Line for ClaudEquip

The most important thing to copy from GSD is **not** its prompts. It is its packaging model:

1. one canonical workflow/content source;
2. one installer/renderer that knows host differences;
3. config merges instead of overwrites;
4. runtime-specific post-processing and validation;
5. upgrade/uninstall discipline with markers and manifests.[^3][^5][^8][^9][^10]

If ClaudEquip adopts that shape, you can support Claude/Copilot/Codex-style environments without forking the product into separate repos or letting compatibility logic leak into every shell script. That is exactly the engineering move GSD got right.[^3][^5][^28]

## Confidence Assessment

**High confidence:** GSD is npm-first rather than plugin-registry-first; the installer is the real integration layer; Codex support is skill/TOML based; compatibility is handled by install-time transforms; and the repo currently targets Claude, OpenCode, Gemini, and Codex rather than Copilot. Those points are directly visible in `package.json`, `README.md`, and `bin/install.js`.[^1][^3][^6][^7][^8][^16][^17]

**Medium confidence:** “Why not plugin install?” as a product-strategy decision is partly inferred from the architecture because the repo does not contain an essay explicitly saying “we rejected plugin install because…”. The source strongly supports that conclusion by showing an installer that performs cross-runtime transformation and config mutation rather than shipping a static plugin manifest.[^1][^2][^3][^4]

**Low uncertainty areas:** I did not find Copilot support in this revision. If the project adds it later, the conclusion about current runtime coverage would need updating. Likewise, I analyzed the current published installer path and source layout at commit `2eaed7a8475839958f9ec76ca4c26d9a0bbfc33f`; future refactors may change exact file names or adapter mechanisms.[^16][^17]

## Footnotes

[^1]: [`gsd-build/get-shit-done`](https://github.com/gsd-build/get-shit-done) `package.json:1-15` (commit `2eaed7a8475839958f9ec76ca4c26d9a0bbfc33f`).

[^2]: [`gsd-build/get-shit-done`](https://github.com/gsd-build/get-shit-done) `bin/install.js:1875-1913` (commit `2eaed7a8475839958f9ec76ca4c26d9a0bbfc33f`).

[^3]: [`gsd-build/get-shit-done`](https://github.com/gsd-build/get-shit-done) `bin/install.js:1914-1952` (commit `2eaed7a8475839958f9ec76ca4c26d9a0bbfc33f`).

[^4]: [`gsd-build/get-shit-done`](https://github.com/gsd-build/get-shit-done) `bin/install.js:2029-2117` (commit `2eaed7a8475839958f9ec76ca4c26d9a0bbfc33f`).

[^5]: [`gsd-build/get-shit-done`](https://github.com/gsd-build/get-shit-done) `bin/install.js:1117-1172` (commit `2eaed7a8475839958f9ec76ca4c26d9a0bbfc33f`).

[^6]: [`gsd-build/get-shit-done`](https://github.com/gsd-build/get-shit-done) `bin/install.js:752-837` (commit `2eaed7a8475839958f9ec76ca4c26d9a0bbfc33f`).

[^7]: [`gsd-build/get-shit-done`](https://github.com/gsd-build/get-shit-done) `bin/install.js:839-944` (commit `2eaed7a8475839958f9ec76ca4c26d9a0bbfc33f`).

[^8]: [`gsd-build/get-shit-done`](https://github.com/gsd-build/get-shit-done) `bin/install.js:2030-2193` (commit `2eaed7a8475839958f9ec76ca4c26d9a0bbfc33f`).

[^9]: [`gsd-build/get-shit-done`](https://github.com/gsd-build/get-shit-done) `bin/install.js:1721-1775` and `bin/install.js:1844-1873` (commit `2eaed7a8475839958f9ec76ca4c26d9a0bbfc33f`).

[^10]: [`gsd-build/get-shit-done`](https://github.com/gsd-build/get-shit-done) `bin/install.js:640-740` (commit `2eaed7a8475839958f9ec76ca4c26d9a0bbfc33f`).

[^11]: [`gsd-build/get-shit-done`](https://github.com/gsd-build/get-shit-done) `bin/install.js:512-571` (commit `2eaed7a8475839958f9ec76ca4c26d9a0bbfc33f`).

[^12]: [`gsd-build/get-shit-done`](https://github.com/gsd-build/get-shit-done) `bin/install.js:1612-1677` (commit `2eaed7a8475839958f9ec76ca4c26d9a0bbfc33f`).

[^13]: [`gsd-build/get-shit-done`](https://github.com/gsd-build/get-shit-done) `commands/gsd/quick.md:1-45` (commit `2eaed7a8475839958f9ec76ca4c26d9a0bbfc33f`).

[^14]: [`gsd-build/get-shit-done`](https://github.com/gsd-build/get-shit-done) `get-shit-done/workflows/quick.md:68-76` and `get-shit-done/workflows/quick.md:228-340` (commit `2eaed7a8475839958f9ec76ca4c26d9a0bbfc33f`).

[^15]: [`gsd-build/get-shit-done`](https://github.com/gsd-build/get-shit-done) `get-shit-done/bin/lib/core.cjs:35-50` (commit `2eaed7a8475839958f9ec76ca4c26d9a0bbfc33f`).

[^16]: [`gsd-build/get-shit-done`](https://github.com/gsd-build/get-shit-done) `README.md:76-125` (commit `2eaed7a8475839958f9ec76ca4c26d9a0bbfc33f`).

[^17]: [`gsd-build/get-shit-done`](https://github.com/gsd-build/get-shit-done) `bin/install.js:36-60` (commit `2eaed7a8475839958f9ec76ca4c26d9a0bbfc33f`).

[^18]: [`gsd-build/get-shit-done`](https://github.com/gsd-build/get-shit-done) `bin/install.js:76-175` (commit `2eaed7a8475839958f9ec76ca4c26d9a0bbfc33f`).

[^19]: [`gsd-build/get-shit-done`](https://github.com/gsd-build/get-shit-done) `get-shit-done/workflows/new-project.md:44-82` (commit `2eaed7a8475839958f9ec76ca4c26d9a0bbfc33f`).

[^20]: [`gsd-build/get-shit-done`](https://github.com/gsd-build/get-shit-done) `get-shit-done/bin/lib/core.cjs:18-31` and `get-shit-done/bin/lib/core.cjs:68-129` (commit `2eaed7a8475839958f9ec76ca4c26d9a0bbfc33f`).

[^21]: [`gsd-build/get-shit-done`](https://github.com/gsd-build/get-shit-done/commit/c298a1a4dcd2b71af0a6b8732b3f6864774381c2) commit `c298a1a4dcd2b71af0a6b8732b3f6864774381c2` and [`gsd-build/get-shit-done`](https://github.com/gsd-build/get-shit-done) `get-shit-done/bin/lib/core.cjs:89-95` (commit `2eaed7a8475839958f9ec76ca4c26d9a0bbfc33f`).

[^22]: [`gsd-build/get-shit-done`](https://github.com/gsd-build/get-shit-done) `tests/core.test.cjs:31-124` and `tests/core.test.cjs:126-203` (commit `2eaed7a8475839958f9ec76ca4c26d9a0bbfc33f`).

[^23]: [`gsd-build/get-shit-done`](https://github.com/gsd-build/get-shit-done) `tests/init.test.cjs:632-672` and `tests/init.test.cjs:746-788` (commit `2eaed7a8475839958f9ec76ca4c26d9a0bbfc33f`).

[^24]: [`gsd-build/get-shit-done`](https://github.com/gsd-build/get-shit-done) `hooks/gsd-check-update.js:1-81` (commit `2eaed7a8475839958f9ec76ca4c26d9a0bbfc33f`).

[^25]: [`gsd-build/get-shit-done`](https://github.com/gsd-build/get-shit-done) `hooks/gsd-statusline.js:1-115` (commit `2eaed7a8475839958f9ec76ca4c26d9a0bbfc33f`).

[^26]: [`gsd-build/get-shit-done`](https://github.com/gsd-build/get-shit-done) `hooks/gsd-context-monitor.js:1-140` (commit `2eaed7a8475839958f9ec76ca4c26d9a0bbfc33f`).

[^27]: [`gsd-build/get-shit-done`](https://github.com/gsd-build/get-shit-done) `bin/install.js:946-1044` (commit `2eaed7a8475839958f9ec76ca4c26d9a0bbfc33f`).

[^28]: [`gsd-build/get-shit-done`](https://github.com/gsd-build/get-shit-done) `bin/install.js:1046-1107` (commit `2eaed7a8475839958f9ec76ca4c26d9a0bbfc33f`).

[^29]: [`gsd-build/get-shit-done`](https://github.com/gsd-build/get-shit-done) `bin/install.js:495-527` (commit `2eaed7a8475839958f9ec76ca4c26d9a0bbfc33f`).

[^30]: [`gsd-build/get-shit-done`](https://github.com/gsd-build/get-shit-done) `tests/codex-config.test.cjs:28-65` and `tests/codex-config.test.cjs:70-124` (commit `2eaed7a8475839958f9ec76ca4c26d9a0bbfc33f`).

[^31]: [`gsd-build/get-shit-done`](https://github.com/gsd-build/get-shit-done) `bin/install.js:573-704` and `bin/install.js:710-740` (commit `2eaed7a8475839958f9ec76ca4c26d9a0bbfc33f`).

[^32]: [`gsd-build/get-shit-done`](https://github.com/gsd-build/get-shit-done) `tests/codex-config.test.cjs:196-230` and `tests/codex-config.test.cjs:284-397` (commit `2eaed7a8475839958f9ec76ca4c26d9a0bbfc33f`).

[^33]: [`gsd-build/get-shit-done`](https://github.com/gsd-build/get-shit-done/commit/517ee0dc8fc9587c2f3650a3c88e8520dfe2700e) commit `517ee0dc8fc9587c2f3650a3c88e8520dfe2700e`.

[^34]: [`gsd-build/get-shit-done`](https://github.com/gsd-build/get-shit-done) `README.md:144-184` (commit `2eaed7a8475839958f9ec76ca4c26d9a0bbfc33f`).
