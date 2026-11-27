#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}

Describe 'Find-DowserRecentLog' {
    BeforeAll {
        $modulePath = Split-Path $PSScriptRoot -Parent
        Remove-Module Dowser -Force -ErrorAction SilentlyContinue
        Import-Module (Join-Path $modulePath 'Dowser.psd1') -Force -ErrorAction Stop

        $script:emptyRoot = Join-Path $TestDrive 'empty'
        $script:fullRoot = Join-Path $TestDrive 'full'
        $null = New-Item -ItemType Directory -Path $script:emptyRoot -Force
        $null = New-Item -ItemType Directory -Path (Join-Path $script:fullRoot 'deep') -Force
        $older = Join-Path $script:fullRoot 'app.log'
        $newer = Join-Path $script:fullRoot 'deep/app.log'
        Set-Content -LiteralPath $older -Value 'old'
        Set-Content -LiteralPath $newer -Value 'new'
        (Get-Item -LiteralPath $older).LastWriteTime = (Get-Date).AddDays(-2)
        (Get-Item -LiteralPath $newer).LastWriteTime = (Get-Date).AddDays(-1)
        $script:newer = (Get-Item -LiteralPath $newer).FullName
    }

    It 'returns the newest copy under a root' {
        $result = @(Find-DowserRecentLog -FileName 'app.log' -Path $script:fullRoot -WarningAction SilentlyContinue)
        $result.Count | Should -Be 1
        $result[0].FullName | Should -Be $script:newer
    }

    It 'keeps searching later roots after a root with no match' {
        $result = @(Find-DowserRecentLog -FileName 'app.log' -Path $script:emptyRoot, $script:fullRoot -WarningAction SilentlyContinue)
        $result.Count | Should -Be 1
        $result[0].FullName | Should -Be $script:newer
    }

    It 'returns every copy with -All' {
        $result = @(Find-DowserRecentLog -FileName 'app.log' -Path $script:fullRoot -All)
        $result.Count | Should -Be 2
        $result[0].FullName | Should -Be $script:newer
    }
}
