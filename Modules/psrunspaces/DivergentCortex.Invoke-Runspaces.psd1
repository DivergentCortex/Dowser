# =-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=
# -  Module: DivergentCortex.Invoke-Runspaces                       -
# =                                                                 =
# -  Created on:    04/23/2024                                      -
# =  Author:        Curtis Leggett                                  =
# -  Copyright:     2026 Divergent Cortex                           -
# =  Organization:  Divergent Cortex                                =
# -  Version:       2026.12.20.2237                                 -
# =-=-                       =-=-=-=-=-=-=-=                     -=-=
# -       Order is an illusion.                                     -
# =                It began with the assumption,                    =
# -                        that everything must take its turn.      -
# =-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=
@{
    RootModule            = 'DivergentCortex.Invoke-Runspaces.psm1'
    ModuleVersion         = '2026.12.20.2238'
    GUID                  = 'e3a91c5d-7b24-4f08-a6d1-5c2f8e90b347'
    Author                = 'Divergent Cortex'
    CompanyName           = 'Divergent Cortex'
    Copyright             = '(c) Divergent Cortex. All rights reserved.'
    Description           = 'One shared runspace pool for per-item work over large collections. Functions reach the pool as SessionStateFunctionEntry definitions, state lives in one exported SyncHash, and the main thread alone logs and renders progress.'
    PowerShellVersion     = '5.1'
    FunctionsToExport     = @('Invoke-RunspacePool', 'Register-RunspaceFunction')
    CmdletsToExport       = @()
    VariablesToExport     = @('SyncHash')
    AliasesToExport       = @()
    PrivateData           = @{
        PSData = @{
            Tags = @('runspace', 'pool', 'parallel', 'SyncHash')
        }
    }
}
