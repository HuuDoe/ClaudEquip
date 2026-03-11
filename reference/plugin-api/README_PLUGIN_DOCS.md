# Claude Code Plugin Documentation — Complete Reference

Complete reference materials for building ClaudEquip as a Claude Code plugin, based on official Anthropic examples.

---

## What's Included

This directory contains 4 comprehensive reference documents extracted and synthesized from the three official Anthropic Claude Code plugins (ralph-wiggum, feature-dev, plugin-dev).

### Documents

#### 1. **PLUGIN_QUICK_REFERENCE.md** — START HERE
- 527 lines, 15 essential sections
- **Purpose**: Quick lookup for syntax, patterns, and common tasks
- **Best for**: Rapid reference while coding
- **Contains**: 
  - Plugin manifest format
  - Command/agent/skill/hook syntax
  - State persistence pattern
  - Special variables ($ARGUMENTS, ${CLAUDE_PLUGIN_ROOT})
  - Minimal 5-minute working plugin
  - Checklist before publishing

#### 2. **PLUGIN_REFERENCE.md** — COMPREHENSIVE GUIDE
- 565 lines, 4 sections + patterns
- **Purpose**: Detailed breakdown of each official plugin
- **Best for**: Understanding plugin architecture
- **Contains**:
  - Ralph-Wiggum plugin (persistence loops)
    - Full plugin.json
    - Main command (ralph-loop.md)
    - Hook configuration (hooks.json)
    - Stop hook logic explanation
  - Feature-Dev plugin (agent orchestration)
    - Main command (7-phase workflow)
    - 3 agent definitions
    - Key orchestration patterns
  - Plugin-Dev plugin (meta-toolkit)
    - 8-phase plugin creation command
    - 7 skills with progressive disclosure
  - Best practices & patterns

#### 3. **PLUGIN_EXAMPLES_DETAILED.md** — FULL CODE
- 663 lines, complete code listings
- **Purpose**: Copy-paste reference for all three plugins
- **Best for**: Implementing specific patterns
- **Contains**:
  - Ralph-Wiggum: Complete code for all files
    - plugin.json (full)
    - commands/ralph-loop.md (full)
    - hooks/hooks.json (full)
    - hooks/stop-hook.sh (entire 175-line script)
    - Flow diagrams and mechanisms
  - Feature-Dev: Complete code for core files
    - plugin.json (full)
    - commands/feature-dev.md (full 450 lines)
    - agents/code-explorer.md (full)
    - agents/code-architect.md (full)
  - Plugin-Dev: Overview and structure
    - 7 skills structure and patterns
    - 8-phase creation command
  - Summary table and insights

#### 4. **CLAUDEQUIP_ARCHITECTURE.md** — STRATEGIC PLAN
- 494 lines, complete implementation blueprint
- **Purpose**: Recommended architecture for ClaudEquip specifically
- **Best for**: Building ClaudEquip following best practices
- **Contains**:
  - Hybrid architecture (combines all three patterns)
  - Recommended directory structure
  - Core components with code sketches:
    - Main orchestration command
    - 3 agents (explorer, architect, reviewer)
    - Persistence hook (Stop hook)
    - 3 skills (progressive disclosure)
    - Setup and utility scripts
  - State management pattern
  - Hook configuration
  - Testing checklist
  - Implementation roadmap (10 steps)
  - Estimated file sizes and counts

#### 5. **PLUGIN_DOCUMENTATION_INDEX.md** — NAVIGATION GUIDE
- 393 lines, usage guide and reference map
- **Purpose**: Navigate the four documents effectively
- **Contains**:
  - Document summaries and quick lookup
  - Scenario-based reading paths
  - Pattern index with quick links
  - Document map and relationships
  - Testing patterns for each feature
  - Common implementation order
  - File size estimates

---

## Quick Start

### If you have 10 minutes
1. Read: **PLUGIN_QUICK_REFERENCE.md**
2. Understand: The essential patterns
3. Done: Ready to build a basic plugin

### If you have 30 minutes
1. Read: **PLUGIN_QUICK_REFERENCE.md** (10 min)
2. Read: **CLAUDEQUIP_ARCHITECTURE.md** (20 min)
3. Done: Have a complete implementation plan

### If you have 60 minutes
1. Read: **PLUGIN_QUICK_REFERENCE.md** (10 min)
2. Read: **CLAUDEQUIP_ARCHITECTURE.md** (20 min)
3. Read: **PLUGIN_REFERENCE.md** sections 1-2 (20 min)
4. Reference: **PLUGIN_EXAMPLES_DETAILED.md** for copy-paste code
5. Done: Full understanding + implementation code

### If you're building ClaudEquip
1. Read: **CLAUDEQUIP_ARCHITECTURE.md** (your blueprint)
2. Reference: **PLUGIN_EXAMPLES_DETAILED.md** (for code patterns)
3. Use: **PLUGIN_QUICK_REFERENCE.md** (for syntax lookup)
4. Navigate: **PLUGIN_DOCUMENTATION_INDEX.md** (for quick finding)

---

## Key Insights from Official Plugins

### Pattern 1: Persistence Loop (Ralph-Wiggum)

**Use when**: You need Claude to iterate on the same task until completion

**Components**:
- Stop hook (intercepts exit attempts)
- YAML frontmatter state file (.claude/plugin.local.md)
- Iteration counter
- Completion promise (XML tags)

**Key code**: 175-line bash hook that:
1. Checks if loop is active
2. Extracts iteration count from state file
3. Reads transcript for completion signal
4. Returns JSON blocking exit + re-feeding prompt

**See**: PLUGIN_EXAMPLES_DETAILED.md section "Ralph-Wiggum"

### Pattern 2: Agent Orchestration (Feature-Dev)

**Use when**: You need multi-phase workflow with specialized agents

**Components**:
- Single command (pure orchestration text)
- 3-7 agents with different specialties
- 7 phases (Discovery → Implementation → Review → Summary)
- File identification (agents return lists)

**Key mechanism**: Parallel agent dispatch through markdown text. No scripts or complexity.

**See**: PLUGIN_EXAMPLES_DETAILED.md section "Feature-Dev"

### Pattern 3: Progressive Disclosure (Plugin-Dev)

**Use when**: You're teaching concepts or building a toolkit

**Components**:
- Metadata (trigger phrases, quick context)
- SKILL.md (core content, ~1,500-2,000 words)
- References/ (detailed guides, on-demand)
- Examples/ (working code, copy-paste ready)
- Scripts/ (utilities, production-ready)

**Key advantage**: Knowledge is focused and layered. Claude sees only what's needed.

**See**: PLUGIN_REFERENCE.md section "Plugin-Dev" or PLUGIN_EXAMPLES_DETAILED.md

---

## Critical Patterns for ClaudEquip

Based on analysis of all three plugins, ClaudEquip should include:

1. **Main Command** (like feature-dev)
   - 7-8 phase workflow
   - Orchestrates everything
   - Pure prompt-based, no complex scripts

2. **3 Agents** (explorer, architect, reviewer)
   - Launch in parallel for speed
   - Return file lists for focused analysis
   - Each ~2,000 word system prompt

3. **Stop Hook** (like ralph-wiggum)
   - Intercepts exit attempts
   - Checks completion conditions
   - Re-feeds prompt until done
   - ~150 line bash script

4. **State File** (.claude/claudequip.local.md)
   - YAML frontmatter for metadata
   - Markdown body for context
   - Atomic updates with temp files

5. **Skills** (like plugin-dev)
   - Equipment specification
   - Integration patterns
   - Deployment guidance
   - Progressive disclosure pattern

**Total estimated size**: 12-15 files, ~2,000 lines code + ~4,500 words content

See: **CLAUDEQUIP_ARCHITECTURE.md** for complete blueprint

---

## File Syntax Quick Reference

### Plugin Manifest
```json
{
  "name": "plugin-name",
  "version": "1.0.0",
  "description": "...",
  "author": {"name": "...", "email": "..."}
}
```

### Command
```markdown
---
description: "..."
allowed-tools: ["Read", "Write", "Bash"]
---
Instructions for Claude.
Can use $ARGUMENTS, ${CLAUDE_PLUGIN_ROOT}, !`bash code`
```

### Agent
```yaml
---
name: agent-name
description: "What it does"
model: sonnet
tools: [Read, Write, Bash]
---
System prompt for Claude.
```

### Hook Registration
```json
{
  "hooks": {
    "Stop": [{"hooks": [{"type": "command", "command": "..."}]}]
  }
}
```

### State File
```markdown
---
iteration: 1
status: active
field: value
---
Arbitrary markdown content (prompt, context, etc.)
```

See: **PLUGIN_QUICK_REFERENCE.md** sections 1-6 for complete syntax

---

## Testing Checklist

After implementing ClaudEquip, verify:

- [ ] `cc --plugin-dir .` loads without errors
- [ ] `/help` shows `/equip-start` command
- [ ] `/equip-start` executes successfully
- [ ] Agents appear in Claude's agent list
- [ ] Stop hook intercepts exit correctly
- [ ] State file persists across iterations
- [ ] Skills load with proper trigger phrases
- [ ] File paths use ${CLAUDE_PLUGIN_ROOT}
- [ ] JSON responses from hooks are valid
- [ ] Error messages are clear and helpful

See: **CLAUDEQUIP_ARCHITECTURE.md** "Testing Checklist"

---

## Common Mistakes to Avoid

❌ Hardcoding file paths
✅ Use ${CLAUDE_PLUGIN_ROOT}

❌ Not validating inputs
✅ Use set -euo pipefail, check jq exit codes

❌ Implementing agents sequentially
✅ Launch 2-3 agents in parallel

❌ Creating large, monolithic SKILL.md files
✅ Use progressive disclosure (SKILL.md → references/)

❌ Complex TypeScript/Node.js code
✅ Use bash scripts + markdown

❌ Unclear trigger phrases in skills
✅ List specific trigger phrases in descriptions

❌ No state management
✅ Use .claude/plugin-name.local.md pattern

❌ Missing tool whitelisting
✅ Explicitly list allowed-tools in commands

See: **PLUGIN_QUICK_REFERENCE.md** section 15 for full list

---

## Implementation Roadmap

1. Create plugin manifest (.claude-plugin/plugin.json)
2. Create main command (commands/equip-start.md)
3. Create 3 agents (agents/equip-*.md)
4. Add persistence hook (hooks/stop-hook.sh)
5. Create 3 skills (skills/*/SKILL.md)
6. Add utility scripts (scripts/*.sh)
7. Write README.md
8. Test locally (`cc --plugin-dir .`)
9. Validate (schema check, command testing)
10. Publish to marketplace

**Estimated time**: 2-3 days with reference docs

See: **CLAUDEQUIP_ARCHITECTURE.md** "Next Steps for Implementation"

---

## Cross-Reference Quick Links

| Need | Document | Section |
|------|----------|---------|
| Basic syntax | PLUGIN_QUICK_REFERENCE.md | 1-7 |
| Persistence pattern | PLUGIN_EXAMPLES_DETAILED.md | Ralph-Wiggum |
| Orchestration pattern | PLUGIN_EXAMPLES_DETAILED.md | Feature-Dev |
| Progressive disclosure | PLUGIN_EXAMPLES_DETAILED.md | Plugin-Dev |
| ClaudEquip architecture | CLAUDEQUIP_ARCHITECTURE.md | Full |
| Implementation code | PLUGIN_EXAMPLES_DETAILED.md | Any section |
| Best practices | PLUGIN_REFERENCE.md | Section 4 |
| Error handling | PLUGIN_QUICK_REFERENCE.md | Section 11 |
| Testing | PLUGIN_QUICK_REFERENCE.md | Section 12 |
| Checklist | PLUGIN_QUICK_REFERENCE.md | Sections 13-15 |

---

## Document Statistics

| Document | Lines | Words | Purpose |
|----------|-------|-------|---------|
| PLUGIN_QUICK_REFERENCE.md | 527 | ~2,100 | Quick lookup |
| PLUGIN_REFERENCE.md | 565 | ~2,300 | Comprehensive guide |
| PLUGIN_EXAMPLES_DETAILED.md | 663 | ~2,700 | Full code listings |
| CLAUDEQUIP_ARCHITECTURE.md | 494 | ~2,000 | Implementation blueprint |
| PLUGIN_DOCUMENTATION_INDEX.md | 393 | ~1,600 | Navigation guide |
| **TOTAL** | **2,642** | **10,700** | **Complete reference** |

---

## Source Material

All documents are synthesized from three official Anthropic Claude Code plugins:

1. **ralph-wiggum** (github.com/anthropics/claude-code/tree/main/plugins/ralph-wiggum)
   - Persistence loop pattern
   - Stop hook implementation
   - State file management

2. **feature-dev** (github.com/anthropics/claude-code/tree/main/plugins/feature-dev)
   - Agent orchestration pattern
   - Multi-phase workflow
   - Parallel agent dispatch

3. **plugin-dev** (github.com/anthropics/claude-code/tree/main/plugins/plugin-dev)
   - Progressive disclosure pattern
   - Skill structure
   - Meta-plugin framework

---

## Next Steps

1. **To understand Claude Code plugins**: Read PLUGIN_QUICK_REFERENCE.md
2. **To plan ClaudEquip**: Read CLAUDEQUIP_ARCHITECTURE.md
3. **To implement patterns**: Reference PLUGIN_EXAMPLES_DETAILED.md
4. **To navigate all docs**: Use PLUGIN_DOCUMENTATION_INDEX.md

---

## Questions Answered

### "What's the best structure for a Claude Code plugin?"
→ See CLAUDEQUIP_ARCHITECTURE.md

### "How do I implement persistence?"
→ See PLUGIN_EXAMPLES_DETAILED.md "Ralph-Wiggum" section

### "How do I use multiple agents?"
→ See PLUGIN_EXAMPLES_DETAILED.md "Feature-Dev" section

### "What's the syntax for frontmatter?"
→ See PLUGIN_QUICK_REFERENCE.md sections 1-6

### "Where are the complete code examples?"
→ See PLUGIN_EXAMPLES_DETAILED.md

### "How do I test my plugin?"
→ See PLUGIN_QUICK_REFERENCE.md section 12 or CLAUDEQUIP_ARCHITECTURE.md "Testing Checklist"

### "What are common mistakes?"
→ See PLUGIN_QUICK_REFERENCE.md section 15

---

## Document Navigation

```
START: README_PLUGIN_DOCS.md (you are here)
  │
  ├─→ Quick 10-minute intro?
  │   Read: PLUGIN_QUICK_REFERENCE.md
  │
  ├─→ Building ClaudEquip?
  │   Read: CLAUDEQUIP_ARCHITECTURE.md
  │
  ├─→ Need full code examples?
  │   Read: PLUGIN_EXAMPLES_DETAILED.md
  │
  ├─→ Want deep understanding?
  │   Read: PLUGIN_REFERENCE.md
  │
  └─→ Navigating multiple docs?
      Read: PLUGIN_DOCUMENTATION_INDEX.md
```

---

## Version & Attribution

- **Generated**: March 10, 2026
- **Based on**: Official Anthropic Claude Code plugins (v1.0.0)
- **Status**: Complete reference material for ClaudEquip plugin development
- **Total content**: 2,642 lines, ~10,700 words, 100% synthesized from official sources

---

**Start reading: PLUGIN_QUICK_REFERENCE.md**
