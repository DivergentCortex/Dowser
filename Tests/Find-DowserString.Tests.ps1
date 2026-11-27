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
