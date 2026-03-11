# Claude Code Plugin Examples Reference

This document provides comprehensive analysis of three official Claude Code plugins that serve as templates for building the new ClaudEquip plugin.

---

## TABLE OF CONTENTS

1. Ralph Wiggum Plugin - Persistence Loop Pattern
2. Feature-Dev Plugin - Agent Orchestration Pattern
3. Plugin-Dev Plugin - Plugin Development Toolkit
4. Key Patterns & Best Practices

---

# 1. RALPH WIGGUM PLUGIN — Persistence Loop Pattern

Purpose: Demonstrates continuous self-referential AI loops for interactive iterative development.

## Directory Structure

```
ralph-wiggum/
├── .claude-plugin/
│   └── plugin.json
├── commands/
│   ├── cancel-ralph.md
│   ├── help.md
│   └── ralph-loop.md
├── hooks/
│   ├── hooks.json
│   └── stop-hook.sh
├── scripts/
│   └── setup-ralph-loop.sh
└── README.md
```

## Plugin Manifest

```json
{
  "name": "ralph-wiggum",
  "version": "1.0.0",
  "description": "Implementation of the Ralph Wiggum technique - continuous self-referential AI loops for interactive iterative development",
  "author": {
    "name": "Daisy Hollman",
    "email": "daisy@anthropic.com"
  }
}
```

## Main Command: ralph-loop.md

```markdown
---
description: "Start Ralph Wiggum loop in current session"
argument-hint: "PROMPT [--max-iterations N] [--completion-promise TEXT]"
allowed-tools: ["Bash(${CLAUDE_PLUGIN_ROOT}/scripts/setup-ralph-loop.sh:*)"]
hide-from-slash-command-tool: "true"
---

# Ralph Loop Command

Execute the setup script to initialize the Ralph loop:

!`"${CLAUDE_PLUGIN_ROOT}/scripts/setup-ralph-loop.sh" $ARGUMENTS`

Please work on the task. When you try to exit, the Ralph loop will feed the SAME PROMPT back to you for the next iteration.

CRITICAL RULE: If a completion promise is set, you may ONLY output it when completely TRUE.
```

## Frontmatter Fields

- description: Shown in /help
- argument-hint: User autocomplete hint
- allowed-tools: Tool whitelist
- hide-from-slash-command-tool: Hide from autocomplete

## Hook Configuration: hooks.json

```json
{
  "description": "Ralph Wiggum plugin stop hook for self-referential loops",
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

## Stop Hook Logic (175 lines)

The hook intercepts Stop events and:

1. Checks for active loop via .claude/ralph-loop.local.md
2. Parses YAML frontmatter for iteration count
3. Reads transcript from hook input (jq parsing)
4. Checks completion promise match
5. Increments iteration counter
6. Extracts prompt from markdown body
7. Returns JSON to block stop and re-feed prompt

State file format (.claude/ralph-loop.local.md):
```markdown
---
iteration: 1
max_iterations: 10
completion_promise: "All tests passing"
---

[Prompt text here...]
```

Hook response to block stop:
```json
{
  "decision": "block",
  "reason": "continuation prompt",
  "systemMessage": "🔄 Ralph iteration N"
}
```

---

# 2. FEATURE-DEV PLUGIN — Agent Orchestration Pattern

Purpose: 3-agent orchestration for feature development (explorer, architect, reviewer)

## Directory Structure

```
feature-dev/
├── .claude-plugin/
│   └── plugin.json
├── commands/
│   └── feature-dev.md
└── agents/
    ├── code-explorer.md
    ├── code-architect.md
    └── code-reviewer.md
```

## Plugin Manifest

```json
{
  "name": "feature-dev",
  "version": "1.0.0",
  "description": "Comprehensive feature development workflow with specialized agents",
  "author": {
    "name": "Sid Bidasaria",
    "email": "sbidasaria@anthropic.com"
  }
}
```

## Main Command: feature-dev.md (450 lines)

7-phase workflow:

1. Discovery - Understand requirements
2. Codebase Exploration - Launch explorer agents in parallel
3. Clarifying Questions - Ask user before design
4. Architecture Design - Launch architect agents in parallel
5. Implementation - Build with user approval
6. Quality Review - Launch reviewer agents in parallel
7. Summary - Document what was accomplished

The command is pure prompt text - no scripts or complexity.

## Agent Definitions

### Code-Explorer Agent

```yaml
---
name: code-explorer
description: Deeply analyzes existing codebase features by tracing execution paths, mapping architecture layers, understanding patterns
tools: Glob, Grep, LS, Read, NotebookRead, WebFetch, TodoWrite, WebSearch, KillShell, BashOutput
model: sonnet
color: yellow
---

You are an expert code analyst specializing in tracing feature implementations.

## Analysis Approach
1. Feature Discovery - Find entry points and core files
2. Code Flow Tracing - Follow call chains
3. Architecture Analysis - Map abstraction layers
4. Output - Include file lists for reading
```

### Code-Architect Agent

```yaml
---
name: code-architect
description: Designs feature architectures by analyzing patterns and providing implementation blueprints
tools: Glob, Grep, LS, Read, NotebookRead, WebFetch, TodoWrite, WebSearch, KillShell, BashOutput
model: sonnet
color: green
---

You are a senior architect delivering actionable blueprints.

## Output
- Patterns found with file:line references
- Architecture decision with rationale
- Component design details
- Complete file modification map
- Build sequence checklist
```

### Code-Reviewer Agent

- Focus on simplicity, DRY, bugs, conventions
- Provide highest-severity findings
- Ask user before fixing

## Key Patterns

- No hooks needed
- Pure command-based orchestration
- Parallel agent dispatch (Phase 2, 4, 6)
- Agents return file lists for focused analysis
- Model tiering: all sonnet in this example

## Agent Frontmatter Reference

| Field | Type | Purpose |
|-------|------|---------|
| name | string | Display name |
| description | string | What agent does |
| tools | array | Allowed tools |
| model | string | haiku/sonnet/opus |
| color | string | Terminal color |

---

# 3. PLUGIN-DEV PLUGIN — Plugin Development Toolkit

Purpose: Meta-plugin teaching plugin creation (8-phase workflow command + 7 skills)

## Directory Structure

```
plugin-dev/
├── .claude-plugin/
│   └── plugin.json
├── commands/
│   └── create-plugin.md
├── agents/
│   ├── agent-creator.md
│   ├── plugin-validator.md
│   └── skill-reviewer.md
└── skills/
    ├── hook-development/
    ├── mcp-integration/
    ├── plugin-structure/
    ├── plugin-settings/
    ├── command-development/
    ├── agent-development/
    └── skill-development/
```

## Main Command: create-plugin.md (8 Phases)

Phase 1: Discovery - Plugin purpose
Phase 2: Component Planning - Load plugin-structure skill
Phase 3: Detailed Design - Clarifying questions
Phase 4: Structure Creation - mkdir, write plugin.json
Phase 5: Component Implementation - Create skills, commands, agents, hooks
Phase 6: Validation - Run validator agent
Phase 7: Testing - Verification checklist
Phase 8: Documentation - README and next steps

Key patterns:
- Load relevant skills before implementing components
- Use agent-creator for AI-assisted agent generation
- Provide comprehensive checklists
- Progressive disclosure in skills

## Skill Structure Pattern

Example: hook-development skill

```
skills/hook-development/
├── SKILL.md (1,500-2,000 words core content)
├── references/
│   ├── patterns.md
│   ├── migration.md
│   └── advanced-techniques.md
├── examples/
│   ├── validate-write.sh
│   ├── validate-bash.sh
│   └── load-context.sh
└── scripts/
    ├── validate-hook-schema.sh
    ├── test-hook.sh
    └── hook-linter.sh
```

### Progressive Disclosure

Level 1: Metadata (always loaded)
- name, description, trigger phrases
- Quick context

Level 2: SKILL.md (loaded when triggered)
- 1,500-2,000 word core content
- Essential API reference
- Imperative form

Level 3: Resources (referenced, not preloaded)
- Detailed reference docs
- Working examples
- Utility scripts

## 7 Skills Overview

1. Hook Development - All hook events, response formats, security
2. MCP Integration - Server configs, authentication patterns
3. Plugin Structure - Directory layout, component auto-discovery
4. Plugin Settings - .local.md files, YAML frontmatter, parsing
5. Command Development - Frontmatter fields, arguments, bash execution
6. Agent Development - Agent structure, triggering, system prompts
7. Skill Development - Progressive disclosure, trigger phrases, writing style

---

# 4. KEY PATTERNS & BEST PRACTICES

## Command Frontmatter Reference

```yaml
---
description: String shown in /help
argument-hint: "Syntax hint"
allowed-tools: ["Tool1", "Tool2(namespace:*)"]
model: haiku|sonnet|opus
disable-model-invocation: true/false
hide-from-slash-command-tool: true/false
---
```

Tool whitelist examples:
- Bash - Full execution
- Bash(git:*) - Specific commands only
- Read, Write, TodoWrite
- Skill, Task, AskUserQuestion

## Hook Response Formats

Block Stop event (Ralph pattern):
```json
{
  "decision": "block",
  "reason": "Prompt to continue",
  "systemMessage": "Status message"
}
```

Inject system message:
```json
{
  "systemMessage": "Context text"
}
```

Block tool use:
```json
{
  "hookSpecificOutput": {
    "permissionDecision": "deny"
  },
  "systemMessage": "Reason"
}
```

Allow (empty):
```json
{}
```

## File Path Portability

Always use ${CLAUDE_PLUGIN_ROOT} for absolute paths:

Good: "${CLAUDE_PLUGIN_ROOT}/hooks/stop-hook.sh"
Bad: "/home/user/.claude-plugin/plugins/my-plugin/hooks/stop-hook.sh"

## State Management Pattern (YAML + Markdown)

File: .claude/plugin-name.local.md

```markdown
---
iteration: 1
max_iterations: 10
flag1: value1
---

Arbitrary markdown content.
Can store prompt or context.
```

Reading in bash:
```bash
FRONTMATTER=$(sed -n '/^---$/,/^---$/{ /^---$/d; p; }' ".claude/file.local.md")
ITERATION=$(echo "$FRONTMATTER" | grep '^iteration:' | sed 's/iteration: *//')
```

Writing in bash:
```bash
sed "s/^iteration: .*/iteration: $NEW_VALUE/" ".claude/file.local.md" > .tmp
mv .tmp ".claude/file.local.md"
```

## Plugin Directory Organization

Standard pattern:
```
plugin-name/
├── .claude-plugin/
│   ├── plugin.json (REQUIRED)
│   └── marketplace.json
├── commands/
├── agents/
├── skills/
├── hooks/
├── scripts/
├── .mcp.json (if needed)
└── README.md
```

Auto-discovery:
- .md files in commands/ → /name commands
- .md files in agents/ → Agent names
- hooks.json entries → Hook handlers
- Subdirs in skills/ with SKILL.md → Loadable skills
- .mcp.json → MCP servers

No registration needed - conventions drive discovery.

## Security Best Practices

In hooks:
- Validate all inputs from HOOK_INPUT
- Use jq safely with exit code checks
- No eval() or dynamic code execution
- Sanitize file paths

In commands/scripts:
- set -euo pipefail
- Quote all variables: "$VAR"
- Use trap for cleanup
- Validate arguments

Environment variables:
- Never hardcode credentials
- Pass via environment
- Document required vars in README

## Agent Triggering

Descriptions should include specific scenarios:
- "when you need to analyze code for performance"
- "to review architecture decisions"
- "for identifying bugs"

Include <example> blocks in system prompt showing when to trigger.

## Testing Hooks

```bash
# Validate schema
./validate-hook-schema.sh hooks/hooks.json

# Test with sample input
./test-hook.sh my-hook.sh '{"transcript_path": "/tmp/test.jsonl"}'

# Lint for best practices
./hook-linter.sh my-hook.sh
```

---

## Quick Start: Create Plugin Structure

```bash
mkdir my-plugin && cd my-plugin

mkdir -p .claude-plugin
cat > .claude-plugin/plugin.json << 'EOF'
{
  "name": "my-plugin",
  "version": "0.1.0",
  "description": "Description",
  "author": {"name": "Name", "email": "email@example.com"}
}
EOF

mkdir -p commands agents hooks scripts

# Create command
cat > commands/hello.md << 'EOF'
---
description: "Say hello"
---
Say hello to the user.
EOF

# Create agent
cat > agents/helper.md << 'EOF'
---
name: helper
description: "Helps with tasks"
model: haiku
---
You are helpful.
EOF

# Test
cc --plugin-dir .
```

---

## Summary: Plugin Patterns

Pattern | Plugin | Use Case | Key File
---|---|---|---
Persistence Loop | Ralph Wiggum | Iterative refinement | hooks/stop-hook.sh
Agent Orchestration | Feature-Dev | Complex workflows | commands/feature-dev.md
Meta-toolkit | Plugin-Dev | Guidance/teaching | skills/**/SKILL.md
Command-Driven | Most | Simple commands | commands/*.md
Hook-Driven | Advanced | Event automation | hooks/hooks.json

---

## Checklist for ClaudEquip

- [ ] .claude-plugin/plugin.json (manifest)
- [ ] commands/ directory with core command(s)
- [ ] agents/ if multi-agent orchestration needed
- [ ] hooks/hooks.json if persistence/events needed
- [ ] hooks/*.sh for hook handlers
- [ ] scripts/ for utility scripts
- [ ] README.md with documentation
- [ ] State file pattern (.claude/claudequip.local.md)
- [ ] Usage examples

---

Generated from: github.com/anthropics/claude-code/tree/main/plugins/
