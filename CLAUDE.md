# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Repository Overview

This repository contains the **Window Activation System for VS Code Claude Code Extension** - a solution that automatically activates VS Code windows when Claude Code completes tasks or requires user input.

**Current Version:** v5.1 (Silence Detection)

## Core Mechanism

### Silence Detection Approach (v5.1)

The system monitors Claude Code's debug log files to detect when Claude finishes processing by detecting **silence**:

```
Claude Code starts processing (log file grows)
    ↓
Silence for 2.5 seconds (log file stops growing)
    ↓
Creates flag file → Background monitoring script activates VS Code window
```

### Key Innovation

**Activity Detection** - Instead of searching for specific keywords, v5.1 monitors the **behavior** of log files:

- **Activity Phase**: Log file is actively growing (fs.watch detects change events)
- **Silence Phase**: Log file stops updating for 2.5 seconds
- **Activation**: Only triggers if VS Code is in background

This approach is more reliable than keyword matching because it doesn't depend on the actual content of the logs.

## Quick Start

### For Users

1. **Install VS Code Extension:**
   ```bash
   cd "e:\work\vscode-window-activator"
   npm install
   npm run compile
   vsce package --allow-missing-repository
   code --install-extension vscode-window-activator-*.vsix --force
   ```

2. **Start Monitoring Script:**
   ```powershell
   powershell -ExecutionPolicy Bypass -File "C:\Users\28364\.claude\scripts\start-monitor.ps1"
   ```

3. **Restart VS Code** - Extension will automatically start monitoring Claude Code logs

### For Developers

When working with this codebase:

- **VS Code Extension:** Located in `e:\work\vscode-window-activator/src/extension.ts`
- **PowerShell Scripts:** Located in `C:\Users\28364\.claude\scripts\`
- **Log Files:** Located in `C:\Users\28364\.claude\logs\`

## Architecture Diagram

```
Claude Code Processing (log file actively growing)
    ↓
Silence detected (no log updates for 2.5 seconds)
    ↓
Creates flag file
    ↓
Background monitoring script activates VS Code window
```

## Configuration

The system uses three key thresholds (configurable in `src/extension.ts`):

| Threshold | Default | Purpose |
|----------|---------|---------|
| `SILENCE_THRESHOLD` | 2500ms | How long to wait for silence before activating |
| `MIN_BUSY_DURATION` | 1000ms | Minimum activity duration to prevent false positives |
| `FLAG_FILE_COOLDOWN` | 10000ms | Cooldown between activations |

## File Structure

```
e:/work/
├── vscode-window-activator/          # VS Code Extension
│   ├── src/
│   │   └── extension.ts              # v5.1 silence detection code
│   ├── package.json
│   ├── tsconfig.json
│   └── out/                          # Compiled output
│
├── notification skill/               # Documentation & Scripts
│   ├── CLAUDE.md                     # This file
│   ├── 使用说明-v5.1.md                # User guide (Chinese)
│   └── .claude/
│       └── scripts/
│           ├── window-activator.ps1  # Standalone activation script
│           └── window-activator.sh   # Linux/macOS script
```

## Deployment Locations

```
C:\Users\28364\.claude\
├── scripts/
│   ├── vscode-monitor.ps1            # Main monitoring script
│   ├── start-monitor.ps1             # Start script
│   ├── stop-monitor.ps1              # Stop script
│   └── window-activator.ps1          # Standalone script
├── flags/
│   └── activate-window.txt           # Flag file (created by extension)
└── logs\
    ├── vscode-monitor.log            # Monitor script logs
    └── extension-debug.log           # Extension logs
```

## VS Code Extension Commands

Press `Ctrl+Shift+P` to access:

- `Window Activator: Force Activate Window` - Manually activate window
- `Window Activator: Show Debug Logs` - Show extension logs
- `Window Activator: Rescan Log Files` - Rescan for new log files

## Troubleshooting

### Extension Not Detecting Log Files

**Symptom:** Output panel shows "No Claude debug log file found"

**Solution:**
1. Verify Claude Code is running
2. Check debug directory exists:
   ```powershell
   Test-Path "$env:USERPROFILE\.claude\debug"
   ```
3. Check extension logs:
   ```powershell
   Get-Content "$env:USERPROFILE\.claude\logs\extension-debug.log" -Tail 20
   ```

### Window Not Activating

**Symptom:** Logs show "FLAG FILE CREATED" but window doesn't activate

**Solution:**
1. Verify monitoring script is running:
   ```powershell
   Get-Process powershell | Where-Object { $_.CommandLine -like "*vscode-monitor*" }
   ```
2. Check monitor logs:
   ```powershell
   Get-Content "$env:USERPROFILE\.claude\logs\vscode-monitor.log" -Tail 20
   ```
3. Restart monitoring script if needed

### Window Activating Too Frequently

**Symptom:** Window repeatedly activates

**Solution:**
- v5.1 has 10-second cooldown to prevent repeated activations
- If still frequent, check if multiple monitoring scripts are running:
  ```powershell
  Get-Process powershell | Where-Object { $_.CommandLine -like "*monitor*" }
  ```

## Key Concepts

### Flag File Communication

The extension and monitoring script communicate via a flag file:

- **Extension** creates flag file when silence is detected
- **Monitor script** detects flag file and activates window
- **Monitor script** deletes flag file after activation

### Silence Detection

The extension uses Node.js `fs.watch()` to monitor Claude Code's debug logs:

- **Monitors log file growth** instead of content
- **Detects when activity stops** (no updates for 2.5 seconds)
- **Uses state machine**: Busy → Silent → Activation

### Cooldown Mechanism

10-second cooldown prevents excessive activations:
- Tracks last flag file creation time
- Skips activation if cooldown is active
- Logs remaining cooldown time

## Version History

- **v5.1** - Silence detection approach (current)
- **v5.0** - Log file monitoring approach (deprecated)
- **v4.x** - VS Code API event detection (deprecated)
- **v3.x** - Document content monitoring (deprecated)
- **v2.x** - Window title-based detection (deprecated)
- **v1.x** - Initial implementation (deprecated)

## Permissions Configuration

For the extension to work properly, ensure `~/.claude/settings.local.json` includes:

```json
{
  "permissions": {
    "allow": ["Bash(powershell:*)"]
  }
}
```

## Why Silence Detection?

1. **More Reliable** - Doesn't depend on log content, only log activity
2. **Universal** - Works regardless of log format or content
3. **Precise** - Activates exactly when Claude finishes, not during processing
4. **Simple** - Easier to understand and debug

## Comparison with Alternatives

| Approach | v5.0 (Keywords) | v5.1 (Silence) | v4.x (API Events) | v2.x (Window Title) |
|----------|---------------|--------------|------------------|----------------|
| Detects | Log keywords | Log activity | API events | Window title |
| Accuracy | Low | **High** | Medium | Low |
| Reliability | Low | **High** | Low | Low |
| Intrusiveness | Medium | **Low** | Low | **High** |
