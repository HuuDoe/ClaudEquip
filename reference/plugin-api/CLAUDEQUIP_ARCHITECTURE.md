# ClaudEquip Plugin Architecture — Based on Official Patterns

Strategic recommendations for building ClaudEquip as a Claude Code plugin, informed by official Anthropic examples.

---

## Architecture Decision: Hybrid Pattern

Combine aspects of all three official plugins:

```
Ralph-Wiggum    + Feature-Dev    + Plugin-Dev
Persistence       Orchestration    Progressive Disclosure
    |                 |                    |
    └─────────────────┼────────────────────┘
                      |
            CLAUDEQUIP ARCHITECTURE
                      |
    ┌─────────────────┼────────────────────┐
    │                 │                    │
Persistence Loop   Agent Chain   Skills + Documentation
(Stop hook)        (3 agents)     (Progressive disclosure)
```

---

## Recommended Directory Structure

```
claudequip/
├── .claude-plugin/
│   ├── plugin.json                    (manifest)
│   └── marketplace.json               (optional)
├── commands/
│   ├── equip-start.md                 (main orchestration command)
│   └── equip-status.md                (check status)
├── agents/
│   ├── equip-explorer.md              (understand requirements)
│   ├── equip-architect.md             (design solution)
│   └── equip-reviewer.md              (quality assurance)
├── hooks/
│   ├── hooks.json                     (persistence + logging)
│   └── stop-hook.sh                   (auto-continue on stop)
├── scripts/
│   ├── setup-equip.sh                 (initialize state)
│   └── utils.sh                       (helper functions)
├── skills/
│   ├── equipment-spec/
│   │   ├── SKILL.md
│   │   ├── references/
│   │   ├── examples/
│   │   └── scripts/
│   ├── integration-patterns/
│   │   ├── SKILL.md
│   │   ├── references/
│   │   └── examples/
│   └── deployment/
│       ├── SKILL.md
│       └── examples/
├── .claude/
│   └── claudequip.local.md            (state file)
├── templates/
│   ├── CONVENTIONS.md                 (auto-injected standards)
│   └── ARCHITECTURE.md                (reusable patterns)
├── README.md
└── .gitignore
```

---

## Core Components

### 1. Plugin Manifest (.claude-plugin/plugin.json)

```json
{
  "name": "claudequip",
  "version": "1.0.0",
  "description": "Comprehensive equipment specification and deployment orchestration plugin with persistent state management, multi-phase engineering workflows, and automated quality assurance",
  "author": {
    "name": "Your Name",
    "email": "your@email.com"
  }
}
```

### 2. Main Command (commands/equip-start.md)

Based on feature-dev pattern - pure orchestration via prompt.

```markdown
---
description: "Start equipment specification and deployment workflow"
argument-hint: "[equipment description]"
allowed-tools: ["Bash(${CLAUDE_PLUGIN_ROOT}/scripts/setup-equip.sh:*)", "Read", "Write", "TodoWrite"]
---

# Equipment Specification & Deployment

Guide the developer through comprehensive equipment specification, design, implementation, and deployment.

## Core Workflow

### Phase 1: Requirements Discovery
1. Create todo list for all phases
2. Understand equipment needs
3. Identify constraints and dependencies
4. Confirm scope with user

### Phase 2: Environment Analysis
1. Launch 2-3 equip-explorer agents in parallel
2. Agents identify:
   - Similar equipment patterns
   - Integration requirements
   - Existing standards
   - Key files to review
3. Read identified files
4. Create comprehensive summary

### Phase 3: Clarifying Questions
1. Identify gaps and ambiguities
2. Present all questions
3. Wait for user answers

### Phase 4: Architecture Design
1. Launch 2-3 equip-architect agents
2. Compare approaches (minimal vs clean vs pragmatic)
3. Select best approach with user
4. Generate implementation blueprint

### Phase 5: Implementation
1. Get user approval
2. Implement following architecture
3. Track progress with TodoWrite
4. Save state to persistence file

### Phase 6: Validation & Review
1. Launch 3 equip-reviewer agents
2. Review for quality, standards compliance
3. Present findings
4. Address issues

### Phase 7: Deployment
1. Prepare deployment checklist
2. Validate deployment readiness
3. Execute with monitoring

### Phase 8: Summary
1. Document accomplishments
2. Track metrics
3. Suggest improvements
```

### 3. Persistence Hook (hooks/stop-hook.sh)

Adapted from ralph-wiggum pattern:

```bash
#!/bin/bash
set -euo pipefail

HOOK_INPUT=$(cat)
STATE_FILE=".claude/claudequip.local.md"

# Check if equipment workflow is active
if [[ ! -f "$STATE_FILE" ]]; then
  exit 0  # No active workflow - allow exit
fi

# Parse state file (YAML frontmatter)
FRONTMATTER=$(sed -n '/^---$/,/^---$/{ /^---$/d; p; }' "$STATE_FILE")
PHASE=$(echo "$FRONTMATTER" | grep '^phase:' | sed 's/phase: *//')
STATUS=$(echo "$FRONTMATTER" | grep '^status:' | sed 's/status: *//')
COMPLETION_PROMISE=$(echo "$FRONTMATTER" | grep '^completion_promise:' | sed 's/completion_promise: *//')

# Check for completion
TRANSCRIPT_PATH=$(echo "$HOOK_INPUT" | jq -r '.transcript_path')
LAST_OUTPUT=$(grep '"role":"assistant"' "$TRANSCRIPT_PATH" | tail -1 | jq -r '.message.content[0].text')

# If completion promise detected, exit normally
if [[ -n "$COMPLETION_PROMISE" ]] && echo "$LAST_OUTPUT" | grep -q "<promise>$COMPLETION_PROMISE</promise>"; then
  rm "$STATE_FILE"
  exit 0
fi

# Otherwise, block exit and continue
PROMPT=$(awk '/^---$/{i++; next} i>=2' "$STATE_FILE")
NEXT_PHASE=$(echo "$FRONTMATTER" | grep '^next_phase:' | sed 's/next_phase: *//')

# Update state
sed "s/^phase: .*/phase: $NEXT_PHASE/" "$STATE_FILE" > .tmp
mv .tmp "$STATE_FILE"

# Block stop and re-feed
jq -n \
  --arg prompt "$PROMPT" \
  --arg msg "🔄 Continue phase: $NEXT_PHASE" \
  '{
    "decision": "block",
    "reason": $prompt,
    "systemMessage": $msg
  }'

exit 0
```

### 4. Agents (agents/*.md)

Pattern from feature-dev:

**equip-explorer.md**:
- Traces existing equipment implementations
- Maps architecture and abstractions
- Identifies patterns and standards
- Returns list of key files to read

**equip-architect.md**:
- Analyzes patterns found
- Designs complete specification
- Makes decisive architectural choices
- Provides implementation blueprint

**equip-reviewer.md**:
- Reviews specs for clarity
- Checks standards compliance
- Identifies gaps and improvements
- Provides recommendations

### 5. Skills (skills/*/SKILL.md)

Progressive disclosure pattern from plugin-dev:

**skills/equipment-spec/**:
- SKILL.md: Core spec writing (~1,500 words)
- references/: Detailed templates, fields, validation
- examples/: Working specifications
- scripts/: Validation utilities

**skills/integration-patterns/**:
- SKILL.md: Integration approaches
- references/: Pattern library
- examples/: Real-world integrations
- scripts/: Integration validators

**skills/deployment/**:
- SKILL.md: Deployment strategies
- references/: Deployment models
- examples/: Deployment guides
- scripts/: Readiness checks

---

## State Management Pattern

File: `.claude/claudequip.local.md`

```markdown
---
phase: "Phase 2: Environment Analysis"
status: "exploring"
completion_promise: "All equipment specifications complete and validated"
current_equipment: "equipment-name"
agents_launched: 3
next_phase: "Phase 3: Clarifying Questions"
iteration: 1
---

## Current State

Equipment specification in progress.
Previous explorer outputs and findings documented below.

### Summary from Phase 2
- 3 agents launched
- Key files identified
- Architecture patterns found

[Full context from previous iterations...]
```

---

## Hook Configuration (hooks/hooks.json)

```json
{
  "description": "Equipment specification persistence and logging hooks",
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
    ],
    "PostToolUse": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "${CLAUDE_PLUGIN_ROOT}/hooks/logging-hook.sh"
          }
        ]
      }
    ]
  }
}
```

---

## Auto-Discovery Features

Claude Code automatically discovers:

```
commands/equip-*.md     → /equip-* commands
agents/*.md             → Agent names (code-explorer, etc.)
hooks/hooks.json        → Hook handlers
skills/*/SKILL.md       → Loadable skills by directory name
```

No registration needed - naming drives discovery.

---

## Usage Flow Example

### User Perspective

```
/equip-start "Build distributed equipment tracking system"

Claude:
1. Creates todo with 8 phases
2. Launches 2-3 equip-explorer agents
3. Reads identified files
4. Asks clarifying questions about:
   - Equipment types
   - Scale requirements
   - Integration points
   - Deployment model
5. Waits for answers
6. Launches 2-3 equip-architect agents
7. Presents 3 architecture options
8. User selects approach
9. Implementation begins
10. Progress tracked with todos
11. When user tries to exit:
    - Stop hook intercepts
    - Checks completion promise
    - If not done: re-feeds prompt
    - If done: allows exit
```

### State Lifecycle

```
User: /equip-start "..."
    ↓
setup-equip.sh creates .claude/claudequip.local.md
    ↓
Phase 1: Discovery (state updated)
    ↓
Phase 2: Analysis (explorer agents launched, files identified)
    ↓
Phase 3: Questions (user answers collected)
    ↓
Phase 4: Design (architect agents launched)
    ↓
Phase 5: Implementation (code generated, todos updated)
    ↓
Phase 6: Review (reviewer agents launched)
    ↓
Phase 7: Deployment (readiness validated)
    ↓
Phase 8: Summary (todos marked complete)
    ↓
User exits successfully
```

---

## File Path Portability

All scripts use `${CLAUDE_PLUGIN_ROOT}`:

```bash
# Good - works anywhere
"${CLAUDE_PLUGIN_ROOT}/hooks/stop-hook.sh"
"${CLAUDE_PLUGIN_ROOT}/scripts/setup-equip.sh"

# Bad - fails on user systems
"/home/user/.claude-plugin/plugins/claudequip/hooks/stop-hook.sh"
```

---

## Security Considerations

1. **Input Validation**
   - Validate all hook inputs with jq
   - Check exit codes
   - Handle malformed JSON gracefully

2. **File Safety**
   - Use atomic operations (temp files)
   - Set proper permissions on state files
   - gitignore .claude/*.local.md files

3. **Command Execution**
   - Use `set -euo pipefail` in all scripts
   - Quote all variables: "$VAR"
   - Use `trap cleanup EXIT`
   - Whitelist allowed tools in command frontmatter

4. **Environment**
   - Never hardcode credentials
   - Pass sensitive via environment variables
   - Document required .env vars in README

---

## Estimated File Sizes

```
.claude-plugin/plugin.json           50 lines
commands/equip-start.md              300 lines (main orchestration)
commands/equip-status.md             100 lines (status check)
agents/equip-explorer.md             80 lines (system prompt)
agents/equip-architect.md            80 lines (system prompt)
agents/equip-reviewer.md             80 lines (system prompt)
hooks/hooks.json                     25 lines
hooks/stop-hook.sh                   150 lines (adapted ralph pattern)
scripts/setup-equip.sh               100 lines
skills/equipment-spec/SKILL.md       1,500 words
skills/integration-patterns/SKILL.md 1,500 words
skills/deployment/SKILL.md           1,500 words
README.md                            500 lines

TOTAL: ~12 files, ~2,000 lines code + ~4,500 words content
```

---

## Testing Checklist

- [ ] Plugin loads: `cc --plugin-dir .`
- [ ] Commands appear in `/help`
- [ ] `/equip-start` executes successfully
- [ ] Agents load with correct names
- [ ] Stop hook intercepts exit correctly
- [ ] State file persists across iterations
- [ ] Skills load when triggered
- [ ] File paths work on macOS and Linux
- [ ] JSON responses are valid
- [ ] Error messages are clear

---

## Comparison to Official Patterns

| Feature | Ralph-Wiggum | Feature-Dev | Plugin-Dev | ClaudEquip |
|---------|---|---|---|---|
| Persistence | ✓ Stop hook | - | - | ✓ Stop hook |
| Orchestration | - | ✓ Agent chain | ✓ Phase workflow | ✓ Agent chain + phases |
| Multi-phase | - | ✓ 7 phases | ✓ 8 phases | ✓ 8 phases |
| Parallel agents | - | ✓ Multiple | ✓ Multiple | ✓ Multiple |
| Skills | - | - | ✓ 7 skills | ✓ 3 skills |
| Scripts | ✓ Setup | - | - | ✓ Setup + utils |
| Hooks | ✓ Stop | - | - | ✓ Stop + logging |

---

## Next Steps for Implementation

1. **Create basic structure** (directories + plugin.json)
2. **Implement main command** (equip-start.md from feature-dev pattern)
3. **Create 3 agents** (explorer, architect, reviewer)
4. **Add persistence** (stop hook from ralph-wiggum pattern)
5. **Create skills** (progressive disclosure pattern)
6. **Add utilities** (setup script + helpers)
7. **Test locally** with `cc --plugin-dir .`
8. **Validate** with plugin-validator agent
9. **Document** in README
10. **Publish** to marketplace

---

Generated based on analysis of official Anthropic Claude Code plugins.
Reference implementations: ralph-wiggum, feature-dev, plugin-dev
