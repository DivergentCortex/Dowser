#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}

BeforeDiscovery {
    # chmod 000 denies a normal user on linux and macos, root reads through it
    $stringCanDenyRead = ($IsWindows -eq $false) -and ((& id -u) -ne '0')
}

Describe 'Find-DowserString' {
    BeforeAll {
        $modulePath = Split-Path $PSScriptRoot -Parent
        Remove-Module Dowser -Force -ErrorAction SilentlyContinue
        Import-Module (Join-Path $modulePath 'Dowser.psd1') -Force -ErrorAction Stop

        $script:searchRoot = Join-Path $TestDrive 'search'
        $null = New-Item -ItemType Directory -Path $script:searchRoot -Force
        Set-Content -LiteralPath (Join-Path $script:searchRoot 'hit.txt') -Value @('first line', 'needle here', 'last line')
        Set-Content -LiteralPath (Join-Path $script:searchRoot 'miss.txt') -Value 'nothing to see'
    }

    It 'returns one match row for the line that holds the pattern' {
        $rows = @(Find-DowserString -Path $script:searchRoot -Patterns 'needle' -OutputMode matches)
        $rows.Count | Should -Be 1
        $rows[0].FilePath | Should -Match 'hit\.txt$'
        $rows[0].LineNumber | Should -Be 2
    }

    It 'returns per-file records by default with native line numbers' {
        $files = @(Find-DowserString -Path $script:searchRoot -Patterns 'needle')
        $files.Count | Should -Be 1
        $files[0].FilePath | Should -Match 'hit\.txt$'
        $files[0].MatchCount | Should -Be 1
        $files[0].LineNumbers.GetType().FullName | Should -Be 'System.Int32[]'
        $file = Get-Item -LiteralPath $files[0].FilePath
        $files[0].SizeBytes | Should -Be $file.Length
        $files[0].CreationTime | Should -Be $file.CreationTime
        $files[0].LastWriteTime | Should -Be $file.LastWriteTime
        $files[0].CreationAge | Should -Match '^(?:\d+[mhd] ago|in future)$'
        $files[0].ModifiedAge | Should -Match '^(?:\d+[mhd] ago|in future)$'
        $files[0].SizeFormatted | Should -BeOfType ([string])
        @($files | Where-Object MatchCount -gt 0).Count | Should -Be 1
    }

    It 'returns no success-stream text when there are no matches' {
        $results = @(Find-DowserString -Path $script:searchRoot -Patterns 'absent')
        $results.Count | Should -Be 0
    }

    It 'keeps line content in match records instead of formatting it as text' {
        $rows = @(Find-DowserString -Path $script:searchRoot -Patterns 'needle' -OutputMode matches -IncludeLineContent)
        $rows.Count | Should -Be 1
        $rows[0].Line | Should -Be 'needle here'
        $rows[0].LastWriteTime | Should -BeOfType ([datetime])
    }

    Context 'with a file it cannot read' -Skip:(-not $stringCanDenyRead) {
        BeforeAll {
            $script:lockedFile = Join-Path $script:searchRoot 'locked.txt'
            Set-Content -LiteralPath $script:lockedFile -Value 'needle inside a locked file'
            & chmod 000 $script:lockedFile
        }

        AfterAll {
            & chmod 644 $script:lockedFile
        }

        It 'leaves the unreadable file out of the match rows' {
            $rows = @(Find-DowserString -Path $script:searchRoot -Patterns 'needle' -OutputMode matches -WarningAction SilentlyContinue)
            @($rows | Where-Object { $_.Pattern -eq '[READ-ERROR]' }).Count | Should -Be 0
            $rows.Count | Should -Be 1
            $rows[0].FilePath | Should -Match 'hit\.txt$'
        }

        It 'leaves the unreadable file out of the matching file list' {
            $files = @(Find-DowserString -Path $script:searchRoot -Patterns 'needle' -OutputMode files -WarningAction SilentlyContinue)
            @($files | Where-Object { "$_" -match 'locked\.txt' }).Count | Should -Be 0
        }
    }
}
