# The banner of the PowerShell engine, as tests/banner.bats checks the bash one: what
# it shows, the few problems it reports, and when it keeps quiet.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '',
    Justification = 'Pester shares the variables of BeforeAll and BeforeEach with the It blocks')]
param()

BeforeAll {
    . (Join-Path $PSScriptRoot 'Helper.ps1')

    # Removes the variable for $null: [Environment]::SetEnvironmentVariable leaves it set
    # to an empty value on some systems, and a child pwsh takes an empty NO_COLOR as set.
    function Set-PovyTestVariable([string]$Name, $Value) {
        if ($null -eq $Value) { Remove-Item -Path "Env:$Name" -ErrorAction Ignore } else { Set-Item -Path "Env:$Name" -Value $Value }
    }

    # povy banner with its output redirected, as a test runs it: the compact layout with
    # ASCII marks and no colour, unless the call sets other variables.
    function Invoke-PovyBannerCli([hashtable]$Variable = @{}, [string[]]$Arguments = @()) {
        $vars = @{
            LC_ALL = 'C'; LANG = 'C'; LC_CTYPE = $null; COLUMNS = '0'; NO_COLOR = $null; CLICOLOR_FORCE = $null
            POVY_BANNER = $null; TERM = 'xterm-256color'; TERM_PROGRAM = $null; TERMINAL_EMULATOR = $null
            CLAUDECODE = $null; INSIDE_EMACS = $null
        }
        foreach ($name in $Variable.Keys) { $vars[$name] = $Variable[$name] }
        $saved = @{}
        foreach ($name in $vars.Keys) {
            $saved[$name] = [Environment]::GetEnvironmentVariable($name)
            Set-PovyTestVariable $name $vars[$name]
        }
        try {
            $run = Invoke-PovyCli banner @Arguments
        } finally {
            foreach ($name in $saved.Keys) { Set-PovyTestVariable $name $saved[$name] }
        }
        return [pscustomobject]@{ Code = $run.Code; Output = $run.Output; Lines = @($run.Output -split "`n") }
    }
}

# One init and one apply serve every check of this block; the last one changes the
# configuration.
Describe 'povy banner with the test profile' {
    BeforeAll {
        $sandbox = New-PovySandbox
        $profileRepo = Join-Path $sandbox.Root 'profile'
        $config = Join-Path $sandbox.Root 'config.toml'
        New-PovyProfileRepo $profileRepo
        Write-PovyTestConfig $config $profileRepo
        New-Item -ItemType Directory -Force -Path $sandbox.Launcher | Out-Null
        $init = Invoke-PovyCli init --config $config
        if ($init.Code -ne 0) { throw "povy init failed: $($init.Output)" }
        Add-Content -LiteralPath $sandbox.EnvFile -Value 'EXAMPLE_API_TOKEN=s3cr3t'
        $apply = Invoke-PovyCli apply
        if ($apply.Code -ne 0) { throw "povy apply failed: $($apply.Output)" }
        $applied = Join-Path $sandbox.State 'applied'
        $interactive = Join-Path $sandbox.Home '.config/povy/interactive.ps1'
        $user = [regex]::Escape([Environment]::UserName)
    }
    AfterAll {
        Remove-PovySandbox $sandbox
    }

    It 'shows who and where, the load and the tools, and that the tools are ready' {
        $run = Invoke-PovyBannerCli
        $run.Code | Should -Be 0 -Because $run.Output
        $run.Lines[0] | Should -Match "^\* povy - $user@.* - profile profile - "
        $run.Output | Should -Match 'disk \d+% '
        if ($IsWindows) { $run.Output | Should -Match 'ram \d+% ' }
        $run.Output | Should -Match 'jq 1\.7\.1'
        $run.Output | Should -Not -Match 'yq '
        $run.Lines[-1] | Should -BeExactly '   ok tools ready'
        $run.Output | Should -Not -Match "`e"
    }

    It 'gives each problem a line, and suggests doctor' {
        $extra = Join-Path $sandbox.Home '.config/mise/conf.d/zz-test.toml'
        Write-PovyTestFile $extra "[tools]`njq = `"1.5`""
        Move-Item -LiteralPath $applied -Destination "$applied.saved"
        try {
            $run = Invoke-PovyBannerCli
        } finally {
            Remove-Item -LiteralPath $extra
            Move-Item -LiteralPath "$applied.saved" -Destination $applied
        }
        $run.Code | Should -Be 0 -Because $run.Output
        $run.Lines | Should -Contain '   x not installed: jq@1.5; run: povy apply'
        $run.Lines | Should -Contain '   ! povy apply has not run yet'
        $run.Lines[-1] | Should -BeExactly '   povy doctor tells more'
        $run.Output | Should -Not -Match 'tools ready'
    }

    It 'reports a machine without mise, and still shows' {
        $saved = $env:PATH
        $env:PATH = Split-Path -Parent $script:Pwsh
        try {
            $run = Invoke-PovyBannerCli
        } finally {
            $env:PATH = $saved
        }
        $run.Code | Should -Be 0 -Because $run.Output
        $run.Lines[0] | Should -Match "^\* povy - $user@"
        $run.Lines | Should -Contain '   x mise is not installed; run the povy bootstrap'
        $run.Lines[-1] | Should -BeExactly '   povy doctor tells more'
    }

    It 'keeps quiet with --auto in IDEs and agents, and POVY_BANNER decides' {
        $quiet = @(
            @{ TERM_PROGRAM = 'vscode' }, @{ TERM_PROGRAM = 'zed' }, @{ TERMINAL_EMULATOR = 'JetBrains-JediTerm' },
            @{ CLAUDECODE = '1' }, @{ INSIDE_EMACS = '29.1' }, @{ TERM = 'dumb' }, @{ POVY_BANNER = '0' }
        )
        foreach ($variable in $quiet) {
            $run = Invoke-PovyBannerCli $variable @('--auto')
            $run.Code | Should -Be 0
            $run.Output | Should -BeNullOrEmpty -Because "$($variable.Keys) is set"
        }
        (Invoke-PovyBannerCli @{ TERM_PROGRAM = 'vscode'; POVY_BANNER = '1' } @('--auto')).Output | Should -Match 'tools ready'
        (Invoke-PovyBannerCli @{} @('--auto')).Output | Should -Match 'tools ready'
    }

    It 'colours the banner with CLICOLOR_FORCE outside a terminal, and NO_COLOR wins' {
        (Invoke-PovyBannerCli @{ CLICOLOR_FORCE = '1' }).Output | Should -Match "`e\["
        (Invoke-PovyBannerCli @{ CLICOLOR_FORCE = '1'; NO_COLOR = '1' }).Output | Should -Not -Match "`e\["
    }

    It 'refuses an unknown option' {
        $run = Invoke-PovyBannerCli @{} @('--loud')
        $run.Code | Should -Be 1
        $run.Output | Should -Match 'unknown option for banner: --loud'
    }

    It 'has interactive.ps1 show the banner in interactive sessions only' {
        Get-Content -Raw -LiteralPath $interactive |
            Should -Match "if \(\(Get-Module PSReadLine\) -and -not \[Console\]::IsOutputRedirected\) \{ & '.*povy\.ps1' banner --auto \}"
        # pwsh -Command runs the profile too, without PSReadLine.
        $output = & $script:Pwsh -NoProfile -Command ". '$interactive'" 2>&1
        @($output) -join "`n" | Should -BeNullOrEmpty
    }

    It 'leaves the banner out of interactive.ps1 with banner = false, and still shows it on demand' {
        $quiet = Join-Path $sandbox.Root 'quiet.toml'
        Write-PovyTestConfig $quiet $profileRepo 'banner = false'
        (Invoke-PovyCli init --config $quiet).Code | Should -Be 0
        (Invoke-PovyCli apply).Code | Should -Be 0
        Get-Content -Raw -LiteralPath $interactive | Should -Not -Match 'banner'
        (Invoke-PovyBannerCli).Output | Should -Match 'tools ready'
    }
}

Describe 'the layouts of the banner' {
    BeforeAll {
        # As bin/povy.ps1 runs the engine.
        Set-StrictMode -Version 3.0
        foreach ($lib in 'common', 'config', 'profile', 'team', 'context', 'system', 'git', 'banner', 'commands') {
            . (Join-Path $script:PovyRoot "lib/ps/$lib.ps1")
        }
        $sandbox = New-PovySandbox
        Initialize-PovyPath
        $metric = [pscustomobject]@{
            Cpu = 12; Ram = (ConvertTo-PovyBannerUsage 8GB 16GB); Disk = (ConvertTo-PovyBannerUsage 100GB 250GB); DiskFull = $false
        }
        $tool = [pscustomobject]@{
            NoMise = $false; Missing = @()
            Tools = @(
                [pscustomobject]@{ Name = 'jq'; First = '1.7.1'; Others = @() },
                [pscustomobject]@{ Name = 'node'; First = '22.1.0'; Others = @('20.9.0') }
            )
        }
        $place = [pscustomobject]@{ Kind = 'profile'; Name = 'team'; Applied = $true }
        $wide = New-PovyBannerStyle $false $true 100

        # Every framed row has the width of the first line.
        function Test-PovyBannerFrameWidth([string[]]$Lines) {
            $framed = @($Lines | Where-Object { $_.StartsWith('  │') -and $_.EndsWith('│') })
            return $framed.Count -gt 0 -and @($framed | Where-Object { $_.Length -ne $Lines[0].Length }).Count -eq 0
        }
    }
    AfterAll {
        Remove-PovySandbox $sandbox
    }

    It 'frames the banner in a wide Unicode terminal, every framed row the same width' {
        $lines = Get-PovyBannerLine $wide $metric $tool $place 'ana' 'box'
        $text = $lines -join "`n"
        $lines[0] | Should -Match '^  ╭─+╮$'
        $text | Should -Match ([regex]::Escape('██████╗  ██████╗ ██╗   ██╗██╗   ██╗'))
        $text | Should -Match '│ +ana@box · team +│'
        $lines | Should -Contain '  ╭─ system'
        $lines | Should -Contain '  ├─ tools'
        $text | Should -Match '│  cpu   ██░+  12%  '
        $text | Should -Match '│  ram   ██████████░+  50%  8\.0/16G'
        $text | Should -Match '│  jq    1\.7\.1 +node  22\.1\.0 \+20\.9\.0'
        $text | Should -Not -Match 'health'
        $lines[-1] | Should -BeExactly '  ╰─ ✓ tools ready  povy doctor checks the rest'
        Test-PovyBannerFrameWidth $lines | Should -BeTrue
    }

    It 'keeps a long host name inside the frame' {
        $lines = Get-PovyBannerLine $wide $metric $tool $place 'ana' ('h' * 90)
        $lines -join "`n" | Should -Match 'hhh…'
        Test-PovyBannerFrameWidth $lines | Should -BeTrue
    }

    It 'opens the health section of the framed banner on a problem' {
        $notApplied = [pscustomobject]@{ Kind = 'profile'; Name = 'team'; Applied = $false }
        $lines = Get-PovyBannerLine $wide $metric $tool $notApplied 'ana' 'box'
        $lines | Should -Contain '  ├─ health'
        $lines | Should -Contain '  │  ! povy apply has not run yet'
        $lines[-1] | Should -BeExactly '  ╰─ povy doctor tells more'
    }

    It 'fits on a few lines in a narrow terminal or without Unicode' {
        $narrow = Get-PovyBannerLine (New-PovyBannerStyle $false $true 70) $metric $tool $place 'ana' 'box'
        $narrow -join "`n" | Should -Not -Match '╭'
        $narrow[-1] | Should -BeExactly '   ✓ tools ready'
        $ascii = Get-PovyBannerLine (New-PovyBannerStyle $false $false 100) $metric $tool $place 'ana' 'box'
        $ascii[0] | Should -Match '^\* povy - ana@box - profile team - '
        $ascii[1] | Should -BeExactly '   cpu 12% - ram 50% 8.0/16G - disk 40% 100/250G'
        $ascii[2] | Should -BeExactly '   jq 1.7.1 - node 22.1.0 (+20.9.0)'
        $ascii[-1] | Should -BeExactly '   ok tools ready'
    }

    It 'reports a disk almost full' {
        $full = [pscustomobject]@{ Cpu = $null; Ram = $null; Disk = (ConvertTo-PovyBannerUsage 95GB 100GB); DiskFull = $true }
        $lines = Get-PovyBannerLine (New-PovyBannerStyle $false $false 0) $full $tool $place 'ana' 'box'
        $lines[1] | Should -BeExactly '   disk 95% 95/100G'
        $lines | Should -Contain "   ! the disk holding $($sandbox.Home) is almost full"
    }

    It 'colours only when asked' {
        (Get-PovyBannerLine (New-PovyBannerStyle $true $false 0) $metric $tool $place 'ana' 'box') -join "`n" | Should -Match "`e\["
        (Get-PovyBannerLine (New-PovyBannerStyle $false $false 0) $metric $tool $place 'ana' 'box') -join "`n" | Should -Not -Match "`e\["
    }

    It 'takes Unicode from the locale when one is set, on Windows too' {
        $saved = $env:LC_ALL
        try {
            $env:LC_ALL = 'C'
            (Get-PovyBannerOutput).Unicode | Should -BeFalse
            $env:LC_ALL = 'en_US.UTF-8'
            (Get-PovyBannerOutput).Unicode | Should -BeTrue
        } finally {
            $env:LC_ALL = $saved
        }
    }

    It 'shortens versions as the bash engine does' {
        ConvertTo-PovyShortVersion 'temurin-21.0.13+100000002.0.LTS' | Should -BeExactly '21.0.13'
        ConvertTo-PovyShortVersion 'liberica-javafx-8u492+9' | Should -BeExactly '8u492'
        ConvertTo-PovyShortVersion '22.23.5' | Should -BeExactly '22.23.5'
        ConvertTo-PovyShortVersion '1.2.3-rc1' | Should -BeExactly '1.2.3-rc1'
    }

    It 'names the deepest context of the current location, or else the default profile' {
        New-Item -ItemType Directory -Force -Path $script:PovyStateDir | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $script:PovyStateDir 'applied'),
            "# Written by povy apply.`nprofile`thttps://example.org/team/workstation.git`ncontext`twork`t~/work/`ncontext`tapp`t~/work/app/`n")
        $app = Join-Path $sandbox.Home 'work/app/src'
        New-Item -ItemType Directory -Force -Path $app | Out-Null
        Push-Location -LiteralPath $app
        try { $inApp = Get-PovyBannerPlace } finally { Pop-Location }
        $inApp.Kind | Should -BeExactly 'context'
        $inApp.Name | Should -BeExactly 'app'
        Push-Location -LiteralPath $sandbox.Home
        try { $atHome = Get-PovyBannerPlace } finally { Pop-Location }
        $atHome.Kind | Should -BeExactly 'profile'
        $atHome.Name | Should -BeExactly 'workstation'
    }
}
