#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}

Describe 'Get-DowserSortKey' {
    BeforeAll {
        . (Join-Path (Split-Path $PSScriptRoot -Parent) 'Private/Get-DowserSortKey.ps1')
    }

    It 'zero-pads a numeric segment to five digits' {
        $key = Get-DowserSortKey -InputString 'File-10'
        $key | Should -Be @('File', '00010')
    }

    It 'splits a mixed segment into prefix, padded number and suffix' {
        $key = Get-DowserSortKey -InputString 'Disk2b'
        $key | Should -Be @('Disk', '00002', 'b')
    }

    It 'returns the key as one array, not an unrolled stream' {
        $keys = @('File-1', 'File-2' | ForEach-Object { Get-DowserSortKey -InputString $_ })
        $keys.Count | Should -Be 2
    }

    It 'orders names naturally when used as a sort key' {
        $sorted = @('File-10', 'File-2', 'File-1') | Sort-Object { Get-DowserSortKey -InputString $_ }
        $sorted | Should -Be @('File-1', 'File-2', 'File-10')
    }
}
