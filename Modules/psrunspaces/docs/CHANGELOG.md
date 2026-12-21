# Psrunspaces Changelog

Version numbers come from docs/CHANGELOG.md; gaps are entries for other parts of the project.

## [2026.12.20.2238] - psrunspaces: intent logging at Verbose, registration status quiet, tests and docs follow the DivergentCortex.Invoke-Runspaces rename
psrunspaces: intent logging at Verbose, registration status quiet, tests and docs follow the DivergentCortex.Invoke-Runspaces rename
- Register-RunspaceFunction logs its routine registration status at Verbose, so importing a consumer no longer prints one Success line per registered worker.
- Start-RunspacePoolJob and Receive-RunspacePoolJob log the BeginInvoke, EndInvoke, Streams.Error drain and Dispose attempts at Verbose; Close-RunspacePoolSession logs the verified close at Success.
- The manifest RootModule now names DivergentCortex.Invoke-Runspaces.psm1, matching the renamed root module file, so the module loads again.
- tests/psrunspaces.Tests.ps1 imports DivergentCortex.Invoke-Runspaces.psd1 and mocks Write-Progress in that module; 32 of 32 tests pass.
- README names the manifest path, states that ThreadCount does not resize the pool, and keeps its wrapping.

## [2026.12.20.2237] - psrunspaces: review rework for the drain, registration records, pool open gating and bounded dispatch
psrunspaces: review rework for the drain, registration records, pool open gating and bounded dispatch

Wait-RunspacePoolJob no longer wraps the drain in one umbrella catch: the log relay result is read, Write-Progress and the final -Completed call each have their own boundary, a Write-Progress failure is recorded as a Drain error and stops further progress calls for that run, and the ETA is shown as soon as one item is processed. Receive-RunspacePoolJob marks a chunk Failed when its worker wrote to the error stream. Get-RunspacePoolSession logs Success and records the PoolOpen step only when the pool reached the Opened state, otherwise it records an OpenPool error. Register-RunspaceFunction logs a Verbose intent line and always emits a record, with Status Refused for a module-owned name and Failed when storing the definition failed. Close-RunspacePoolSession logs Verbose intent lines for Close and Dispose. Invoke-RunspacePool raises the chunk size so a run never dispatches more than 256 chunks. Tests grow from 29 to 32: Write-Progress arguments and failure, a second run replacing the first run's keys, the exported SyncHash variable in the importing scope, the chunk cap, and Failed status on stream errors. README and CONTRACT describe the new records, ETA and cap.

## [2026.12.20.2236] - PowerShell runspace pool family ps/psrunspaces
PowerShell runspace pool family ps/psrunspaces

- New family ps/psrunspaces: one shared RunspacePool built once through RunspaceFactory from an InitialSessionState, reused by every call and closed in OnRemove. Worker functions reach the pool as SessionStateFunctionEntry definitions and are dispatched with AddCommand and AddParameter.
- Exports Invoke-RunspacePool, Register-RunspaceFunction and the variable SyncHash. The SyncHash carries the InvokeRunspacePool_Input, _Steps, _Results, _Errors, _Progress and _WorkerStatus keys plus LogQueue, all concurrent collections, reset per run and kept after it.
- Workers never call Write-Log; the main thread relays LogQueue to Write-Log and renders Write-Progress with percent, status and an ETA. Success is decided from recorded errors, chunk statuses and the processed count. Nothing throws.
- Pester suite tests/psrunspaces.Tests.ps1 (29 tests) passes. ps/INDEX.md lists the family.

