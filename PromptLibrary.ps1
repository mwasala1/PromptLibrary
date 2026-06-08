<#
.SYNOPSIS
    A zero-dependency, high-performance local prompt management library for PowerShell 7+.
.DESCRIPTION
    Stores prompts as flat Markdown files with embedded JSON metadata blocks.
    Supports description-first interactive fuzzy searching (using fzf or Out-GridView),
    and programmatically injects variables before copying the final clean string to the clipboard.
.EXAMPLE
    . .\PromptLibrary.ps1
    pl -Name qa-triage -Variables @{ BatchSize = 10; TargetTier = 'Engineering' }
#>

# Initialize ANSI coloring fallback if running on older PowerShell versions without $PSStyle
if ($null -eq $global:PSStyle) {
    $global:PSStyle = [PSCustomObject]@{
        Reset = ""
        Foreground = [PSCustomObject]@{
            BrightGreen  = ""
            BrightCyan   = ""
            BrightYellow = ""
            DarkGray     = ""
            Red          = ""
            Cyan         = ""
        }
    }
}

# -----------------------------------------------------------------------------
# Configuration & Directory Initialization
# -----------------------------------------------------------------------------
$global:PromptLibraryPath = Join-Path $HOME ".config\prompts"

# Ensure target directory exists
if (-not (Test-Path $global:PromptLibraryPath)) {
    try {
        New-Item -ItemType Directory -Path $global:PromptLibraryPath -Force -ErrorAction Stop | Out-Null
    } catch {
        Write-Error "Failed to create prompt library directory at '$global:PromptLibraryPath': $_"
    }
}

# Seed sample prompt if directory is empty
$sampleFile = Join-Path $global:PromptLibraryPath "qa-triage.md"
if (-not (Test-Path $sampleFile)) {
    $sampleContent = @'
---
{
  "name": "qa-triage",
  "description": "Evaluates engineering escalation templates for data density and logic gaps.",
  "variables": {
    "BatchSize": 10,
    "TargetTier": "Engineering"
  }
}
---
You are an expert Support Operations QA Coach. Evaluate these {{BatchSize}} cases for routing to {{TargetTier}}...
'@
    try {
        [System.IO.File]::WriteAllText($sampleFile, $sampleContent)
    } catch {
        Write-Warning "Failed to seed sample prompt file: $_"
    }
}

# -----------------------------------------------------------------------------
# 1. Native JSON Split-Parser (Private Helper)
# -----------------------------------------------------------------------------
function Get-PromptParsedContent {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string]$FilePath
    )

    if (-not (Test-Path $FilePath)) {
        Write-Error "File not found: $FilePath"
        return $null
    }

    try {
        # Read the file as a single raw string
        $content = [System.IO.File]::ReadAllText($FilePath)
        
        # Regex to match JSON front-matter between '---' markers and extract the body
        # Matches beginning of file, opening ---, content, closing ---, and trailing body
        $pattern = '(?ms)^\s*---\s*\r?\n(.*?)\r?\n\s*---\s*\r?\n(.*)'
        if ($content -match $pattern) {
            $jsonText = $Matches[1]
            $bodyText = $Matches[2]

            # Parse JSON metadata
            $metadata = ConvertFrom-Json $jsonText -ErrorAction Stop
            
            # Default name to file name if name property is missing
            if (-not $metadata.name) {
                $metadata = $metadata | Add-Member -MemberType NoteProperty -Name "name" -Value ([System.IO.Path]::GetFileNameWithoutExtension($FilePath)) -PassThru
            }
            
            # Ensure variables property is initialized as a PSCustomObject
            if ($null -eq $metadata.variables) {
                $metadata = $metadata | Add-Member -MemberType NoteProperty -Name "variables" -Value ([PSCustomObject]@{}) -PassThru
            } elseif ($metadata.variables -is [System.Collections.IEnumerable] -and $metadata.variables -isnot [string] -and $metadata.variables -isnot [System.Management.Automation.PSCustomObject]) {
                $varsObject = [ordered]@{}
                foreach ($varName in $metadata.variables) {
                    if ($null -ne $varName -and $varName.ToString().Trim() -ne "") {
                        $varsObject[$varName.ToString()] = ""
                    }
                }
                $metadata.variables = [PSCustomObject]$varsObject
            } elseif ($metadata.variables -isnot [System.Management.Automation.PSCustomObject]) {
                $metadata.variables = [PSCustomObject]@{}
            }

            return [PSCustomObject]@{
                Metadata = $metadata
                Body     = $bodyText
                FilePath = $FilePath
            }
        } else {
            Write-Warning "File '$FilePath' does not match the prompt schema (missing '---' boundaries)."
            return $null
        }
    } catch {
        Write-Error "Failed to parse prompt file at '$FilePath'. Details: $_"
        return $null
    }
}

# -----------------------------------------------------------------------------
# 2. Quake-Optimized Discovery (Get-PromptList & Find-Prompt)
# -----------------------------------------------------------------------------
function Get-PromptList {
    [CmdletBinding()]
    param ()

    if (-not (Test-Path $global:PromptLibraryPath)) {
        return @()
    }

    $files = Get-ChildItem -Path $global:PromptLibraryPath -Filter *.md -File
    $prompts = [System.Collections.Generic.List[PSCustomObject]]::new()

    foreach ($file in $files) {
        $parsed = Get-PromptParsedContent -FilePath $file.FullName
        if ($null -ne $parsed) {
            $prompts.Add($parsed)
        }
    }

    return $prompts.ToArray()
}

function Find-Prompt {
    [CmdletBinding()]
    param ()

    $prompts = @(Get-PromptList)
    if ($prompts.Count -eq 0) {
        Write-Host "$($global:PSStyle.Foreground.BrightYellow)No valid prompts found in '$global:PromptLibraryPath'.$($global:PSStyle.Reset)"
        return $null
    }

    # 1. Try fzf fuzzy finder if available (Console CLI friendly, keeps focus in Quake panel)
    if (Get-Command fzf -ErrorAction SilentlyContinue) {
        # Format lines as a stable 3-column stream
        $lines = $prompts | ForEach-Object {
            # Strip newlines AND literal pipes to protect the delimiter boundary
            $flattenedBody = $_.Body -replace '\r?\n', ' ' -replace '\|', ' ' -replace '\s+', ' '
            
            # Replicate Description success: Merge the body directly into Column 3
            "$($_.FilePath)|$($_.Metadata.name.PadRight(25))|$($_.Metadata.description) -- $flattenedBody"
        }
        
        # Look: No --nth flag. Fzf searches everything inside the displayed columns (2 and 3)
        $selected = $lines | fzf -d "|" --with-nth=2,3 -e --header="Select Prompt (Esc to Cancel)" --reverse --height=40% --layout=reverse --bind="ctrl-up:preview-up,ctrl-down:preview-down" --preview 'powershell.exe -NoProfile -Command Get-Content -LiteralPath ''{1}'' -Raw' --preview-window=right:60%:wrap
        if ($selected) {
            # Field 2 (Index 1) is our clean, untouched prompt Name
            $selectedName = $selected.Split('|')[1].Trim()
            return $prompts | Where-Object { $_.Metadata.name -eq $selectedName }
        }
        return $null
    }

    # 2. Try Out-GridView fallback if available
    try {
        # Prepare list for Out-GridView
        $gridSource = $prompts | ForEach-Object {
            [PSCustomObject]@{
                Name        = $_.Metadata.name
                Description = $_.Metadata.description
                Variables   = ($_.Metadata.variables.PSObject.Properties.Name -join ', ')
            }
        }
        
        $selection = $gridSource | Out-GridView -Title "Select Prompt - PowerShell Prompt Library" -PassThru
        if ($selection) {
            return $prompts | Where-Object { $_.Metadata.name -eq $selection.Name }
        }
        return $null
    } catch {
        # 3. Simple CLI Menu fallback (safest catch-all)
        Write-Host "$($global:PSStyle.Foreground.BrightYellow)Out-GridView not available. Falling back to numeric selection:$($global:PSStyle.Reset)"
        for ($i = 0; $i -lt $prompts.Count; $i++) {
            Write-Host "[$i] $($prompts[$i].Metadata.name) - $($prompts[$i].Metadata.description)"
        }
        
        $choice = Read-Host "Select index"
        if ($choice -match '^\d+$') {
            $idx = [int]$choice
            if ($idx -ge 0 -and $idx -lt $prompts.Count) {
                return $prompts[$idx]
            }
        }
        return $null
    }
}

# -----------------------------------------------------------------------------
# 3. Library Management Suite (New-Prompt & Edit-Prompt)
# -----------------------------------------------------------------------------
function New-Prompt {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true, Position = 0)]
        [string]$Name
    )

    # Sanitize and ensure file extension
    $fileName = $Name
    if (-not $fileName.EndsWith(".md", [System.StringComparison]::OrdinalIgnoreCase)) {
        $fileName += ".md"
    }

    $filePath = Join-Path $global:PromptLibraryPath $fileName

    if (Test-Path $filePath) {
        Write-Warning "Prompt file already exists at: $filePath"
    } else {
        $stub = @"
---
{
  "name": "$Name",
  "description": "Describe the purpose of '$Name' here.",
  "variables": {}
}
---
Write your template body here...
"@
        try {
            [System.IO.File]::WriteAllText($filePath, $stub)
            Write-Host "$($global:PSStyle.Foreground.BrightGreen)Created new prompt template stub: $filePath$($global:PSStyle.Reset)"
        } catch {
            Write-Error "Failed to create prompt file: $_"
            return
        }
    }

    # Open file instantly inside text editor
    Write-Host "$($global:PSStyle.Foreground.Cyan)Opening '$Name' for editing...$($global:PSStyle.Reset)"
    if ($env:EDITOR) {
        Start-Process -FilePath $env:EDITOR -ArgumentList "`"$filePath`"" -NoNewWindow
    } elseif (Get-Command code -ErrorAction SilentlyContinue) {
        Start-Process -FilePath "code" -ArgumentList "`"$filePath`"" -NoNewWindow
    } else {
        Start-Process -FilePath "notepad.exe" -ArgumentList "`"$filePath`""
    }
}

function Edit-Prompt {
    [CmdletBinding()]
    param ()

    $selected = Find-Prompt
    if ($null -ne $selected) {
        $filePath = $selected.FilePath
        $name = $selected.Metadata.name
        
        Write-Host "$($global:PSStyle.Foreground.Cyan)Opening '$name' for editing...$($global:PSStyle.Reset)"
        if ($env:EDITOR) {
            Start-Process -FilePath $env:EDITOR -ArgumentList "`"$filePath`"" -NoNewWindow
        } elseif (Get-Command code -ErrorAction SilentlyContinue) {
            Start-Process -FilePath "code" -ArgumentList "`"$filePath`"" -NoNewWindow
        } else {
            Start-Process -FilePath "notepad.exe" -ArgumentList "`"$filePath`""
        }
    } else {
        Write-Host "$($global:PSStyle.Foreground.BrightYellow)No prompt selected to edit.$($global:PSStyle.Reset)"
    }
}

# -----------------------------------------------------------------------------
# 4. Execution & Inline Parameter Processing (Invoke-Prompt)
# -----------------------------------------------------------------------------
function Invoke-Prompt {
    [CmdletBinding(DefaultParameterSetName = "Execute")]
    param (
        [Parameter(Position = 0, Mandatory = $false, ParameterSetName = "Execute")]
        [string]$Name,

        [Parameter(Position = 1, Mandatory = $false, ValueFromPipeline = $true, ParameterSetName = "Execute")]
        [hashtable]$Variables,

        [Parameter(Mandatory = $true, ParameterSetName = "New")]
        [string]$New,

        [Parameter(Mandatory = $true, ParameterSetName = "Edit")]
        [switch]$Edit
    )

    # Route based on ParameterSet
    if ($PSCmdlet.ParameterSetName -eq "New") {
        New-Prompt -Name $New
        return
    }

    if ($PSCmdlet.ParameterSetName -eq "Edit") {
        Edit-Prompt
        return
    }

    $targetPrompt = $null

    # Locate the target prompt
    if ([string]::IsNullOrEmpty($Name)) {
        # Interactive selection
        $targetPrompt = Find-Prompt
        if ($null -eq $targetPrompt) {
            Write-Host "$($global:PSStyle.Foreground.Red)Execution cancelled.$($global:PSStyle.Reset)"
            return
        }
    } else {
        # Named lookup
        $prompts = @(Get-PromptList)
        # Match by name or file basename
        $targetPrompt = $prompts | Where-Object { 
            $_.Metadata.name -ieq $Name -or 
            [System.IO.Path]::GetFileNameWithoutExtension($_.FilePath) -ieq $Name 
        } | Select-Object -First 1

        if ($null -eq $targetPrompt) {
            Write-Error "Prompt '$Name' not found in library directory: $global:PromptLibraryPath"
            return
        }
    }

    $meta = $targetPrompt.Metadata
    $body = $targetPrompt.Body

    # Combine provided variables
    $resolvedVars = [ordered]@{}
    if ($Variables) {
        foreach ($key in $Variables.Keys) {
            $resolvedVars[$key.ToString()] = $Variables[$key]
        }
    }

    # Identify declared variables from the variables JSON object and match defaults
    $declaredVars = @{}
    if ($null -ne $meta.variables) {
        foreach ($prop in $meta.variables.PSObject.Properties) {
            $declaredVars[$prop.Name] = $prop.Value
        }
    }

    # Identify which variables are missing from the passed -Variables hashtable
    $missingVars = [ordered]@{}
    foreach ($varName in $declaredVars.Keys) {
        $found = $false
        foreach ($k in $resolvedVars.Keys) {
            if ($k -ieq $varName) {
                $found = $true
                break
            }
        }
        if (-not $found) {
            $missingVars[$varName] = $declaredVars[$varName]
        }
    }

    # Query missing variables interactively
    if ($missingVars.Count -gt 0) {
        Write-Host "$($global:PSStyle.Foreground.Cyan)$([char]0x2500)$([char]0x2500) Prompt: $($meta.name) $([char]0x2500)$([char]0x2500)$($global:PSStyle.Reset)"
        if ($meta.description) {
            Write-Host "$($global:PSStyle.Foreground.DarkGray)$($meta.description)$($global:PSStyle.Reset)"
        }
        Write-Host "$($global:PSStyle.Foreground.BrightYellow)Please provide values for required variables:$($global:PSStyle.Reset)"
        
        foreach ($missingVar in $missingVars.Keys) {
            $defaultVal = $missingVars[$missingVar]
            $hasDefault = $null -ne $defaultVal -and $defaultVal.ToString().Trim() -ne ""
            
            # 1. Automated Harvesting Mode (No prompt, silent background extraction)
            if ($hasDefault -and $defaultVal.ToString().Trim() -ieq "@CLIPBOARD") {
                try {
                    $clipVal = Get-Clipboard -Raw -ErrorAction Stop
                    $resolvedVars[$missingVar] = $clipVal
                    Write-Host "$([char]0x2713) Auto-harvested clipboard for '${missingVar}'" -ForegroundColor Green
                    continue
                } catch {
                    Write-Warning "Failed to harvest clipboard for '${missingVar}'. Falling back to manual input."
                }
            }
            
            # Determine execution track by evaluating suffix pattern
            $isClipType = $missingVar -match '(_clip|_log|_block|_lines)$'
            
            if ($isClipType) {
                # 2. Block Data Dump Mode (Empty-Enter pulls heavy multi-line payloads)
                Write-Host "? ${missingVar} [Copy data to clipboard, then press ENTER to pull]:" -ForegroundColor Cyan
                $userInput = Read-Host
                
                if ([string]::IsNullOrEmpty($userInput)) {
                    try {
                        $resolvedVars[$missingVar] = Get-Clipboard -Raw -ErrorAction Stop
                        Write-Host "$([char]0x2713) Successfully pulled data block from clipboard." -ForegroundColor Green
                    } catch {
                        Write-Warning "Clipboard empty or inaccessible. Resolving to empty string."
                        $resolvedVars[$missingVar] = ""
                    }
                } else {
                    $resolvedVars[$missingVar] = $userInput
                }
            } else {
                # 3. Standard Inline Variable Mode (Single Enter submission with text overrides)
                if ($hasDefault) {
                    Write-Host "? ${missingVar} [${defaultVal}]:" -ForegroundColor Cyan
                } else {
                    Write-Host "? ${missingVar}:" -ForegroundColor Cyan
                }
                
                $userInput = Read-Host
                
                # Intercept token shortcut strings explicitly
                if ($userInput -ieq "@clipboard" -or $userInput -ieq "@c") {
                    try {
                        $resolvedVars[$missingVar] = Get-Clipboard -Raw -ErrorAction Stop
                        Write-Host "$([char]0x2713) Dynamically pulled clipboard into '${missingVar}'" -ForegroundColor Green
                    } catch {
                        Write-Warning "Clipboard empty or inaccessible. Resolving to empty string."
                        $resolvedVars[$missingVar] = ""
                    }
                } elseif ([string]::IsNullOrEmpty($userInput)) {
                    $resolvedVars[$missingVar] = if ($hasDefault) { $defaultVal } else { "" }
                } else {
                    $resolvedVars[$missingVar] = $userInput
                }
            }
        }
        Write-Host ""
    }

    # Perform inline parameter substitution (case-insensitive, matches optional spaces e.g. {{Var}} or {{ Var }})
    $resolvedBody = $body
    foreach ($key in $resolvedVars.Keys) {
        $val = $resolvedVars[$key]
        if ($null -eq $val) {
            $val = ""
        }
        # Escape potential Regex replacement control characters in value (specifically '$')
        $safeVal = $val.ToString().Replace('$', '$$')
        
        # Regex matches double curly braces enclosing the variable name, allowing leading/trailing spaces
        $escapedKey = [Regex]::Escape($key)
        $pattern = "\{\{\s*$escapedKey\s*\}\}"
        $resolvedBody = [Regex]::Replace($resolvedBody, $pattern, $safeVal, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
    }

    # Trim leading/trailing whitespace and newlines for a clean clipboard payload
    $resolvedBody = $resolvedBody.Trim()

    # Copy to clipboard
    try {
        Set-Clipboard -Value $resolvedBody -ErrorAction Stop
        
        # Visual confirmation indicator
        Write-Host "$($global:PSStyle.Foreground.BrightGreen)$([char]0x2728) Success! Prompt '$($meta.name)' has been copied to the clipboard.$($global:PSStyle.Reset)"
        
        # Output clean preview of the template (truncated to 5 lines if it is longer)
        $previewLines = $resolvedBody -split '\r?\n'
        $previewText = if ($previewLines.Count -gt 5) {
            ($previewLines[0..4] -join "`n") + "`n$($global:PSStyle.Foreground.DarkGray)... (truncated preview) ...$($global:PSStyle.Reset)"
        } else {
            $resolvedBody
        }
        
        Write-Host "$($global:PSStyle.Foreground.DarkGray)--------------------------------------------------$($global:PSStyle.Reset)"
        Write-Host $previewText
        Write-Host "$($global:PSStyle.Foreground.DarkGray)--------------------------------------------------$($global:PSStyle.Reset)"
    } catch {
        Write-Error "Failed to copy resolved prompt to the clipboard. Details: $_"
    }
}

# -----------------------------------------------------------------------------
# 5. Short Shell Alias & Argument Completer Export
# -----------------------------------------------------------------------------
# Export short shell alias 'pl' pointing directly to 'Invoke-Prompt'
# Set -Force to overwrite any existing alias in the user's active session.
Set-Alias -Name pl -Value Invoke-Prompt -Force -Option AllScope

# Register dynamic tab-completion for prompt Name parameter
if (Get-Command Register-ArgumentCompleter -ErrorAction SilentlyContinue) {
    Register-ArgumentCompleter -CommandName @("pl", "Invoke-Prompt") -ParameterName "Name" -ScriptBlock {
        param($commandName, $parameterName, $wordToComplete, $commandAst, $fakeBoundParameters)
        
        if (Test-Path $global:PromptLibraryPath) {
            $files = Get-ChildItem -Path $global:PromptLibraryPath -Filter *.md -File
            foreach ($file in $files) {
                $name = $file.BaseName
                if ($name -like "$wordToComplete*") {
                    $completionText = if ($name -match '[^a-zA-Z0-9_\-]') { 
                        "'$($name.Replace("'", "''"))'" 
                    } else { 
                        $name 
                    }
                    [System.Management.Automation.CompletionResult]::new($completionText, $name, [System.Management.Automation.CompletionResultType]::ParameterValue, $name)
                }
            }
        }
    }
}
