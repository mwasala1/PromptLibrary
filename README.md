# PromptLibrary.ps1

A zero-dependency, ultra-low-friction local prompt and snippet management engine built natively for PowerShell 7+. Designed specifically for technical professionals who live in drop-down/Quake-style terminal panes and require instantaneous data translation without context switching.

Unlike commercial snippet tools, this engine treats prompts as version-controlled code, features full-text indexing, and eliminates the "Multi-Line Penalty" when pasting heavy application logs or stack traces.

## ⚡ Core Engineering Wins

* **Keyboard Momentum Locked:** Runs entirely inside your native shell profile. Drop your terminal pane, filter instantly, harvest data, and vanish.
* **Full-Text Index Search Engine:** Leverages `fzf` to execute strict, consecutive substring matching over prompt titles, descriptions, and *hidden file contents* simultaneously, while keeping the UI clean and scannable.
* **Context-Aware Clipboard Interception:** Automatically branches input behaviors based on variable naming conventions:
    * *Standard Fields (`TargetTier`):* Fast, single-`Enter` terminal submission.
    * *Heavy Data Blocks (`LogDump_lines`):* Pulls directly from the OS clipboard memory stream, completely bypassing terminal buffer limits, character corruption, and line-ending truncation.
    * *Inline Overrides:* Type `@c` or `@clipboard` into any standard prompt field to dynamically inject your active clipboard contents.
* **Git-Native Infrastructure:** Prompts are stored locally as flat Markdown files with embedded JSON front-matter. Your library is implicitly version-controlled, portable, and consumes 0 MB of idle background RAM.

## 🛠️ Architecture Overview
