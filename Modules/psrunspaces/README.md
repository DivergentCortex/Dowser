# psrunspaces

One shared runspace pool for per-item PowerShell work over large collections. A
project imports it through its `_modules` link, project-relative:

```powershell
Import-Module (Join-Path $ProjectRoot '_modules/ps/psrunspaces/DivergentCortex.Invoke-Runspaces.psd1')
```

The module name is `DivergentCortex.Invoke-Runspaces`; the folder keeps the
family name `psrunspaces`.

It requires `Write-Log` from `DivergentCortex.Witness` to be visible in the
session. Without it a run emits nothing and records a `Prerequisite` error.
The manifest declares PowerShell 5.1 as the oldest supported version; the
suite runs on PowerShell 7.

## Public API

| Function | Purpose |
| :--- | :--- |
| `Register-RunspaceFunction -Name -ScriptBlock` | Stores a worker definition. The pool carries it as a `SessionStateFunctionEntry`. Always emits one record: `Name`, `Status` (Registered, Updated, Unchanged, Refused for a module-owned name, Failed), `PoolRebuildPending`. |
| `Invoke-RunspacePool -InputObject -WorkerName [-Argument] [-ThreadCount] [-BatchSize] [-ProgressActivity] [-SyncHash]` | Calls the registered worker once per item on the shared pool and emits the outputs in input order. Accepts the pipeline. |
| `$SyncHash` | The module's one synchronized hashtable, exported as a variable. Keys and shapes are in [CONTRACT.md](CONTRACT.md). |

A worker has the signature `param($Item, $SyncHash, ...)`. Extra named
parameters come from `-Argument` and are splatted in.

```powershell
Register-RunspaceFunction -Name Measure-Item -ScriptBlock {
    param($Item, $SyncHash, $Multiplier = 10)
    $Item * $Multiplier
} | Out-Null
$out = 1..25 | Invoke-RunspacePool -WorkerName Measure-Item -BatchSize 5
```

## How a run behaves

- The pool is built once, on first use, through `RunspaceFactory` from an
  `InitialSessionState`. It is reused by every call and closed and disposed in
  the module's `OnRemove`. It is rebuilt only when a registered function is new
  or changed.
- Each chunk is dispatched with `AddCommand` and `AddParameter` on the module's
  chunk worker. `SessionStateProxy` is not used: the standard gives it to
  dedicated runspaces and gives pool members per-task parameters.
- `ThreadCount` is a chunk-count target and does not resize the pool, which is
  capped at the processor count. Chunk size is `BatchSize`, or the item count
  divided by `ThreadCount` rounded up when `BatchSize` is 0. The size is raised
  when needed so a run dispatches at most 256 chunks, which bounds the queued
  PowerShell instances for a small `BatchSize` over a large input.
- Workers never call `Write-Log`. They enqueue `@{ Severity; Message }` records
  on `LogQueue`. The main thread drains the queue to `Write-Log` and renders
  `Write-Progress` with percent, status and an ETA (shown once the first item is
  processed), then `-Completed`. A `Write-Progress` failure is recorded as a
  `Drain` error and stops further progress calls for that run.
- Success is decided from the recorded errors, the chunk statuses and the
  processed count, not from handle completion. Nothing throws. A failed item
  does not stop the others.

## Reading the result of a run

```powershell
$SyncHash.InvokeRunspacePool_Errors        # every failure, with TaskId, ItemIndex, Operation, Target, ExceptionType, Message
$SyncHash.InvokeRunspacePool_WorkerStatus  # chunk number to Running, Complete or Failed
```

A caller that wants its own state passes `-SyncHash`; the module wraps a table
that is not synchronized yet. The state of the last run stays in the table until
the next run replaces it.

## Tests

`tests/psrunspaces.Tests.ps1` (Pester 5): parameter validation, ordering and
sums, chunk counts, function injection through the session state, every
SyncHash key and type, log relay, failure and `Streams.Error` capture, pool
reuse and rebuild, `OnRemove` cleanup, the exported `SyncHash` variable in the
importing scope, a caller `SyncHash`, a second run replacing the first run's
keys, `Write-Progress` arguments and failure, the chunk cap, and a missing
`Write-Log`.

Ownership: [OWNERSHIP.md](OWNERSHIP.md).
