# Claude Code Source — Research Findings

## Repo Structure

Claude Code is open source at `github.com/anthropics/claude-code` (Apache 2.0).
Cloned to: `/home/diabel/Desktop/myClaude/claude-code/`

**What's in the repo:**
- `plugins/` — 14 example plugins (the plugin API surface)
- `scripts/` — GitHub issue management utilities
- `examples/` — Settings presets (hooks, permissions)
- `README.md`, `CHANGELOG.md`, `LICENSE.md`, `SECURITY.md`

**What's NOT in the repo:**
- No `src/` directory — the core runtime is compiled into a 240MB ELF binary (`/opt/claude-code/bin/claude`)
- No source for native tools: `TeamCreate`, `SendMessage`, `TaskCreate`, `TaskGet`, `TaskUpdate`, `Agent`, etc.
- No source for the message passing protocol between teammates

**Implication:** Native team primitives are opaque tools. You call them, they work, but you can't see inside or replicate them. Your plugin builds ON TOP of them, not instead of them.

---

## Plugin API Surface (from official examples)

### Plugin Structure

```
your-plugin/
├── .claude-plugin/
│   └── plugin.json          # {"name", "version", "description", "author"}
├── commands/                 # Slash commands — markdown files
│   └── your-command.md       # ---frontmatter--- then prompt text
├── agents/                   # Subagent prompts — markdown files
│   └── your-agent.md         # ---name, description, tools, model, color---
├── skills/                   # Auto-triggered on keyword match
│   └── your-skill.md         # ---description, trigger patterns---
├── hooks/
│   └── hooks.json            # Event -> command mappings
├── scripts/                  # Shell/Python/Node scripts called by hooks
├── .mcp.json                 # MCP server configs (optional)
└── README.md
```

### Command Frontmatter Fields

| Field | Type | Purpose |
|-------|------|---------|
| `description` | string | Shown in `/help` |
| `allowed-tools` | string/array | Tool whitelist (e.g., `Read, Bash(git:*)`) |
| `model` | string | `haiku`, `sonnet`, `opus` |
| `argument-hint` | string | Autocomplete hint (e.g., `[file-path]`) |
| `disable-model-invocation` | bool | Prevent programmatic invocation |

### Dynamic Features in Commands

- `$ARGUMENTS` — all args as one string
- `$1`, `$2`, `$3` — positional args
- `@file-path` — file reference (Claude reads it)
- `` !`command` `` — bash execution inline (gathered before prompt runs)
- `${CLAUDE_PLUGIN_ROOT}` — absolute path to plugin directory

### Agent Frontmatter Fields

From `feature-dev/agents/`:
- `name` — display name
- `description` — what the agent does (used for routing)
- `tools` — allowed tool list
- `model` — which model tier
- `color` — terminal color for output

---

## Hook Event API

### Complete Event List (from all official plugins)

| Event | Input Fields | Can Block? | Response Fields |
|-------|-------------|------------|-----------------|
| `PreToolUse` | `tool_name`, `tool_input` | Yes | `permissionDecision: "deny"`, `systemMessage` |
| `PostToolUse` | `tool_name`, `tool_input`, `tool_response` | No | `systemMessage` |
| `Stop` | `transcript_path`, `reason` | Yes | `decision: "block"`, `reason` (new prompt) |
| `UserPromptSubmit` | `user_prompt` | Yes | `systemMessage` |
| `SessionStart` | `session_id`, `cwd` | No | `systemMessage` |

### Hook Response Protocol

All hooks return JSON to stdout:
- `{"systemMessage": "..."}` — inject text into Claude's context
- `{"hookSpecificOutput": {"permissionDecision": "deny"}}` — block PreToolUse
- `{"decision": "block", "reason": "Keep working on X"}` — block Stop (persistence)
- Empty `{}` or `{}` with only systemMessage — allow operation

### Hook Registration (hooks.json)

```json
{
  "hooks": [
    {
      "event": "PreToolUse",
      "command": "python3 ${CLAUDE_PLUGIN_ROOT}/hooks/pretooluse.py",
      "timeout": 5000
    }
  ]
}
```

Fields: `event`, `command`, `timeout` (ms).

---

## Patterns from Official Plugins

### 1. Ralph Wiggum — Persistence Loop

**Files:** 1 hook, 2 commands, 1 script (~200 lines bash)
**Pattern:** `Stop` hook reads transcript, checks if task is done, returns `{"decision": "block", "reason": "continue prompt"}` to keep Claude working.
**State:** `.claude/ralph-loop.local.md` (markdown + YAML frontmatter)
**Key insight:** The Stop hook is the entire persistence mechanism. No polling, no external state machine.

### 2. Feature-Dev — Agent Orchestration (no hooks)

**Files:** 1 command, 3 agents, 0 hooks
**Pattern:** The command prompt IS the orchestrator. It tells Claude to use agents in sequence:
1. `code-explorer` agent (haiku) — discover codebase
2. `code-architect` agent (opus) — design solution
3. `code-reviewer` agent (sonnet) — review result
**Key insight:** You don't need TypeScript to orchestrate agents. A well-written command prompt coordinates them.

### 3. Hookify — Dynamic Rule Engine

**Files:** 4 hooks, Python rule engine, config files
**Pattern:** Reads `.claude/hookify.*.local.md` config files, evaluates rules (field + operator + pattern), returns block/warn actions.
**Key insight:** Most sophisticated example — shows how to build conditional logic in hooks. But it's ~500 lines of Python for something that could be shell scripts for simpler cases.

### 4. Plugin-Dev — Self-Referential Development Guide

**Files:** 6 skills, reference docs, templates
**Pattern:** Skills that teach Claude how to build plugins. Meta-plugin.
**Key insight:** Skills are just markdown with trigger patterns in the description field. Claude matches keywords → loads the skill as context.

---

## Ideas for Your Plugin (ZeroKit)

### What to Bring (validated by official patterns)

1. **Persistent worker dispatch** — `push-task.sh` + `inotifywait` signal wait. This is your core innovation. Official plugins don't have this.

2. **Model routing via agent frontmatter** — Each agent specifies `model: haiku|sonnet|opus`. The command prompt decides which agent to call based on task intent. No runtime router needed.

3. **Stop hook for persistence** — Copy ralph-wiggum's pattern. ~50 lines of bash. Don't over-engineer.

4. **3-5 agents as markdown** — `explorer.md` (haiku), `architect.md` (opus), `reviewer.md` (sonnet), `worker-dispatch.md` (haiku). Each is a markdown file with frontmatter.

5. **2-3 skills for auto-triggering** — persistent-worker management, adversarial review, planning. Keyword-matched.

6. **Conventions injection** — `push-task.sh` reads `templates/CONVENTIONS.md` and prepends it to every worker task. Simple file cat, no MCP needed.

### What NOT to Bring

1. **MCP servers** — Unless you need custom tools beyond Read/Write/Bash/Agent. Start without them.
2. **TypeScript build step** — Shell scripts + markdown. No compilation.
3. **Foreman tier** — Command prompts handle orchestration. Haiku agents handle mechanical work.
4. **Polling loops** — `inotifywait` replaces all of it.
5. **State management framework** — A JSON file or markdown with frontmatter is enough (see ralph-wiggum).
6. **11 hook events** — Start with 2: `Stop` (persistence) and `PostToolUse` (optional logging).

### Minimal Viable Plugin (Phase 1)

```
zerokit/
├── .claude-plugin/plugin.json
├── commands/
│   ├── dispatch.md              # /dispatch <task> — send to persistent worker
│   └── worker.md                # /worker start|stop|status
├── agents/
│   ├── explorer.md              # Codebase discovery (haiku)
│   ├── architect.md             # Design decisions (opus)
│   └── reviewer.md              # Code review (sonnet)
├── hooks/
│   ├── hooks.json               # Stop hook only
│   └── stop-hook.sh             # Persistence check
├── scripts/
│   ├── push-task.sh             # Dispatch + inotifywait wait
│   └── worker.sh                # Start/manage persistent codex
├── templates/
│   └── CONVENTIONS.md           # Auto-injected worker context
└── README.md
```

**Total: ~12 files, ~500 lines.** Compare to OMC's 300+ files.

### Growth Path (Phase 2+)

- Add `PreToolUse` hook for guard rails (block dangerous operations)
- Add MCP server for custom state management tools
- Add more agents (debugger, test-engineer, security-reviewer)
- Add skills for auto-triggering workflows
- Add `SessionStart` hook for context loading

---

## Cross-Communication (What We Learned)

**Native teammates** (via `TeamCreate`/`SendMessage`):
- Cross-communicate through Claude Code's internal message passing (opaque, compiled)
- Each teammate is a subagent with its own conversation context
- `SendMessage` delivers messages between teammates
- `TaskCreate`/`TaskList`/`TaskUpdate` provide shared task coordination

**External workers** (Codex, Gemini via tmux):
- Cannot use `SendMessage` — they're separate CLI processes
- OMC bridges this gap with JSONL inbox/outbox files at `~/.claude/teams/{name}/inbox/{worker}.jsonl`
- Your plugin bridges it with `push-task.sh` + `inotifywait` signal files

**Your plugin's approach:**
- Use native `TeamCreate`/`SendMessage` for Claude-to-Claude coordination (free, built-in)
- Use `push-task.sh` + file signals for Claude-to-Codex coordination (your innovation)
- No need to replicate the message passing protocol — it's already there for native agents
