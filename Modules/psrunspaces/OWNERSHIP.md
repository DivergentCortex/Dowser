# First-party ownership

This directory is Divergent Cortex fleet source code. It is not vendor code,
not a third-party dependency, and has no external upstream.

psrunspaces owns the shared runspace pool, the function registration and the
`InvokeRunspacePool_` SyncHash state. Consumers use one base-directory
`_modules` link to the whole modules repository. A packaged copy is not an
authoring location. DivergentCortex.Witness owns recording and storage of the
log lines the main thread relays.
