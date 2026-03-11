# Claude Code Plugin Quick Reference

Essential patterns and code snippets from official Anthropic plugins.

---

## 1. Plugin Manifest (ALWAYS REQUIRED)

File: `.claude-plugin/plugin.json`

```json
{
  "name": "plugin-name",
  "version": "1.0.0",
  "description": "What your plugin does",
  "author": {
    "name": "Author Name",
    "email": "email@anthropic.com"
  }
}
```

**Minimal viable plugin**: Just this file in `.claude-plugin/` directory.

---

## 2. Command Frontmatter

File: `commands/your-command.md`

```markdown
---
description: "Shown in /help output"
argument-hint: "[optional description]"
allowed-tools: ["Read", "Write", "Bash"]
model: "haiku|sonnet|opus"
disable-model-invocation: false
hide-from-slash-command-tool: false
---

# Your Command Title

Instructions for Claude (not user).
This text is the prompt Claude sees.

Can include:
- $ARGUMENTS (all args as string)
- $1, $2, $3 (positional args)
- !`bash command` (execute and capture)
- @file-path (file reference)
- ${CLAUDE_PLUGIN_ROOT} (plugin directory)
```

**Common Tools**:
- `Read` - Read files
- `Write` - Write files
- `Bash` - Execute shell
- `Bash(git:*)` - Whitelist specific commands
- `TodoWrite` - Track tasks
- `Grep` - Search
- `Glob` - Find files

---

## 3. Agent Definition

File: `agents/your-agent.md`

```yaml
---
name: agent-name
description: "What this agent does with specific examples of when to use it"
tools: [Read, Write, Bash, Grep, Glob, TodoWrite]
model: haiku
color: yellow
---

You are an expert [field].

Your responsibilities:
1. First task
2. Second task
3. Third task

## Output Format

Provide clear, actionable output including:
- Specific findings
- File paths with line numbers
- Recommendations
```

**Model Tiers**:
- `haiku` - Fast, good for mechanical tasks
- `sonnet` - Balanced (default for most agents)
- `opus` - Most capable, use for hard decisions

**Colors**: yellow, green, blue, red, magenta, cyan

---

## 4. Hook Registration

File: `hooks/hooks.json`

```json
{
  "description": "What your hooks do",
  "hooks": {
    "Stop": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "${CLAUDE_PLUGIN_ROOT}/hooks/stop-hook.sh"
          }
        ]
      }
    ]
  }
}
```

**Hook Events**:
- `Stop` - Claude tries to exit
- `UserPromptSubmit` - User submits prompt
- `PreToolUse` - Before tool execution
- `PostToolUse` - After tool execution
- `SessionStart` - Session begins
- `SessionEnd` - Session ends

---

## 5. Hook Script (Bash)

File: `hooks/stop-hook.sh`

```bash
#!/bin/bash
set -euo pipefail

# Read input from stdin
HOOK_INPUT=$(cat)

# Extract field (example: transcript_path)
TRANSCRIPT=$(echo "$HOOK_INPUT" | jq -r '.transcript_path')

# Your logic here
if [ -f "$TRANSCRIPT" ]; then
  # Process file
  LAST_MSG=$(tail -1 "$TRANSCRIPT")
else
  # Error handling
  echo "Error: transcript not found" >&2
  exit 1
fi

# Return JSON response to Claude Code
# Block stop event:
jq -n '{
  "decision": "block",
  "reason": "Prompt to re-feed",
  "systemMessage": "Status message"
}'

# Or allow with message:
jq -n '{
  "systemMessage": "Information for Claude"
}'

# Or block tool use:
jq -n '{
  "hookSpecificOutput": {
    "permissionDecision": "deny"
  },
  "systemMessage": "Reason for denial"
}'

exit 0
```

---

## 6. State Persistence Pattern

File: `.claude/plugin-name.local.md`

```markdown
---
iteration: 1
max_iterations: 10
status: "active"
data_field: "value"
---

Arbitrary markdown content.

Can store:
- Prompts to re-feed
- Context from previous runs
- Configuration
- Status information
```

**Reading YAML frontmatter in bash**:
```bash
FRONTMATTER=$(sed -n '/^---$/,/^---$/{ /^---$/d; p; }' ".claude/file.local.md")
ITERATION=$(echo "$FRONTMATTER" | grep '^iteration:' | sed 's/iteration: *//')
```

**Writing YAML frontmatter**:
```bash
TEMP_FILE=".claude/file.local.md.tmp.$$"
sed "s/^iteration: .*/iteration: $NEW_VALUE/" ".claude/file.local.md" > "$TEMP_FILE"
mv "$TEMP_FILE" ".claude/file.local.md"
```

---

## 7. Skill (Progressive Disclosure)

Directory: `skills/skill-name/`

```
skills/skill-name/
├── SKILL.md              (core content)
├── references/
│   ├── detailed-1.md     (deep dive)
│   └── detailed-2.md
├── examples/
│   ├── example-1.code
│   └── example-2.code
└── scripts/
    ├── validate.sh
    └── test.sh
```

File: `SKILL.md`

```markdown
---
description: "What this skill teaches. Trigger phrase examples: create hook, add validation, improve code"
---

# Skill Title

[~1,500-2,000 words of core content in imperative form]

## When to Use This Skill

You should load this skill when the user asks about:
- Creating hooks
- Validating operations
- etc.

## Essential Concepts

[Core API reference, best practices, patterns]

## See Also

- references/detailed-guide.md - Deep dive
- examples/ - Working code
- scripts/ - Utilities
```

---

## 8. Auto-Discovery

Claude Code automatically discovers:

```
commands/*.md          → /command-name (from filename)
agents/*.md            → Agent names (from 'name:' field)
skills/dir/SKILL.md    → Loadable skills (from 'dir' name)
hooks/hooks.json       → Hook handlers (via event keys)
.mcp.json              → MCP servers
```

**No registration needed** - naming conventions drive discovery.

---

## 9. Special Variables in Commands

In `commands/*.md`:

```markdown
$ARGUMENTS       → All arguments as one string
$1, $2, $3      → Positional arguments
!`bash code`    → Execute bash (captured before prompt)
@file-path      → File reference (Claude reads automatically)
${CLAUDE_PLUGIN_ROOT}  → Plugin directory path
${USER}         → Environment variables
```

Example:
```markdown
Execute setup: !`"${CLAUDE_PLUGIN_ROOT}/scripts/setup.sh" $1`

Then proceed with: @.claude/config.local.md
```

---

## 10. Common Patterns

### Pattern 1: Persistence Loop (Ralph-Wiggum)

```
User triggers command
    ↓
Setup script creates state file
    ↓
Claude works
    ↓
User tries to exit
    ↓
Stop hook intercepts
    ↓
Hook checks completion condition
    ↓
If not complete: block exit + re-feed prompt
If complete: allow exit
    ↓
Repeat until completion
```

### Pattern 2: Agent Orchestration (Feature-Dev)

```
Command launches 2-3 agents in parallel
    ↓
Agents analyze and return findings
    ↓
Command reads identified files
    ↓
Command asks clarifying questions
    ↓
Command launches architect agents
    ↓
Compare approaches, select best
    ↓
Implement with user approval
    ↓
Launch reviewer agents in parallel
    ↓
Address findings
    ↓
Complete
```

### Pattern 3: Progressive Disclosure (Plugin-Dev)

```
Skill metadata (always loaded)
    ↓
SKILL.md (loaded when triggered, ~1,500-2,000 words)
    ↓
references/ (detailed guides, on-demand)
    ↓
examples/ (working code, copy-paste ready)
    ↓
scripts/ (utilities, production-ready)
```

---

## 11. Error Handling in Bash

```bash
#!/bin/bash
set -euo pipefail  # Exit on error, undefined vars, pipe failures

# Trap cleanup
trap cleanup EXIT

cleanup() {
  rm -f "$TEMP_FILE"
  # Other cleanup
}

# Validate inputs
if [[ ! "$ITERATION" =~ ^[0-9]+$ ]]; then
  echo "Error: iteration must be numeric" >&2
  exit 1
fi

# Safe JSON parsing
if ! DATA=$(jq -r '.field' "$JSON_FILE" 2>/dev/null); then
  echo "Error: invalid JSON in $JSON_FILE" >&2
  exit 1
fi

# Check exit codes
if ! some_command; then
  echo "Error: command failed" >&2
  exit 1
fi

# Quote variables
mv "$TEMP_FILE" "$FINAL_FILE"  # Good
# mv $TEMP_FILE $FINAL_FILE    # Bad - word splitting
```

---

## 12. Testing Commands

```bash
# Test locally
cc --plugin-dir /path/to/plugin

# Test specific command
/plugin-name:command-name arg1 arg2

# Debug with verbose output
claude --debug

# Check plugin is discoverable
/help | grep plugin-name
```

---

## 13. Minimal Plugin (5 minutes to working plugin)

```bash
mkdir my-plugin
cd my-plugin

# 1. Create manifest
mkdir -p .claude-plugin
cat > .claude-plugin/plugin.json << 'EOF'
{
  "name": "my-plugin",
  "version": "0.1.0",
  "description": "My plugin",
  "author": {"name": "Me", "email": "me@example.com"}
}
EOF

# 2. Create command
mkdir -p commands
cat > commands/hello.md << 'EOF'
---
description: "Say hello"
---
Say hello to the user.
EOF

# 3. Test
cc --plugin-dir .
# Type: /hello
```

---

## 14. Checklist: Before Publishing

- [ ] plugin.json is valid JSON (test with jq)
- [ ] All .md files have proper YAML frontmatter
- [ ] All file paths use ${CLAUDE_PLUGIN_ROOT}
- [ ] All bash scripts have `set -euo pipefail`
- [ ] All hook scripts output valid JSON (test with jq)
- [ ] README.md is complete and clear
- [ ] .gitignore includes `.claude/*.local.md`
- [ ] No hardcoded paths (use ${CLAUDE_PLUGIN_ROOT})
- [ ] No credentials in code (use env vars)
- [ ] Plugin tested locally with `cc --plugin-dir .`
- [ ] Commands appear in `/help`
- [ ] Agents are invocable by name
- [ ] Skills load with proper trigger phrases
- [ ] Hooks execute without errors

---

## 15. File Structure Checklist

Required:
- [ ] `.claude-plugin/plugin.json`

Commonly used:
- [ ] `commands/` directory with .md files
- [ ] `agents/` directory with .md files (if using agents)
- [ ] `hooks/hooks.json` (if using hooks)
- [ ] `hooks/*.sh` (hook implementations)
- [ ] `scripts/` directory (utility scripts)
- [ ] `skills/*/SKILL.md` (if teaching concepts)
- [ ] `.mcp.json` (if integrating external services)

Documentation:
- [ ] `README.md` (required for clarity)
- [ ] `LICENSE` (optional but recommended)
- [ ] `.gitignore` (recommended)

State:
- [ ] `.claude/plugin-name.local.md` (for persistence)

---

## Quick Links

- Official Plugins: github.com/anthropics/claude-code/tree/main/plugins/
- Ralph-Wiggum: Persistence loop pattern
- Feature-Dev: Agent orchestration pattern
- Plugin-Dev: Progressive disclosure + toolkit pattern

---

## Common Mistakes to Avoid

❌ Hardcoded file paths → Use `${CLAUDE_PLUGIN_ROOT}`
❌ No error handling → Use `set -euo pipefail`
❌ Unquoted variables → Use `"$VAR"` always
❌ Complex TypeScript → Use bash scripts + markdown
❌ Multiple agents sequentially → Launch in parallel
❌ Large SKILL.md files → Use progressive disclosure
❌ No state management → Use `.claude/plugin-name.local.md`
❌ Missing tool whitelisting → Explicitly list allowed tools
❌ No testing → Test locally before publishing
❌ Unclear descriptions → Be specific with trigger phrases

---

Last updated: Based on official Anthropic Claude Code plugins
