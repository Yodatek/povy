# povy banner on Windows, as the bash engine draws it: what is installed, what does
# not work right now and how loaded the machine is. interactive.ps1 shows it in each
# new interactive session, inside that session, so it only makes cheap checks: no
# yq, no network. povy doctor makes the thorough ones.
#
# The full layout needs Unicode and at least 80 columns; otherwise, or when the output
# is not a terminal, the banner fits on a few lines.
#
# With --auto, as interactive.ps1 calls it, it stays quiet where a banner gets in the
# way. Whatever it finds, it shows what it can: a banner must not break a shell.

$script:PovyBannerWidth = 75

# The word POVY in six rows, padded to the widest when drawn.
$script:PovyBannerLogo = @(
    '██████╗  ██████╗ ██╗   ██╗██╗   ██╗'
    '██╔══██╗██╔═══██╗██║   ██║╚██╗ ██╔╝'
    '██████╔╝██║   ██║██║   ██║ ╚████╔╝'
    '██╔═══╝ ██║   ██║╚██╗ ██╔╝  ╚██╔╝'
    '██║     ╚██████╔╝ ╚████╔╝    ██║'
    '╚═╝      ╚═════╝   ╚═══╝     ╚═╝'
)

# IDE terminals, agents and dumb terminals get no banner, unless POVY_BANNER=1.
function Test-PovyBannerQuiet {
    if ($env:POVY_BANNER -eq '0') { return $true }
    if ($env:POVY_BANNER -eq '1') { return $false }
    if ($env:TERM -eq 'dumb' -or $env:CLAUDECODE -or $env:INSIDE_EMACS) { return $true }
    if ($env:TERM_PROGRAM -in @('vscode', 'zed')) { return $true }
    return "$env:TERMINAL_EMULATOR".StartsWith('JetBrains')
}

# What the output can show. Colours in a terminal, or with CLICOLOR_FORCE=1, never
# with NO_COLOR. Unicode as the locale says, when one is set, as in the bash engine.
# Without one, as usual on Windows, a Windows terminal shows Unicode through
# PowerShell, and a redirected output has it with a UTF-8 console encoding.
function Get-PovyBannerOutput {
    $terminal = -not [Console]::IsOutputRedirected
    $forced = $env:CLICOLOR_FORCE -and $env:CLICOLOR_FORCE -ne '0'
    $locale = @($env:LC_ALL, $env:LC_CTYPE, $env:LANG) | Where-Object { $_ } | Select-Object -First 1
    $unicode = if ($locale) {
        "$locale" -match 'utf-?8'
    } else {
        $IsWindows -and ($terminal -or [Console]::OutputEncoding.CodePage -eq 65001)
    }
    $columns = 0
    if ($terminal) {
        try { $columns = [Console]::WindowWidth } catch { $columns = 0 }
    } elseif (-not [int]::TryParse("$env:COLUMNS", [ref]$columns)) {
        $columns = 0
    }
    return [pscustomobject]@{ Color = (-not $env:NO_COLOR -and ($terminal -or $forced)); Unicode = $unicode; Columns = $columns }
}

# A Tokyo Night colour: true colour when the terminal says it has it, as Windows
# Terminal does through WT_SESSION, else the nearest of the 256.
function Get-PovyBannerRgb([string]$Hex, [int]$Nearest) {
    if ($env:COLORTERM -in @('truecolor', '24bit') -or $env:WT_SESSION) {
        $red, $green, $blue = 0, 2, 4 | ForEach-Object { [Convert]::ToInt32($Hex.Substring($_, 2), 16) }
        return "`e[38;2;$red;$green;${blue}m"
    }
    return "`e[38;5;${Nearest}m"
}

function New-PovyBannerStyle([bool]$Color, [bool]$Unicode, [int]$Columns) {
    $style = @{
        Bold = ''; Dim = ''; Off = ''; Ok = ''; Warn = ''; Fail = ''; Fg = ''; Frame = ''; Tree = ''
        HostName = ''; System = ''; Tools = ''; Health = ''; Logo = @()
        Icon = '*'; Sep = '-'; MarkOk = 'ok'; MarkWarn = '!'; MarkFail = 'x'
        Full = ($Unicode -and $Columns -ge 80)
    }
    if ($Color) {
        $style.Bold = "`e[1m"; $style.Dim = "`e[2m"; $style.Off = "`e[0m"
        $style.Ok = Get-PovyBannerRgb '9ece6a' 149
        $style.Warn = Get-PovyBannerRgb 'e0af68' 179
        $style.Fail = Get-PovyBannerRgb 'f7768e' 210
        $style.Fg = Get-PovyBannerRgb 'c0caf5' 189
        $style.Frame = Get-PovyBannerRgb '7aa2f7' 111
        $style.Tree = Get-PovyBannerRgb '565f89' 60
        $style.HostName = Get-PovyBannerRgb '73daca' 79
        $style.System = Get-PovyBannerRgb '7dcfff' 117
        $style.Tools = Get-PovyBannerRgb 'bb9af7' 141
        $style.Health = $style.Warn
        $style.Logo = @(
            (Get-PovyBannerRgb 'bb9af7' 141), (Get-PovyBannerRgb 'a8a5f7' 141), (Get-PovyBannerRgb '94aef7' 147),
            (Get-PovyBannerRgb '7aa2f7' 111), (Get-PovyBannerRgb '7cbbfb' 111), (Get-PovyBannerRgb '7dcfff' 117)
        )
    }
    if ($Unicode) {
        $style.Icon = '⛺'; $style.Sep = '·'; $style.MarkOk = '✓'; $style.MarkFail = '✗'
    }
    return $style
}

# A size in GB, as the bash banner shows it: a decimal below 10 GB.
function Format-PovyBannerSize([double]$Bytes) {
    $format = if ($Bytes -ge 10GB) { 'F0' } else { 'F1' }
    return ($Bytes / 1GB).ToString($format, [Globalization.CultureInfo]::InvariantCulture)
}

function ConvertTo-PovyBannerUsage([double]$Used, [double]$Total) {
    if ($Total -le 0) { return $null }
    return [pscustomobject]@{
        Pct = [int][Math]::Floor($Used * 100 / $Total + 0.5)
        Used = Format-PovyBannerSize $Used
        Total = Format-PovyBannerSize $Total
    }
}

# The load of the machine. Windows has no load average: the CPU is the load that
# Windows keeps for the last second. CIM costs a little at each new terminal, which a
# banner accepts. Elsewhere, where the bash engine shows the banner, only the disk.
function Get-PovyBannerMetric {
    $metric = [pscustomobject]@{ Cpu = $null; Ram = $null; Disk = $null; DiskFull = $false }
    if ($IsWindows) {
        try {
            $load = (Get-CimInstance -ClassName Win32_Processor -Property LoadPercentage -ErrorAction Stop |
                    Measure-Object -Property LoadPercentage -Average).Average
            if ($null -ne $load) { $metric.Cpu = [Math]::Min(100, [int][Math]::Round($load)) }
        } catch {
            $metric.Cpu = $null
        }
        try {
            $os = Get-CimInstance -ClassName Win32_OperatingSystem -Property TotalVisibleMemorySize, FreePhysicalMemory -ErrorAction Stop
            $metric.Ram = ConvertTo-PovyBannerUsage (($os.TotalVisibleMemorySize - $os.FreePhysicalMemory) * 1KB) ($os.TotalVisibleMemorySize * 1KB)
        } catch {
            $metric.Ram = $null
        }
    }
    try {
        $drive = [System.IO.DriveInfo]::new([System.IO.Path]::GetPathRoot($script:PovyHome))
        $metric.Disk = ConvertTo-PovyBannerUsage ($drive.TotalSize - $drive.TotalFreeSpace) $drive.TotalSize
    } catch {
        $metric.Disk = $null
    }
    $metric.DiskFull = $null -ne $metric.Disk -and $metric.Disk.Pct -ge 90
    return $metric
}

# temurin-21.0.13+100000002.0.LTS shows as 21.0.13, as in the bash engine.
function ConvertTo-PovyShortVersion([string]$Version) {
    if ($Version -cmatch '^[A-Za-z][A-Za-z-]*-([0-9].*)$') { $Version = $Matches[1] }
    return $Version.Split('+')[0]
}

# One mise call gives both the tools and, in its warnings, those not installed.
# Versions of mise word that warning differently, so any tool@version that a warning
# about a missing tool names is kept. yq is left out: povy declares it for itself.
function Get-PovyBannerTool {
    $result = [pscustomobject]@{ NoMise = $false; Tools = @(); Missing = @() }
    if (-not (Get-PovyMise)) {
        $result.NoMise = $true
        return $result
    }
    $tools = [System.Collections.Generic.List[object]]::new()
    $missing = [System.Collections.Generic.List[string]]::new()
    foreach ($item in @(Invoke-PovyMise current 2>&1)) {
        $line = ("$item" -replace "`e\[[0-9;]*m", '').Trim()
        if ($line -match '^mise .*(missing|not installed)') {
            foreach ($word in $line -split '\s+') {
                $word = $word.TrimEnd(',', ':', ';', '.')
                if ($word -match '^.+@.+$') { $missing.Add($word) }
            }
            continue
        }
        if (-not $line -or $line.StartsWith('mise ')) { continue }
        $parts = @($line -split '\s+')
        if ($parts.Count -lt 2 -or $parts[0] -ceq 'yq') { continue }
        $versions = @($parts | Select-Object -Skip 1 | ForEach-Object { ConvertTo-PovyShortVersion $_ })
        $tools.Add([pscustomobject]@{ Name = $parts[0]; First = $versions[0]; Others = @($versions | Select-Object -Skip 1) })
    }
    $result.Tools = $tools.ToArray()
    $result.Missing = $missing.ToArray()
    return $result
}

# The deepest context that holds the current location, from the file that apply
# leaves, or else the name of the default profile.
function Get-PovyBannerPlace {
    $place = [pscustomobject]@{ Kind = 'profile'; Name = ''; Applied = $false }
    $file = Get-PovyAppliedFile
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { return $place }
    $place.Applied = $true
    $comparison = if ($IsWindows) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal }
    $location = Get-Location
    $here = ''
    if ($location.Provider.Name -eq 'FileSystem') {
        $here = $location.ProviderPath.TrimEnd('\', '/') + [System.IO.Path]::DirectorySeparatorChar
    }
    $url = ''
    $best = 0
    foreach ($line in [System.IO.File]::ReadAllLines($file)) {
        $parts = $line.Split("`t")
        if ($parts.Count -ge 2 -and $parts[0] -ceq 'profile') {
            $url = $parts[1]
        } elseif ($here -and $parts.Count -ge 3 -and $parts[0] -ceq 'context' -and $parts[2]) {
            $prefix = (Get-PovyContextPath $parts[2]) + [System.IO.Path]::DirectorySeparatorChar
            if ($prefix.Length -gt $best -and $here.StartsWith($prefix, $comparison)) {
                $best = $prefix.Length
                $place.Kind = 'context'
                $place.Name = $parts[1]
            }
        }
    }
    if ($place.Kind -ceq 'profile' -and $url) {
        $place.Name = @(($url.TrimEnd('/') -replace '\.git$', '') -split '[/:]')[-1]
    }
    return $place
}

# The colour of a percentage: the given one, then yellow from 75% and red from 90%.
function Get-PovyBannerTint($Style, [int]$Pct, [string]$Base = '') {
    if ($Pct -ge 90) { return $Style.Fail }
    if ($Pct -ge 75) { return $Style.Warn }
    return $Base
}

# One framed row: the text, already coloured, centred on its visible width.
function Format-PovyBannerRow($Style, [string]$Text, [int]$Width) {
    $left = [int][Math]::Floor(($script:PovyBannerWidth - $Width) / 2)
    $right = $script:PovyBannerWidth - $Width - $left
    return "  $($Style.Frame)│$($Style.Off)$(' ' * $left)$Text$(' ' * $right)$($Style.Frame)│$($Style.Off)"
}

function Add-PovyBannerFrame($Lines, $Style, $Place, [string]$User, [string]$HostName) {
    $s = $Style
    $Lines.Add("  $($s.Frame)╭$('─' * $script:PovyBannerWidth)╮$($s.Off)")
    $Lines.Add((Format-PovyBannerRow $s '' 0))
    # Every row padded to the widest, so that the art stays aligned once centred.
    $logoWidth = ($script:PovyBannerLogo | Measure-Object -Property Length -Maximum).Maximum
    for ($i = 0; $i -lt $script:PovyBannerLogo.Count; $i++) {
        $color = if ($i -lt $s.Logo.Count) { $s.Logo[$i] } else { '' }
        $Lines.Add((Format-PovyBannerRow $s "$($s.Bold)$color$($script:PovyBannerLogo[$i].PadRight($logoWidth))$($s.Off)" $logoWidth))
    }
    $Lines.Add((Format-PovyBannerRow $s '' 0))
    # Long names must not push the frame: the profile goes first, then the host is cut.
    $room = $script:PovyBannerWidth - 4
    $name = $Place.Name
    if ($User.Length + 1 + $HostName.Length + 3 + $name.Length -gt $room) { $name = '' }
    if ($User.Length + 1 + $HostName.Length -gt $room) {
        $HostName = $HostName.Substring(0, [Math]::Max(0, $room - $User.Length - 2)) + '…'
    }
    $text = "$($s.Bold)$($s.Fg)$User$($s.Off)$($s.HostName)@$HostName$($s.Off)"
    $width = $User.Length + 1 + $HostName.Length
    if ($name) {
        $text += " $($s.Tree)$($s.Sep)$($s.Off) $($s.System)$name$($s.Off)"
        $width += 3 + $name.Length
    }
    $Lines.Add((Format-PovyBannerRow $s $text $width))
    $date = Get-Date -Format 'dddd dd MMMM HH:mm'
    $Lines.Add((Format-PovyBannerRow $s "$($s.Tree)$date$($s.Off)" $date.Length))
    $Lines.Add((Format-PovyBannerRow $s '' 0))
    $Lines.Add("  $($s.Frame)╰$('─' * $script:PovyBannerWidth)╯$($s.Off)")
}

# A 20-cell gauge, green, then yellow from 75% and red from 90%.
function Format-PovyBannerGauge($Style, [string]$Label, [int]$Pct, [string]$Detail) {
    $s = $Style
    $filled = [int][Math]::Floor(($Pct * 20 + 50) / 100)
    $color = Get-PovyBannerTint $s $Pct $s.Ok
    return "  $($s.Tree)│$($s.Off)  $($s.Fg)$($Label.PadRight(5))$($s.Off) $color$('█' * $filled)$($s.Off)" +
        "$($s.Tree)$('░' * (20 - $filled))$($s.Off) $($s.Bold)$color$("$Pct".PadLeft(3))%$($s.Off)  $($s.Dim)$Detail$($s.Off)"
}

function Add-PovyBannerSystemSection($Lines, $Style, $Metric) {
    $s = $Style
    $Lines.Add("  $($s.Tree)╭─$($s.Off) $($s.Bold)$($s.System)system$($s.Off)")
    if ($null -ne $Metric.Cpu) { $Lines.Add((Format-PovyBannerGauge $s 'cpu' $Metric.Cpu '')) }
    if ($Metric.Ram) { $Lines.Add((Format-PovyBannerGauge $s 'ram' $Metric.Ram.Pct "$($Metric.Ram.Used)/$($Metric.Ram.Total)G")) }
    if ($Metric.Disk) { $Lines.Add((Format-PovyBannerGauge $s 'disk' $Metric.Disk.Pct "$($Metric.Disk.Used)/$($Metric.Disk.Total)G")) }
}

# Two tools per row when they fit in half the frame, one otherwise.
function Add-PovyBannerToolSection($Lines, $Style, $Tools) {
    if (@($Tools).Count -eq 0) { return }
    $s = $Style
    $width = (@($Tools) | ForEach-Object { $_.Name.Length } | Measure-Object -Maximum).Maximum
    $cells = @(foreach ($tool in $Tools) {
            $others = (@($tool.Others) | ForEach-Object { " +$_" }) -join ''
            [pscustomobject]@{
                Plain = "$($tool.Name.PadRight($width))  $($tool.First)$others"
                Text = "$($s.Tools)$($tool.Name.PadRight($width))$($s.Off)  $($s.Fg)$($tool.First)$($s.Off)$($s.Dim)$others$($s.Off)"
            }
        })
    $Lines.Add("  $($s.Tree)├─$($s.Off) $($s.Bold)$($s.Tools)tools$($s.Off)")
    $half = [int][Math]::Floor(($script:PovyBannerWidth - 4) / 2)
    $two = @($cells | Where-Object { $_.Plain.Length -ge $half }).Count -eq 0
    for ($i = 0; $i -lt $cells.Count; $i++) {
        $line = $cells[$i].Text
        if ($two -and $i + 1 -lt $cells.Count) {
            $line += (' ' * ($half - $cells[$i].Plain.Length + 2)) + $cells[$i + 1].Text
            $i++
        }
        $Lines.Add("  $($s.Tree)│$($s.Off)  $line")
    }
}

function Add-PovyBannerCompact($Lines, $Style, $Metric, $Tool, $Place, [string]$User, [string]$HostName) {
    $s = $Style
    $header = "$($s.Bold)$($s.Icon) povy$($s.Off) $($s.Sep) $User@$HostName"
    if ($Place.Name) { $header += " $($s.Sep) $($Place.Kind) $($Place.Name)" }
    $Lines.Add("$header $($s.Sep) $(Get-Date -Format 'ddd dd MMM HH:mm')")
    $parts = [System.Collections.Generic.List[string]]::new()
    if ($null -ne $Metric.Cpu) { $parts.Add("$(Get-PovyBannerTint $s $Metric.Cpu)cpu $($Metric.Cpu)%$($s.Off)") }
    foreach ($label in 'ram', 'disk') {
        $usage = if ($label -eq 'ram') { $Metric.Ram } else { $Metric.Disk }
        if ($usage) {
            $parts.Add("$(Get-PovyBannerTint $s $usage.Pct)$label $($usage.Pct)%$($s.Off) $($s.Dim)$($usage.Used)/$($usage.Total)G$($s.Off)")
        }
    }
    if ($parts.Count -gt 0) { $Lines.Add('   ' + ($parts -join " $($s.Sep) ")) }
    $tools = @(foreach ($tool in $Tool.Tools) {
            $others = if (@($tool.Others).Count -gt 0) { " (+$(@($tool.Others) -join ', '))" } else { '' }
            "$($tool.Name) $($tool.First)$others"
        })
    if ($tools.Count -gt 0) { $Lines.Add("   $($s.Dim)$($tools -join " $($s.Sep) ")$($s.Off)") }
}

# The lines of the banner, in the full or the compact layout. The checks are only
# those that cost nothing more: the gauges and the tool list already ran. The thorough
# ones, such as what an IDE sees, are povy doctor's.
function Get-PovyBannerLine($Style, $Metric, $Tool, $Place, [string]$User, [string]$HostName) {
    $s = $Style
    $problems = [System.Collections.Generic.List[object]]::new()
    if ($Tool.NoMise) { $problems.Add(@($s.Fail, $s.MarkFail, 'mise is not installed; run the povy bootstrap')) }
    if (@($Tool.Missing).Count -gt 0) { $problems.Add(@($s.Fail, $s.MarkFail, "not installed: $(@($Tool.Missing) -join ' '); run: povy apply")) }
    if ($Metric.DiskFull) { $problems.Add(@($s.Warn, $s.MarkWarn, "the disk holding $(Format-PovyPath $script:PovyHome) is almost full")) }
    if (-not $Place.Applied) { $problems.Add(@($s.Warn, $s.MarkWarn, 'povy apply has not run yet')) }

    $lines = [System.Collections.Generic.List[string]]::new()
    if ($s.Full) {
        Add-PovyBannerFrame $lines $s $Place $User $HostName
        Add-PovyBannerSystemSection $lines $s $Metric
        Add-PovyBannerToolSection $lines $s $Tool.Tools
        if ($problems.Count -gt 0) { $lines.Add("  $($s.Tree)├─$($s.Off) $($s.Bold)$($s.Health)health$($s.Off)") }
        foreach ($problem in $problems) { $lines.Add("  $($s.Tree)│$($s.Off)  $($problem[0])$($problem[1]) $($problem[2])$($s.Off)") }
        if ($problems.Count -eq 0) {
            $lines.Add("  $($s.Tree)╰─$($s.Off) $($s.Bold)$($s.Ok)$($s.MarkOk) tools ready$($s.Off)  $($s.Tree)povy doctor checks the rest$($s.Off)")
        } else {
            $lines.Add("  $($s.Tree)╰─$($s.Off) $($s.Dim)povy doctor tells more$($s.Off)")
        }
        return $lines.ToArray()
    }
    Add-PovyBannerCompact $lines $s $Metric $Tool $Place $User $HostName
    foreach ($problem in $problems) { $lines.Add("   $($problem[0])$($problem[1]) $($problem[2])$($s.Off)") }
    if ($problems.Count -eq 0) {
        $lines.Add("   $($s.Ok)$($s.MarkOk) tools ready$($s.Off)")
    } else {
        $lines.Add("   $($s.Dim)povy doctor tells more$($s.Off)")
    }
    return $lines.ToArray()
}

# A part that fails shows its error, and the rest still prints.
function Invoke-PovyBannerPart([scriptblock]$Part, $Fallback) {
    try {
        return & $Part
    } catch {
        [Console]::Error.WriteLine("povy banner: $($_.Exception.Message)")
        return $Fallback
    }
}

function Invoke-PovyBanner([string[]]$Arguments) {
    $auto = $false
    foreach ($argument in $Arguments) {
        if ($argument -cne '--auto') { Stop-Povy "unknown option for banner: $argument" }
        $auto = $true
    }
    if ($auto -and (Test-PovyBannerQuiet)) { return }
    Initialize-PovyPath
    $output = Get-PovyBannerOutput
    $style = New-PovyBannerStyle $output.Color $output.Unicode $output.Columns
    $metric = Invoke-PovyBannerPart { Get-PovyBannerMetric } ([pscustomobject]@{ Cpu = $null; Ram = $null; Disk = $null; DiskFull = $false })
    $tool = Invoke-PovyBannerPart { Get-PovyBannerTool } ([pscustomobject]@{ NoMise = $false; Tools = @(); Missing = @() })
    $place = Invoke-PovyBannerPart { Get-PovyBannerPlace } ([pscustomobject]@{ Kind = 'profile'; Name = ''; Applied = $true })
    $hostName = @($env:HOSTNAME, $env:COMPUTERNAME, [Environment]::MachineName) | Where-Object { $_ } | Select-Object -First 1
    Get-PovyBannerLine $style $metric $tool $place ([Environment]::UserName) ("$hostName".Split('.')[0])
}
