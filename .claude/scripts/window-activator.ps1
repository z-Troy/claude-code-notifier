<#
.SYNOPSIS
    Intelligent Window Activation - Automatically activates development windows
.DESCRIPTION
    Supports VS Code, Windows Terminal, Visual Studio, and more
    Uses smart activation logic to only switch when needed
#>

param(
    [Parameter(Mandatory=$false)]
    [ValidateSet('VSCode', 'Terminal', 'VisualStudio', 'Auto')]
    [string]$PreferredWindow = 'Auto',

    [Parameter(Mandatory=$false)]
    [switch]$ForceActivate,

    [Parameter(Mandatory=$false)]
    [string]$LogPath = "$env:USERPROFILE\.claude\logs\window-activator.log"
)

# Script directory
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path

# Import utility functions if available
$UtilsPath = Join-Path $ScriptDir "utils"
$WindowDetectionPath = Join-Path $UtilsPath "window-detection.ps1"
$LoggerPath = Join-Path $UtilsPath "logger.ps1"

if (Test-Path $WindowDetectionPath) {
    . $WindowDetectionPath
}

if (Test-Path $LoggerPath) {
    . $LoggerPath
} else {
    # Define simple logging function if logger.ps1 not available
    function Write-Log {
        param(
            [Parameter(Mandatory=$true)]
            [string]$Message,

            [Parameter(Mandatory=$false)]
            [ValidateSet('Info', 'Warning', 'Error')]
            [string]$Level = 'Info'
        )

        $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        $logEntry = "[$timestamp] [$Level] $Message"

        $logDir = Split-Path -Path $LogPath -Parent
        if (-not (Test-Path -Path $logDir)) {
            New-Item -ItemType Directory -Path $logDir -Force | Out-Null
        }

        Add-Content -Path $LogPath -Value $logEntry -ErrorAction SilentlyContinue
    }
}

# Import Windows API definitions
try {
    Add-Type -TypeDefinition @"
        using System;
        using System.Runtime.InteropServices;

        public class Win32API {
            [DllImport("user32.dll")]
            public static extern IntPtr GetForegroundWindow();

            [DllImport("user32.dll")]
            public static extern int GetWindowThreadProcessId(IntPtr hWnd, IntPtr ProcessId);

            [DllImport("user32.dll")]
            public static extern bool SetForegroundWindow(IntPtr hWnd);

            [DllImport("user32.dll")]
            public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);

            [DllImport("user32.dll")]
            public static extern bool IsIconic(IntPtr hWnd);

            [DllImport("user32.dll")]
            public static extern IntPtr GetWindowTextLength(IntPtr hWnd);

            [DllImport("user32.dll")]
            public static extern IntPtr GetWindowText(IntPtr hWnd, System.Text.StringBuilder text, int count);

            public static void ForceActivateWindow(IntPtr hWnd) {
                if (IsIconic(hWnd)) {
                    ShowWindow(hWnd, 9); // SW_RESTORE
                }
                SetForegroundWindow(hWnd);
            }

            public static string GetWindowTitle(IntPtr hWnd) {
                int length = GetWindowTextLength(hWnd);
                if (length == 0) return string.Empty;

                System.Text.StringBuilder builder = new System.Text.StringBuilder(length + 1);
                GetWindowText(hWnd, builder, builder.Capacity);
                return builder.ToString();
            }
        }
"@
} catch {
    Write-Log "ERROR: Failed to import Windows API - $_" -Level Error
}

function Get-CurrentForegroundWindow {
    <#
    .DESCRIPTION
        Get current foreground window information
    #>
    try {
        $hwnd = [Win32API]::GetForegroundWindow()
        if ($hwnd -eq [IntPtr]::Zero) {
            return $null
        }

        $processId = [IntPtr]::Zero
        [Win32API]::GetWindowThreadProcessId($hwnd, $processId)

        $process = Get-Process -Id $processId.ToInt32() -ErrorAction SilentlyContinue
        if (-not $process) {
            return $null
        }

        $windowTitle = [Win32API]::GetWindowTitle($hwnd)
        $isDevWindow = Test-IsDevWindow -Process $process

        return @{
            Handle = $hwnd
            ProcessName = $process.ProcessName
            MainWindowTitle = $windowTitle
            IsDevWindow = $isDevWindow
        }
    }
    catch {
        Write-Log "ERROR: Failed to get foreground window - $_" -Level Error
        return $null
    }
}

function Test-IsDevWindow {
    <#
    .DESCRIPTION
        Determine if window is a development window
    #>
    param([System.Diagnostics.Process]$Process)

    $devPatterns = @(
        'Code',              # VS Code
        'WindowsTerminal',   # Windows Terminal
        'OpenConsole',       # Windows Terminal (ConHost)
        'devenv',            # Visual Studio
        'powershell_ise',    # PowerShell ISE
        'pwsh'               # PowerShell Core
    )

    foreach ($pattern in $devPatterns) {
        if ($Process.ProcessName -like "*$pattern*") {
            return $true
        }
    }

    return $false
}

function Get-AvailableDevWindows {
    <#
    .DESCRIPTION
        Get all available development windows, sorted by priority
    #>
    $windows = @()

    try {
        # Get all processes at once for better performance
        $allProcesses = Get-Process -ErrorAction SilentlyContinue

        # Find VS Code
        $vscode = $allProcesses | Where-Object {
            $_.ProcessName -eq "Code" -and $_.MainWindowTitle -ne ""
        } | Select-Object -First 1

        if ($vscode) {
            $windows += [PSCustomObject]@{
                Name = "VS Code"
                ProcessName = "Code"
                Handle = $vscode.MainWindowHandle
                Priority = 1
            }
        }

        # Find Windows Terminal
        $terminal = $allProcesses | Where-Object {
            $_.ProcessName -eq "WindowsTerminal" -and $_.MainWindowTitle -ne ""
        } | Select-Object -First 1

        if ($terminal) {
            $windows += [PSCustomObject]@{
                Name = "Windows Terminal"
                ProcessName = "WindowsTerminal"
                Handle = $terminal.MainWindowHandle
                Priority = 2
            }
        }

        # Find Visual Studio
        $vs = $allProcesses | Where-Object {
            $_.ProcessName -eq "devenv" -and $_.MainWindowTitle -ne ""
        } | Select-Object -First 1

        if ($vs) {
            $windows += [PSCustomObject]@{
                Name = "Visual Studio"
                ProcessName = "devenv"
                Handle = $vs.MainWindowHandle
                Priority = 3
            }
        }

        # Find PowerShell ISE (optional)
        $psise = $allProcesses | Where-Object {
            $_.ProcessName -eq "powershell_ise" -and $_.MainWindowTitle -ne ""
        } | Select-Object -First 1

        if ($psise) {
            $windows += [PSCustomObject]@{
                Name = "PowerShell ISE"
                ProcessName = "powershell_ise"
                Handle = $psise.MainWindowHandle
                Priority = 4
            }
        }
    }
    catch {
        Write-Log "ERROR: Failed to find available windows - $_" -Level Error
    }

    return $windows | Sort-Object Priority
}

function Invoke-WindowActivation {
    <#
    .DESCRIPTION
        Activate specified window
    #>
    param([IntPtr]$Handle)

    try {
        if ($Handle -eq [IntPtr]::Zero) {
            Write-Log "WARNING: Invalid window handle" -Level Warning
            return $false
        }

        # Check if window is minimized
        $isMinimized = [Win32API]::IsIconic($Handle)

        if ($isMinimized) {
            # Restore window first
            [Win32API]::ShowWindow($Handle, 9) | Out-Null
            Start-Sleep -Milliseconds 100
        }

        # Activate window
        $result = [Win32API]::SetForegroundWindow($Handle)

        if ($result) {
            Write-Log "Successfully activated window"
            return $true
        } else {
            Write-Log "WARNING: SetForegroundWindow returned false, might need permissions" -Level Warning

            # Fallback: Use ShowWindow to restore
            [Win32API]::ShowWindow($Handle, 1) | Out-Null
            Start-Sleep -Milliseconds 100
            $result = [Win32API]::SetForegroundWindow($Handle)

            return $result
        }
    }
    catch {
        Write-Log "ERROR: Failed to activate window - $_" -Level Error
        return $false
    }
}

function Start-WindowActivation {
    <#
    .DESCRIPTION
        Execute smart activation logic
    #>
    Write-Log "=== Window Activation Started ==="

    # 1. Get current foreground window
    $currentWindow = Get-CurrentForegroundWindow

    if ($currentWindow) {
        Write-Log "Current active window: $($currentWindow.ProcessName) - $($currentWindow.MainWindowTitle)"

        # If already in dev window and not forced, skip
        if ($currentWindow.ProcessName -eq "Code" -and -not $ForceActivate) {
            Write-Log "Already in dev window, skipping activation"
            return
        }
    } else {
        Write-Log "Unable to get current window information"
    }

    # 2. Get available dev windows
    $availableWindows = Get-AvailableDevWindows

    if ($availableWindows.Count -eq 0) {
        Write-Log "WARNING: No available dev windows found" -Level Warning
        return
    }

    Write-Log "Found $($availableWindows.Count) available dev windows: $($availableWindows.Name -join ', ')"

    # 3. Select target window
    $targetWindow = $null

    if ($PreferredWindow -ne 'Auto') {
        # User specified preferred window
        switch ($PreferredWindow) {
            'VSCode' {
                $targetWindow = $availableWindows | Where-Object { $_.ProcessName -eq 'Code' }
            }
            'Terminal' {
                $targetWindow = $availableWindows | Where-Object { $_.ProcessName -eq 'WindowsTerminal' }
            }
            'VisualStudio' {
                $targetWindow = $availableWindows | Where-Object { $_.ProcessName -eq 'devenv' }
            }
        }

        if (-not $targetWindow) {
            Write-Log "WARNING: Preferred window ($PreferredWindow) not found, using default priority" -Level Warning
            $targetWindow = $availableWindows | Select-Object -First 1
        }
    } else {
        # Auto select highest priority window
        $targetWindow = $availableWindows | Select-Object -First 1
    }

    # 4. Activate target window
    Write-Log "Activating window: $($targetWindow.Name)"
    $result = Invoke-WindowActivation -Handle $targetWindow.Handle

    if ($result) {
        Write-Log "=== Window Activation Successful ==="
    } else {
        Write-Log "=== Window Activation Failed ===" -Level Error
    }
}

# Execute main logic
try {
    Start-WindowActivation
}
catch {
    Write-Log "ERROR: Exception during window activation - $_" -Level Error
}
