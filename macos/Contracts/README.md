# Vendored daemon contract

`openapi.yaml` is the contract source for the Swift app's contract tests and CI. It is intentionally checked into this repository so tests do not depend on a sibling Spinloop checkout or an external path.

The snapshot targets the multi-engine API: instance list/status/metrics/logs under `/v1/engines`, explicit deploy-config starts at `/v1/start`, and `instanceId` or `all:true` stops at `/v1/stop`. Retired singular routes are not compatibility targets.

When the daemon contract changes, update this snapshot deliberately, then run the Swift contract tests and OpenSpec validation from the repository root. The tests parse the YAML routes and schemas rather than checking substrings. Do not add a fallback to the old singular API in the app.
