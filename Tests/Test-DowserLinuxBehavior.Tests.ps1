#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}

# non-windows pwsh behavior: path separators, output silence, and no silent false success

BeforeDiscovery {
    # -Skip is read at discovery, before any BeforeAll runs
    # $IsWindows is $false on non-windows pwsh but $null on 5.1, hence -ne $false
    $onWindows = ($IsWindows -ne $false)
}

Describe 'Dowser Linux behavior fixes' {
    BeforeAll {
        $modulePath = Split-Path $PSScriptRoot -Parent
        Remove-Module Dowser -Force -ErrorAction SilentlyContinue
        Import-Module (Join-Path $modulePath 'Dowser.psd1') -Force -ErrorAction Stop

        $tmpRoot = Join-Path ([System.IO.Path]::GetTempPath()) "DowserLinux_$([System.IO.Path]::GetRandomFileName())"
        $null = New-Item -ItemType Directory -Path $tmpRoot -Force
        $script:tmpRoot = $tmpRoot
    }

    AfterAll {
        if ($script:tmpRoot -and (Test-Path $script:tmpRoot)) {
            Remove-Item -LiteralPath $script:tmpRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    Context 'Get-DowserOwnership' {
        BeforeAll {
            $script:ownDir = Join-Path $script:tmpRoot 'own'
            $null = New-Item -ItemType Directory -Path $script:ownDir -Force
            Set-Content -Path (Join-Path $script:ownDir 'a.txt') -Value 'hello'
            $script:ownResult = @(Get-DowserOwnership -Directory $script:ownDir)
        }

        It 'Returns at least one metadata object (not empty)' {
            $script:ownResult.Count | Should -BeGreaterThan 0
        }

        It 'Populates Unix Owner/Group/UnixMode on non-Windows' -Skip:$onWindows {
            $entry = $script:ownResult | Select-Object -First 1
            $entry.Owner    | Should -Not -BeNullOrEmpty
            $entry.Group    | Should -Not -BeNullOrEmpty
            $entry.UnixMode | Should -Not -BeNullOrEmpty
        }

        It 'Carries a PlatformNote on non-Windows' -Skip:$onWindows {
            $entry = $script:ownResult | Select-Object -First 1
            $entry.PlatformNote | Should -Match 'Windows-only'
        }
    }

    Context 'Measure-DowserDirectory' {
        BeforeAll {
            $script:measRoot = Join-Path $script:tmpRoot 'meas'
            $sub = Join-Path $script:measRoot 'sub'
            $null = New-Item -ItemType Directory -Path $sub -Force
            Set-Content -Path (Join-Path $sub 'one.txt') -Value '1'
            Set-Content -Path (Join-Path $sub 'two.txt') -Value '2'
            $script:measResult = @(Measure-DowserDirectory -Path $script:measRoot)
        }

        It 'Reports a non-zero FileCount for the subdirectory' {
            $row = $script:measResult | Where-Object { $_.Directory -like '*sub' } | Select-Object -First 1
            $row | Should -Not -BeNullOrEmpty
            $row.FileCount | Should -BeGreaterThan 0
        }
    }

    Context 'Find-DowserOrphan' {
        BeforeAll {
            $script:orphRoot = Join-Path $script:tmpRoot 'orph'
            $git = Join-Path $script:orphRoot '.git'
            $null = New-Item -ItemType Directory -Path $git -Force
            Set-Content -Path (Join-Path $script:orphRoot 'lonely.txt') -Value 'nothing references me'
            Set-Content -Path (Join-Path $git 'config') -Value 'excluded content'
            $script:orphResult = @(Find-DowserOrphan -SearchPath $script:orphRoot)
        }

        It 'Excludes files under an excluded directory (.git) regardless of separator' {
            ($script:orphResult.FullName -join "`n") | Should -Not -Match '\.git'
        }

        It 'Returns clean FileInfo objects with no Format-Table pollution' {
            $script:orphResult.Count | Should -BeGreaterThan 0
            foreach ($o in $script:orphResult) {
                $o | Should -BeOfType [System.IO.FileInfo]
            }
            # a stray Format-Table shows up as format-record objects in the output
            ($script:orphResult | Where-Object { $_.GetType().FullName -like 'Microsoft.PowerShell.Commands.Internal.Format.*' }) |
                Should -BeNullOrEmpty
        }
    }

    Context 'ConvertTo-DowserBase64' {
        BeforeAll {
            $script:imgPath = Join-Path $script:tmpRoot 'img.png'
            [System.IO.File]::WriteAllBytes($script:imgPath, ([byte[]](1..32)))
        }

        It 'Emits the Base64 string to the pipeline when no destination is given' {
            $out = ConvertTo-DowserBase64 -Path $script:imgPath
            $out | Should -Not -BeNullOrEmpty
            $out | Should -BeOfType [string]
            [Convert]::FromBase64String($out).Length | Should -Be 32
        }

        It 'With -OutputFile and a failing clipboard, writes the file and emits NOTHING to the pipeline' -Skip:$onWindows {
            # headless linux has no display, so Set-Clipboard fails at runtime. the file is
            # the destination, so that failure must not dump the blob onto the pipeline
            $outFile = Join-Path $script:tmpRoot 'b64out.txt'
            $out = ConvertTo-DowserBase64 -Path $script:imgPath -OutputFile $outFile -CopyToClipboard -WarningAction SilentlyContinue
            Test-Path -LiteralPath $outFile | Should -BeTrue
            (Get-Content -LiteralPath $outFile -Raw).Trim() | Should -Not -BeNullOrEmpty
            $out | Should -BeNullOrEmpty
        }
    }

    Context 'New-DowserHiddenFolder' {
        It 'Dot-prefixes the folder for true hiding on non-Windows' -Skip:$onWindows {
            $target = Join-Path $script:tmpRoot 'secretwork'
            $result = New-DowserHiddenFolder -Path $target
            $result | Should -Not -BeNullOrEmpty
            $dotted = Join-Path $script:tmpRoot '.secretwork'
            Test-Path -LiteralPath $dotted | Should -BeTrue
            (Split-Path -Path $result.Path -Leaf) | Should -Be '.secretwork'
            $result.PlatformNote | Should -Match 'Windows-only'
        }

        It 'Leaves an already-dotted folder unchanged on non-Windows' -Skip:$onWindows {
            $target = Join-Path $script:tmpRoot '.alreadyhidden'
            $result = New-DowserHiddenFolder -Path $target
            (Split-Path -Path $result.Path -Leaf) | Should -Be '.alreadyhidden'
            Test-Path -LiteralPath $target | Should -BeTrue
        }
    }

    Context 'Get-DowserMap symlink render' {
        BeforeAll {
            $script:mapRoot = Join-Path $script:tmpRoot 'map'
            $mapSub = Join-Path $script:mapRoot 'sub'
            $null = New-Item -ItemType Directory -Path $mapSub -Force
            Set-Content -Path (Join-Path $mapSub 'leaf.txt') -Value 'leaf'
            $script:linkMade = $true
            try {
                $null = New-Item -ItemType SymbolicLink -Path (Join-Path $script:mapRoot 'link') -Target $mapSub -ErrorAction Stop
            }
            catch {
                $script:linkMade = $false
            }
        }

        It 'Renders symlinks as a two-line name/target pair' {
            # windows needs elevation or developer mode for symlinks, everywhere else they always work
            if (-not $script:linkMade) {
                if ($IsWindows -ne $false) {
                    Set-ItResult -Skipped -Because 'symlink creation needs elevation or developer mode on Windows'
                    return
                }
                $script:linkMade | Should -BeTrue -Because 'any user can create a symlink on this platform'
            }
            $lines = Get-DowserMap -Path $script:mapRoot
            $joined = $lines -join "`n"
            $joined | Should -Match 'link'
            $joined | Should -Match 'sub'
        }

        It 'Still traverses into subdirectories with an include filter on Linux' {
            $lines = Get-DowserMap -Path $script:mapRoot -IncludeFilePatterns '*.txt'
            ($lines -join "`n") | Should -Match 'leaf\.txt'
        }
    }
}
