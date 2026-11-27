#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}

Describe 'ConvertTo-DowserBytes' {
    BeforeAll {
        . (Join-Path (Split-Path $PSScriptRoot -Parent) 'Private/ConvertTo-DowserBytes.ps1')
    }

    It 'converts <SizeString> to <Expected> bytes' -ForEach @(
        @{ SizeString = '1MB'; Expected = 1048576 }
        @{ SizeString = '1.5GB'; Expected = 1610612736 }
        @{ SizeString = '512K'; Expected = 524288 }
        @{ SizeString = '2t'; Expected = 2199023255552 }
        @{ SizeString = '1024'; Expected = 1024 }
    ) {
        $result = ConvertTo-DowserBytes -SizeString $SizeString
        $result | Should -BeOfType [long]
        $result | Should -Be $Expected
    }

    It 'returns null for a blank string' {
        ConvertTo-DowserBytes -SizeString '   ' | Should -BeNullOrEmpty
    }
}
