# PowerShell Prompt Library (`pl`)

A zero-dependency, high-performance local prompt management suite for **PowerShell 7+** and **Windows Terminal**. Specifically optimized to run inside a drop-down **Quake pane** (`Win + ~`) for maximum productivity.

Prompts are stored as flat Markdown files with embedded JSON frontmatter metadata. The script fuzzy searches them instantly (via FZF or Out-GridView), resolves template variables, and copies the finalized prompt directly to your clipboard.

---

## ⚡ Key Features

* **Combined-Field FZF Search Engine**: Indexes prompt names, descriptions, and the prompt body text for full-text search capability. Hides database tokens dynamically, rendering only the `Name` and `Description` columns.
* **Interactive FZF Live Preview**: Shows prompt contents in a vertical split pane with line wrapping and custom keyboard scrolling (`Ctrl + Up` / `Ctrl + Down`) that bypasses terminal gestures.
* **Single-Enter Variable Input Engine**: Bypasses slow multi-line looping prompts:
  * **Track A (Auto-Harvesting)**: Detects `@CLIPBOARD` default tokens and silently pulls clipboard contents without prompting.
  * **Track B (Data Dump Mode)**: Triggered by block suffixes (`_clip`, `_log`, `_block`, `_lines`). Prompts you to copy data to the clipboard, then hit `ENTER` once to pull it instantly.
  * **Track C (Standard Inline)**: Prompts normally, with a fallback to default values on an empty line. Supports typing `@c` or `@clipboard` to dynamically inject clipboard text.
* **Shell Auto-Completion**: Native tab-completion for prompt names (`pl <Tab>`) based on template filenames.
* **Zero External Dependencies**: Requires no third-party package modules. Uses raw regex and native `ConvertFrom-Json` under the hood.

---

## 🚀 Quick Start (2-Minute Setup)

### 1. Save the Script
Ensure [PromptLibrary.ps1](PromptLibrary.ps1) is saved locally in your project folder:
```powershell
c:\Work\AGproject\PromptLibrary\PromptLibrary.ps1
```

### 2. Configure Your Profile
Dot-source the script inside your PowerShell profile to make the `pl` alias available globally in any shell session:
```powershell
Add-Content -Path $PROFILE -Value "`n. 'c:\Work\AGproject\PromptLibrary\PromptLibrary.ps1'"
```
Reload your active profile:
```powershell
. $PROFILE
```

### 3. Verify FZF Installation (Recommended)
FZF is highly recommended for drop-down consoles because it stays inline within the CLI instead of popping up windows. Install it on Windows:
```powershell
winget install junegunn.fzf
```

---

## 📂 Prompt Template Schema

Save templates in `~/.config/prompts/` (automatically created on first run) as `.md` files. They contain a JSON frontmatter block enclosed within `---` dividers:

```markdown
---
{
  "name": "qa-triage",
  "description": "Evaluates support cases for engineering escalation quality.",
  "variables": {
    "BatchSize": 10,
    "TargetTier": "Engineering"
  }
}
---
You are an expert QA Coach. Evaluate these {{BatchSize}} cases for routing to {{TargetTier}}...
```

*Variables can also be defined as a flat array: `"variables": ["BatchSize", "TargetTier"]` (parsed automatically on the fly).*

---

## 🛠️ Usage Command Reference

### Interactive Search & Copy
Triggers the fuzzy-finder (FZF or Out-GridView fallback) and copies the resolved prompt to the clipboard:
```powershell
pl
```

### Create a New Prompt Template
Creates a new JSON-in-Markdown stub and opens it in your default system editor (VS Code, Notepad, or `$env:EDITOR`):
```powershell
pl -New "git-commit"
```

### Edit an Existing Template
Opens the interactive selector, then loads the target markdown file directly in your text editor:
```powershell
pl -Edit
```

### Inline Parameter Execution
Bypasses interactive finder/variable prompts by passing parameters programmatically:
```powershell
pl -Name qa-triage -Variables @{ BatchSize = 5; TargetTier = 'Tier 3' }
```

---

## 📂 Directory Structure

```text
~/.config/prompts/
  ├── qa-triage.md       <-- Auto-seeded example prompt
  ├── git-commit.md      <-- Custom prompt template 1
  └── code-refactor.md   <-- Custom prompt template 2
```
