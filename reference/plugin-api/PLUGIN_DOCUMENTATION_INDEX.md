# Claude Code Plugin Documentation Index

Complete reference materials for building the ClaudEquip plugin based on official Anthropic examples.

---

## Documents in This Directory

### 1. PLUGIN_QUICK_REFERENCE.md (START HERE)

**Purpose**: Essential patterns and code snippets for quick lookup.

**Contains**:
- Plugin manifest format
- Command frontmatter reference
- Agent definition format
- Hook registration and responses
- State persistence pattern (YAML + markdown)
- Skill structure (progressive disclosure)
- Auto-discovery rules
- Special variables ($ARGUMENTS, ${CLAUDE_PLUGIN_ROOT}, etc.)
- Common patterns with diagrams
- Error handling in bash
- Testing commands
- Minimal working plugin (5-minute setup)
- Checklist before publishing
- Common mistakes to avoid

**Read this first** — 10-minute read with all essentials.

---

### 2. PLUGIN_REFERENCE.md (COMPREHENSIVE GUIDE)

**Purpose**: Detailed breakdown of three official plugins with structured analysis.

**Contains**:
- Ralph-Wiggum plugin (persistence loop):
  - Directory structure
  - Full plugin.json
  - Command .md file (ralph-loop.md)
  - Hook registration (hooks.json)
  - Stop hook logic (175 lines bash)
  
- Feature-Dev plugin (agent orchestration):
  - Directory structure
  - Command .md file (feature-dev.md, 450 lines)
  - Agent definitions (code-explorer, code-architect, code-reviewer)
  - No hooks — pure command orchestration
  
- Plugin-Dev plugin (meta-toolkit):
  - Directory structure
  - Main command (create-plugin.md, 8 phases)
  - 7 skills with progressive disclosure pattern
  - Agents for validation and generation

- Key patterns & best practices:
  - Directory organization
  - Hook response formats
  - File path portability (${CLAUDE_PLUGIN_ROOT})
  - State management patterns
  - Auto-discovery rules
  - Security best practices
  - Testing utilities
  - Quick start template

**Read after Quick Reference** — 30-minute read for detailed understanding.

---

### 3. PLUGIN_EXAMPLES_DETAILED.md (FULL CODE)

**Purpose**: Complete code listings from all three official plugins.

**Contains**:
- Ralph-Wiggum plugin - FULL CODE:
  - plugin.json
  - commands/ralph-loop.md (full file)
  - hooks/hooks.json
  - hooks/stop-hook.sh (ENTIRE 175-line script)
  - Step-by-step flow explanation
  - State file format
  - Hook response format
  - Persistence mechanism
  
- Feature-Dev plugin - FULL CODE:
  - plugin.json
  - commands/feature-dev.md (entire 450-line command)
  - agents/code-explorer.md (full agent)
  - agents/code-architect.md (full agent)
  - Key pattern explanation
  - Why it works analysis
  
- Plugin-Dev plugin - OVERVIEW:
  - plugin.json
  - Directory structure
  - 7 skills (Hook, MCP, Structure, Settings, Command, Agent, Skill dev)
  - Progressive disclosure pattern
  - Main command overview
  
- Summary table and key insights for ClaudEquip

**Read for copy-paste code** — Use this to implement patterns in your plugin.

---

### 4. CLAUDEQUIP_ARCHITECTURE.md (STRATEGIC PLAN)

**Purpose**: Recommended architecture for ClaudEquip based on official patterns.

**Contains**:
- Architecture decision: HYBRID PATTERN (combine all three)
- Recommended directory structure
- Core components:
  - Plugin manifest
  - Main command (equip-start.md)
  - Persistence hook (stop-hook.sh)
  - 3 agents (explorer, architect, reviewer)
  - 3 skills (equipment-spec, integration, deployment)
  - Scripts and utilities
  
- State management pattern (specific to ClaudEquip)
- Hook configuration
- Auto-discovery features
- Usage flow example with diagrams
- State lifecycle
- File path portability
- Security considerations
- Estimated file sizes and line counts
- Testing checklist
- Comparison table (Ralph vs Feature vs Plugin-Dev vs ClaudEquip)
- Implementation roadmap (10 steps)

**Read this to plan ClaudEquip** — Use as blueprint for your implementation.

---

## How to Use These Documents

### Scenario 1: "I want to understand Claude Code plugins"

1. Read: PLUGIN_QUICK_REFERENCE.md (10 min)
2. Skim: PLUGIN_REFERENCE.md sections 1-2 (20 min)
3. Done: You understand the basics

### Scenario 2: "I'm implementing ClaudEquip"

1. Read: PLUGIN_QUICK_REFERENCE.md (10 min)
2. Study: CLAUDEQUIP_ARCHITECTURE.md (20 min)
3. Reference: PLUGIN_EXAMPLES_DETAILED.md for code snippets as needed
4. Build: Follow architecture plan in CLAUDEQUIP_ARCHITECTURE.md

### Scenario 3: "I need to implement a specific feature (persistence, agents, etc.)"

1. Read: PLUGIN_QUICK_REFERENCE.md for basic pattern
2. Jump to: PLUGIN_REFERENCE.md or PLUGIN_EXAMPLES_DETAILED.md section for the plugin you need:
   - **Persistence**: Ralph-Wiggum section
   - **Agent orchestration**: Feature-Dev section
   - **Progressive disclosure**: Plugin-Dev section

### Scenario 4: "I need exact code to copy"

1. Open: PLUGIN_EXAMPLES_DETAILED.md
2. Find: The plugin pattern you need
3. Copy: The exact code provided
4. Adapt: For your use case

---

## Quick Pattern Lookup

### "I need persistence/loops"
→ Ralph-Wiggum in PLUGIN_REFERENCE.md or PLUGIN_EXAMPLES_DETAILED.md

Stop hook pattern (175 lines), YAML frontmatter state file, blocking exits.

### "I need agent orchestration"
→ Feature-Dev in PLUGIN_REFERENCE.md or PLUGIN_EXAMPLES_DETAILED.md

Multi-phase command, parallel agent dispatch, file identification pattern.

### "I need skills/guidance"
→ Plugin-Dev in PLUGIN_REFERENCE.md or PLUGIN_EXAMPLES_DETAILED.md

Progressive disclosure, SKILL.md structure, references/examples/scripts pattern.

### "I need specific syntax"
→ PLUGIN_QUICK_REFERENCE.md sections:
- Plugin manifest: Section 1
- Command frontmatter: Section 2
- Agent definition: Section 3
- Hook registration: Section 4
- Hook script: Section 5
- State persistence: Section 6
- Skill structure: Section 7

### "I need to see real code"
→ PLUGIN_EXAMPLES_DETAILED.md (full code listings)

### "I need a strategy for ClaudEquip"
→ CLAUDEQUIP_ARCHITECTURE.md (complete blueprint)

---

## Document Map

```
START: PLUGIN_QUICK_REFERENCE.md
  ├─→ For essentials & quick lookup
  ├─→ For common mistakes
  └─→ For testing checklist

THEN: CLAUDEQUIP_ARCHITECTURE.md
  ├─→ For recommended structure
  ├─→ For directory organization
  ├─→ For component definitions
  ├─→ For implementation roadmap
  └─→ For file estimates

THEN: PLUGIN_REFERENCE.md
  ├─→ For Ralph-Wiggum (persistence)
  ├─→ For Feature-Dev (orchestration)
  ├─→ For Plugin-Dev (progressive disclosure)
  └─→ For patterns & practices

THEN: PLUGIN_EXAMPLES_DETAILED.md
  ├─→ For full ralph-wiggum code
  ├─→ For full feature-dev code
  ├─→ For exact syntax reference
  └─→ For copy-paste implementations
```

---

## Key Concepts Across All Plugins

### 1. State Persistence

**Pattern**: `.claude/plugin-name.local.md`

```markdown
---
field: value
---
Content
```

Used by: Ralph-Wiggum for persistence loops

### 2. Hook Responses

**Pattern**: JSON to stdout

```json
{
  "decision": "block",
  "reason": "Prompt text",
  "systemMessage": "Status"
}
```

Used by: Ralph-Wiggum for loop control

### 3. Auto-Discovery

**Pattern**: File naming conventions

```
commands/*.md → /command
agents/*.md → Agent name
hooks/hooks.json → Hook events
skills/dir/SKILL.md → Skill name
```

Used by: All plugins automatically

### 4. Progressive Disclosure

**Pattern**: 3-level knowledge delivery

Level 1: Metadata (trigger phrases)
Level 2: SKILL.md (core content)
Level 3: Resources (examples, scripts)

Used by: Plugin-Dev for skills

### 5. Parallel Agent Dispatch

**Pattern**: Launch 2-3 agents in command text

```
Launch N agents → Get results → Analyze → Compare
```

Used by: Feature-Dev for workflow phases

---

## Testing Each Pattern

### Test Persistence (Ralph pattern)

```bash
# Create state file manually
mkdir -p .claude
cat > .claude/test.local.md << 'EOF'
---
iteration: 1
---
Test prompt
EOF

# Run hook manually
echo '{"transcript_path": "/path/to/transcript.jsonl"}' | bash hooks/stop-hook.sh
```

### Test Hook Schema

```bash
# Validate hooks.json
jq . hooks/hooks.json  # Check if valid JSON

# Test hook script
./hooks/stop-hook.sh < sample_input.json
```

### Test Commands

```bash
# List commands
/help | grep "command-name"

# Run command
/command-name arg1 arg2

# Check output
echo $?  # Check exit code
```

---

## Common Implementation Order

1. **Create plugin manifest** (.claude-plugin/plugin.json)
2. **Create main command** (commands/main.md) - orchestration logic
3. **Create agents** (agents/*.md) - specialized roles
4. **Add hooks** (hooks/hooks.json + hooks/*.sh) - persistence/automation
5. **Create skills** (skills/*/SKILL.md) - knowledge base
6. **Add scripts** (scripts/*.sh) - utilities
7. **Write README** (README.md) - documentation
8. **Test locally** (cc --plugin-dir .)
9. **Validate** (check schema, test commands)
10. **Publish** (marketplace)

---

## File Sizes (Estimates)

Plugin manifest: 50-100 lines
Command: 100-500 lines
Agent system prompt: 50-200 lines
Hook script: 100-200 lines
Skill SKILL.md: 1,500-2,000 words
Total plugin: 12-20 files, 2,000-5,000 lines code

---

## References

- **Official Plugins**: github.com/anthropics/claude-code/tree/main/plugins/
- **Ralph-Wiggum**: Persistence/loops pattern
- **Feature-Dev**: Agent orchestration pattern
- **Plugin-Dev**: Meta-toolkit/skills pattern

---

## Document Creation Notes

These documents are generated from analysis of the three official Anthropic Claude Code plugins:

- ralph-wiggum: Demonstrates persistence via Stop hook + state file
- feature-dev: Demonstrates agent orchestration through pure command text
- plugin-dev: Demonstrates progressive disclosure with skills + meta-guidance

The analysis includes:
- Full directory structures
- Complete file listings
- Code breakdown with explanations
- Pattern identification
- Best practices synthesis

**Last updated**: 2026-03-10
**Based on**: Official Anthropic Claude Code repository
