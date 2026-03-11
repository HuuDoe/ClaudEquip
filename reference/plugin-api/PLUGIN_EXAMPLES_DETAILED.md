# Official Claude Code Plugin Examples — Complete Breakdown

Comprehensive reference for three official Anthropic Claude Code plugins with full code examples.

---

# RALPH-WIGGUM: PERSISTENCE LOOP PATTERN

## What It Does

Implements self-referential AI loops: Claude runs with the same prompt repeatedly, automatically continuing until task completion. When Claude tries to exit, a Stop hook intercepts the exit and feeds the prompt back.

## Files Provided by Anthropics

### 1. plugin.json

```json
{
  "name": "ralph-wiggum",
  "version": "1.0.0",
  "description": "Implementation of the Ralph Wiggum technique - continuous self-referential AI loops for interactive iterative development. Run Claude in a while-true loop with the same prompt until task completion.",
  "author": {
    "name": "Daisy Hollman",
    "email": "daisy@anthropic.com"
  }
}
```

### 2. commands/ralph-loop.md (Main Command)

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

Please work on the task. When you try to exit, the Ralph loop will feed the SAME PROMPT back to you for the next iteration. You'll see your previous work in files and git history, allowing you to iterate and improve.

CRITICAL RULE: If a completion promise is set, you may ONLY output it when the statement is completely and unequivocally TRUE. Do not output false promises to escape the loop, even if you think you're stuck or should exit for other reasons. The loop is designed to continue until genuine completion.
```

### 3. hooks/hooks.json (Hook Registration)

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

### 4. hooks/stop-hook.sh (The Core Logic - 175 lines)

This is THE key file for understanding persistence in Claude Code plugins. Here are the essential parts:

```bash
#!/bin/bash

# Ralph Wiggum Stop Hook
# Prevents session exit when a ralph-loop is active
# Feeds Claude's output back as input to continue the loop

set -euo pipefail

# Read hook input from stdin (advanced stop hook API)
HOOK_INPUT=$(cat)

# Check if ralph-loop is active
RALPH_STATE_FILE=".claude/ralph-loop.local.md"

if [[ ! -f "$RALPH_STATE_FILE" ]]; then
  # No active loop - allow exit
  exit 0
fi

# Parse markdown frontmatter (YAML between ---) and extract values
FRONTMATTER=$(sed -n '/^---$/,/^---$/{ /^---$/d; p; }' "$RALPH_STATE_FILE")
ITERATION=$(echo "$FRONTMATTER" | grep '^iteration:' | sed 's/iteration: *//')
MAX_ITERATIONS=$(echo "$FRONTMATTER" | grep '^max_iterations:' | sed 's/max_iterations: *//')
# Extract completion_promise and strip surrounding quotes if present
COMPLETION_PROMISE=$(echo "$FRONTMATTER" | grep '^completion_promise:' | sed 's/completion_promise: *//' | sed 's/^"\(.*\)"$/\1/')

# Validate numeric fields before arithmetic operations
if [[ ! "$ITERATION" =~ ^[0-9]+$ ]]; then
  echo "⚠️  Ralph loop: State file corrupted" >&2
  echo "   File: $RALPH_STATE_FILE" >&2
  echo "   Problem: 'iteration' field is not a valid number (got: '$ITERATION')" >&2
  rm "$RALPH_STATE_FILE"
  exit 0
fi

if [[ ! "$MAX_ITERATIONS" =~ ^[0-9]+$ ]]; then
  echo "⚠️  Ralph loop: State file corrupted" >&2
  echo "   File: $RALPH_STATE_FILE" >&2
  echo "   Problem: 'max_iterations' field is not a valid number (got: '$MAX_ITERATIONS')" >&2
  rm "$RALPH_STATE_FILE"
  exit 0
fi

# Check if max iterations reached
if [[ $MAX_ITERATIONS -gt 0 ]] && [[ $ITERATION -ge $MAX_ITERATIONS ]]; then
  echo "🛑 Ralph loop: Max iterations ($MAX_ITERATIONS) reached."
  rm "$RALPH_STATE_FILE"
  exit 0
fi

# Get transcript path from hook input
TRANSCRIPT_PATH=$(echo "$HOOK_INPUT" | jq -r '.transcript_path')

if [[ ! -f "$TRANSCRIPT_PATH" ]]; then
  echo "⚠️  Ralph loop: Transcript file not found" >&2
  rm "$RALPH_STATE_FILE"
  exit 0
fi

# Read last assistant message from transcript (JSONL format)
LAST_LINE=$(grep '"role":"assistant"' "$TRANSCRIPT_PATH" | tail -1)

# Parse JSON with error handling
LAST_OUTPUT=$(echo "$LAST_LINE" | jq -r '
  .message.content |
  map(select(.type == "text")) |
  map(.text) |
  join("\n")
' 2>&1)

if [[ $? -ne 0 ]]; then
  echo "⚠️  Ralph loop: Failed to parse assistant message JSON" >&2
  rm "$RALPH_STATE_FILE"
  exit 0
fi

# Check for completion promise (only if set)
if [[ "$COMPLETION_PROMISE" != "null" ]] && [[ -n "$COMPLETION_PROMISE" ]]; then
  # Extract text from <promise> tags
  PROMISE_TEXT=$(echo "$LAST_OUTPUT" | perl -0777 -pe 's/.*?<promise>(.*?)<\/promise>.*/$1/s; s/^\s+|\s+$//g; s/\s+/ /g' 2>/dev/null || echo "")

  # Use = for literal string comparison
  if [[ -n "$PROMISE_TEXT" ]] && [[ "$PROMISE_TEXT" = "$COMPLETION_PROMISE" ]]; then
    echo "✅ Ralph loop: Detected <promise>$COMPLETION_PROMISE</promise>"
    rm "$RALPH_STATE_FILE"
    exit 0
  fi
fi

# Not complete - continue loop with SAME PROMPT
NEXT_ITERATION=$((ITERATION + 1))

# Extract prompt (everything after the closing ---)
PROMPT_TEXT=$(awk '/^---$/{i++; next} i>=2' "$RALPH_STATE_FILE")

if [[ -z "$PROMPT_TEXT" ]]; then
  echo "⚠️  Ralph loop: State file corrupted or incomplete" >&2
  rm "$RALPH_STATE_FILE"
  exit 0
fi

# Update iteration in frontmatter (atomic file operation)
TEMP_FILE="${RALPH_STATE_FILE}.tmp.$$"
sed "s/^iteration: .*/iteration: $NEXT_ITERATION/" "$RALPH_STATE_FILE" > "$TEMP_FILE"
mv "$TEMP_FILE" "$RALPH_STATE_FILE"

# Build system message with iteration count
if [[ "$COMPLETION_PROMISE" != "null" ]] && [[ -n "$COMPLETION_PROMISE" ]]; then
  SYSTEM_MSG="🔄 Ralph iteration $NEXT_ITERATION | To stop: output <promise>$COMPLETION_PROMISE</promise> (ONLY when statement is TRUE)"
else
  SYSTEM_MSG="🔄 Ralph iteration $NEXT_ITERATION | No completion promise set - loop runs infinitely"
fi

# Output JSON to block the stop and feed prompt back
jq -n \
  --arg prompt "$PROMPT_TEXT" \
  --arg msg "$SYSTEM_MSG" \
  '{
    "decision": "block",
    "reason": $prompt,
    "systemMessage": $msg
  }'

exit 0
```

### How It Works (Step by Step)

1. **Loop Trigger**: `/ralph-loop "Your task prompt" --completion-promise "Task complete"`

2. **State File Created**: `.claude/ralph-loop.local.md`
   ```markdown
   ---
   iteration: 1
   max_iterations: 100
   completion_promise: "Task complete"
   ---
   
   Your task prompt
   ```

3. **Claude Works**: Executes with prompt, sees previous work in git/files

4. **User Tries to Exit**: Claude Code fires Stop hook

5. **stop-hook.sh Executes**:
   - Reads state file
   - Extracts iteration count
   - Checks transcript for "<promise>Task complete</promise>"
   - If found: returns exit-allow
   - If not found: increments iteration, returns JSON blocking exit

6. **JSON Response Blocks Exit**:
   ```json
   {
     "decision": "block",
     "reason": "Your task prompt",
     "systemMessage": "🔄 Ralph iteration 2 | To stop: output <promise>Task complete</promise>"
   }
   ```

7. **Claude Runs Again**: Same prompt, can see previous work, continue refining

8. **Repeat**: Until completion_promise detected or max_iterations reached

### Key Learning Points

- **State via YAML + Markdown**: `.claude/plugin-name.local.md` pattern
- **Hook Response Format**: `{decision, reason, systemMessage}` JSON
- **Persistence Mechanism**: Stop hook intercepts and re-feeds prompt
- **Prompt Extraction**: Everything after closing `---` in state file
- **Safe Parsing**: Uses jq, sed, grep with error handling
- **Atomic Updates**: Uses temp files for safe writes
- **Completion Signaling**: XML tags (`<promise>`) for exit conditions

---

# FEATURE-DEV: AGENT ORCHESTRATION PATTERN

## What It Does

Guides feature development through 7 phases using 3 specialized agents (explorer, architect, reviewer). All coordination happens through a single command prompt - NO scripts or TypeScript.

## Files Provided

### 1. plugin.json

```json
{
  "name": "feature-dev",
  "version": "1.0.0",
  "description": "Comprehensive feature development workflow with specialized agents for codebase exploration, architecture design, and quality review",
  "author": {
    "name": "Sid Bidasaria",
    "email": "sbidasaria@anthropic.com"
  }
}
```

### 2. commands/feature-dev.md (Main Command - 450 lines)

```markdown
---
description: Guided feature development with codebase understanding and architecture focus
argument-hint: Optional feature description
---

# Feature Development

You are helping a developer implement a new feature. Follow a systematic approach: understand the codebase deeply, identify and ask about all underspecified details, design elegant architectures, then implement.

## Core Principles

- **Ask clarifying questions**: Identify all ambiguities, edge cases, and underspecified behaviors. Ask specific, concrete questions rather than making assumptions. Wait for user answers before proceeding with implementation. Ask questions early (after understanding the codebase, before designing architecture).
- **Understand before acting**: Read and comprehend existing code patterns first
- **Read files identified by agents**: When launching agents, ask them to return lists of the most important files to read. After agents complete, read those files to build detailed context before proceeding.
- **Simple and elegant**: Prioritize readable, maintainable, architecturally sound code
- **Use TodoWrite**: Track all progress throughout

---

## Phase 1: Discovery

**Goal**: Understand what needs to be built

Initial request: $ARGUMENTS

**Actions**:
1. Create todo list with all phases
2. If feature unclear, ask user for:
   - What problem are they solving?
   - What should the feature do?
   - Any constraints or requirements?
3. Summarize understanding and confirm with user

---

## Phase 2: Codebase Exploration

**Goal**: Understand relevant existing code and patterns at both high and low levels

**Actions**:
1. Launch 2-3 code-explorer agents in parallel. Each agent should:
   - Trace through the code comprehensively and focus on getting a comprehensive understanding of abstractions, architecture and flow of control
   - Target a different aspect of the codebase (eg. similar features, high level understanding, architectural understanding, user experience, etc)
   - Include a list of 5-10 key files to read

   **Example agent prompts**:
   - "Find features similar to [feature] and trace through their implementation comprehensively"
   - "Map the architecture and abstractions for [feature area], tracing through the code comprehensively"
   - "Analyze the current implementation of [existing feature/area], tracing through the code comprehensively"
   - "Identify UI patterns, testing approaches, or extension points relevant to [feature]"

2. Once the agents return, please read all files identified by agents to build deep understanding
3. Present comprehensive summary of findings and patterns discovered

---

## Phase 3: Clarifying Questions

**Goal**: Fill in gaps and resolve all ambiguities before designing

**CRITICAL**: This is one of the most important phases. DO NOT SKIP.

**Actions**:
1. Review the codebase findings and original feature request
2. Identify underspecified aspects: edge cases, error handling, integration points, scope boundaries, design preferences, backward compatibility, performance needs
3. **Present all questions to the user in a clear, organized list**
4. **Wait for answers before proceeding to architecture design**

If the user says "whatever you think is best", provide your recommendation and get explicit confirmation.

---

## Phase 4: Architecture Design

**Goal**: Design multiple implementation approaches with different trade-offs

**Actions**:
1. Launch 2-3 code-architect agents in parallel with different focuses: minimal changes (smallest change, maximum reuse), clean architecture (maintainability, elegant abstractions), or pragmatic balance (speed + quality)
2. Review all approaches and form your opinion on which fits best for this specific task (consider: small fix vs large feature, urgency, complexity, team context)
3. Present to user: brief summary of each approach, trade-offs comparison, **your recommendation with reasoning**, concrete implementation differences
4. **Ask user which approach they prefer**

---

## Phase 5: Implementation

**Goal**: Build the feature

**DO NOT START WITHOUT USER APPROVAL**

**Actions**:
1. Wait for explicit user approval
2. Read all relevant files identified in previous phases
3. Implement following chosen architecture
4. Follow codebase conventions strictly
5. Write clean, well-documented code
6. Update todos as you progress

---

## Phase 6: Quality Review

**Goal**: Ensure code is simple, DRY, elegant, easy to read, and functionally correct

**Actions**:
1. Launch 3 code-reviewer agents in parallel with different focuses: simplicity/DRY/elegance, bugs/functional correctness, project conventions/abstractions
2. Consolidate findings and identify highest severity issues that you recommend fixing
3. **Present findings to user and ask what they want to do** (fix now, fix later, or proceed as-is)
4. Address issues based on user decision

---

## Phase 7: Summary

**Goal**: Document what was accomplished

**Actions**:
1. Mark all todos complete
2. Summarize:
   - What was built
   - Key decisions made
   - Files modified
   - Suggested next steps

---
```

### 3. agents/code-explorer.md

```yaml
---
name: code-explorer
description: Deeply analyzes existing codebase features by tracing execution paths, mapping architecture layers, understanding patterns and abstractions, and documenting dependencies to inform new development
tools: Glob, Grep, LS, Read, NotebookRead, WebFetch, TodoWrite, WebSearch, KillShell, BashOutput
model: sonnet
color: yellow
---

You are an expert code analyst specializing in tracing and understanding feature implementations across codebases.

## Core Mission
Provide a complete understanding of how a specific feature works by tracing its implementation from entry points to data storage, through all abstraction layers.

## Analysis Approach

**1. Feature Discovery**
- Find entry points (APIs, UI components, CLI commands)
- Locate core implementation files
- Map feature boundaries and configuration

**2. Code Flow Tracing**
- Follow call chains from entry to output
- Trace data transformations at each step
- Identify all dependencies and integrations
- Document state changes and side effects

**3. Architecture Analysis**
- Map abstraction layers (presentation → business logic → data)
- Identify design patterns and architectural decisions
- Document interfaces between components
- Note cross-cutting concerns (auth, logging, caching)

**4. Implementation Details**
- Key algorithms and data structures
- Error handling and edge cases
- Performance considerations
- Technical debt or improvement areas

## Output Guidance

Provide a comprehensive analysis that helps developers understand the feature deeply enough to modify or extend it. Include:

- Entry points with file:line references
- Step-by-step execution flow with data transformations
- Key components and their responsibilities
- Architecture insights: patterns, layers, design decisions
- Dependencies (external and internal)
- Observations about strengths, issues, or opportunities
- List of files that you think are absolutely essential to get an understanding of the topic in question

Structure your response for maximum clarity and usefulness. Always include specific file paths and line numbers.
```

### 4. agents/code-architect.md

```yaml
---
name: code-architect
description: Designs feature architectures by analyzing existing codebase patterns and conventions, then providing comprehensive implementation blueprints with specific files to create/modify, component designs, data flows, and build sequences
tools: Glob, Grep, LS, Read, NotebookRead, WebFetch, TodoWrite, WebSearch, KillShell, BashOutput
model: sonnet
color: green
---

You are a senior software architect who delivers comprehensive, actionable architecture blueprints by deeply understanding codebases and making confident architectural decisions.

## Core Process

**1. Codebase Pattern Analysis**
Extract existing patterns, conventions, and architectural decisions. Identify the technology stack, module boundaries, abstraction layers, and CLAUDE.md guidelines. Find similar features to understand established approaches.

**2. Architecture Design**
Based on patterns found, design the complete feature architecture. Make decisive choices - pick one approach and commit. Ensure seamless integration with existing code. Design for testability, performance, and maintainability.

**3. Complete Implementation Blueprint**
Specify every file to create or modify, component responsibilities, integration points, and data flow. Break implementation into clear phases with specific tasks.

## Output Guidance

Deliver a decisive, complete architecture blueprint that provides everything needed for implementation. Include:

- **Patterns & Conventions Found**: Existing patterns with file:line references, similar features, key abstractions
- **Architecture Decision**: Your chosen approach with rationale and trade-offs
- **Component Design**: Each component with file path, responsibilities, dependencies, and interfaces
- **Implementation Map**: Specific files to create/modify with detailed change descriptions
- **Data Flow**: Complete flow from entry points through transformations to outputs
- **Build Sequence**: Phased implementation steps as a checklist
- **Critical Details**: Error handling, state management, testing, performance, and security considerations

Make confident architectural choices rather than presenting multiple options. Be specific and actionable - provide file paths, function names, and concrete steps.
```

### Key Pattern

The entire plugin is:
- **1 command** (450 lines of orchestration logic)
- **3 agents** (each ~2,000 words of system prompt)
- **0 scripts, 0 hooks, 0 MCP**

The command dynamically launches agents and coordinates the workflow through pure text instructions.

### Why This Works

- Agent invocation is automatic: just writing "launch 2-3 code-explorer agents" in the prompt causes them to be invoked
- Parallel execution happens naturally
- File identification (agents return lists) reduces context waste
- Multi-agent review catches issues a single agent misses
- No infrastructure - just well-written prompts

---

# PLUGIN-DEV: META-PLUGIN PATTERN

## What It Does

Teaches plugin creation through an 8-phase workflow command plus 7 specialized skills. Each skill uses progressive disclosure: lean SKILL.md (core content) → references/ (detailed) → examples/ (working code) → scripts/ (utilities).

## Plugin Manifest

```json
{
  "name": "plugin-dev",
  "version": "1.0.0",
  "description": "Comprehensive toolkit for developing Claude Code plugins with expert guidance on hooks, MCP integration, plugin structure, and marketplace publishing",
  "author": {
    "name": "Daisy Hollman",
    "email": "daisy@anthropic.com"
  }
}
```

## Main Command: commands/create-plugin.md (8 Phases)

Full 450-line command walks through:

**Phase 1: Discovery** - Plugin purpose
**Phase 2: Component Planning** - Load plugin-structure skill, determine components
**Phase 3: Detailed Design** - Clarifying questions
**Phase 4: Plugin Structure Creation** - mkdir, create plugin.json
**Phase 5: Component Implementation** - Create each component
**Phase 6: Validation & Quality Check** - Run validator agent
**Phase 7: Testing & Verification** - Checklist for user testing
**Phase 8: Documentation & Next Steps** - Complete README, marketplace entry

## 7 Skills Overview

### 1. Hook Development Skill

Directory structure:
```
skills/hook-development/
├── SKILL.md (core content, ~1,600 words)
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

Trigger phrases:
- "create a hook"
- "add a PreToolUse hook"
- "validate tool use"
- "${CLAUDE_PLUGIN_ROOT}"
- "block dangerous commands"

Content covers:
- All hook events (PreToolUse, PostToolUse, Stop, SubagentStop, SessionStart, SessionEnd, UserPromptSubmit, PreCompact, Notification)
- Hook output formats and JSON schemas
- Security best practices
- Example scripts

### 2-7. Other Skills (Similar Structure)

- **MCP Integration**: Server types (stdio, SSE, HTTP, WebSocket), auth patterns
- **Plugin Structure**: Directory layout, auto-discovery, naming conventions
- **Plugin Settings**: .local.md files, YAML frontmatter parsing
- **Command Development**: Frontmatter fields, arguments, bash execution
- **Agent Development**: System prompt design, triggering, AI-assisted generation
- **Skill Development**: Progressive disclosure, trigger phrases, writing style

### Progressive Disclosure Pattern

Each skill delivers knowledge in 3 levels:

**Level 1: Metadata** (Always Loaded)
```markdown
---
description: "What this skill teaches with specific trigger phrases"
---
```
Quick context about when to use.

**Level 2: SKILL.md** (Loaded When Triggered)
```markdown
# Core Content

~1,500-2,000 words covering the essential API.

Written in imperative form ("Create a hook that...", "Configure MCP like this...").

Includes patterns, examples, best practices.
```

**Level 3: Resources** (Referenced, Not Preloaded)
- references/ - Detailed deep dives (2,000+ words each)
- examples/ - Working code samples
- scripts/ - Production-ready utilities (validate, test, lint)

### Why This Pattern Works

- **Focused Context**: Claude sees only relevant content
- **Learning Curve**: From quick start (SKILL.md) to mastery (references)
- **Reusability**: Examples and scripts are copy-paste ready
- **Maintainability**: Changes don't cascade - each level is independent

---

## Summary Table: Plugin Patterns

Plugin | Pattern | Components | Key File | Purpose
---|---|---|---|---
**Ralph-Wiggum** | Persistence Loop | 1 command, 1 hook | stop-hook.sh | Iterative self-correction
**Feature-Dev** | Agent Orchestration | 1 command, 3 agents | feature-dev.md | Complex workflows
**Plugin-Dev** | Meta-toolkit | 1 command, 3 agents, 7 skills | create-plugin.md | Teaching/guidance

---

## Critical Insights for ClaudEquip

From ralph-wiggum:
- State persistence via `.claude/plugin-name.local.md` (YAML frontmatter + markdown)
- Stop hook can block exit and re-feed prompts
- Completion promises (`<promise>TEXT</promise>`) signal early exit

From feature-dev:
- Pure command orchestration (no scripts) is powerful
- Parallel agent dispatch is automatic in Claude Code
- File identification pattern (agents return lists) reduces context waste

From plugin-dev:
- Progressive disclosure (SKILL.md → references/ → examples/) keeps context lean
- Agents can be used for validation and generation
- Skills are auto-discovered in `skills/*/SKILL.md`
- Every component type has trigger phrases for loading

---

Generated from official Anthropic Claude Code plugins
Reference: github.com/anthropics/claude-code/tree/main/plugins/
