# CLAUDE.md — wealthdesk

Personal wealth management: the **wealthdesk** Claude plugin plus read-only data connectors. Owner: Hieu. The plugin's purpose is wealth management (the whole financial picture); portfolio management is its first main feature. Each data source is a separate connector, so DNSE/EntradeX is just how stock-portfolio data comes in; a bank-feed API is planned.

Today's connector is the **`entradex` CLI**, in **Zig 0.17.1**: read-only access to a DNSE EntradeX brokerage account. It wraps the EntradeX web app's internal (reverse-engineered, undocumented) endpoints using the normal username/password login, plus one call to DNSE's official HMAC-signed OpenAPI. The CLI keeps the name `entradex` because it is DNSE-specific.

## Commands

```sh
zig build                         # → zig-out/bin/entradex
zig build test --summary all      # unit tests (endpoints, util, flag parsing)
zig build -Doptimize=ReleaseSafe
./zig-out/bin/entradex help
```

Exercise the real HTTP path without touching DNSE:

```sh
python3 tests/mock_server.py 8765 &
export ENTRADEX_BASE_URL_OVERRIDE=http://127.0.0.1:8765 ENTRADEX_HOME=/tmp/edx
echo demo | ./zig-out/bin/entradex login --username demo --password-stdin
./zig-out/bin/entradex deals --pretty
curl -s http://127.0.0.1:8765/__log      # requests the mock received (method, path, auth prefix)
```

## Layout

| File | Role |
|---|---|
| `build.zig` | builds `entradex` from two modules; `entradex` may import only `core` |
| `src/core/` | shared, **network-free** helpers: `dates` (Vietnam-local, fixed UTC+7; RFC 1123), `jwt` (`exp` decoding), `signature` (DNSE OpenAPI HMAC signing), `term` (stdout, no-echo prompt, `fail`), `config` (config dir, 0600 files). A test in `root.zig` fails if any core file mentions the network |
| `src/entradex/main.zig` | arg parsing, command dispatch, login/status/use/logout, `endpoints`/`url`/`raw` |
| `src/entradex/endpoints.zig` | **declarative endpoint table** + `buildUrl`. One row per data command |
| `src/entradex/http.zig` | the only network code: `login()` (POST) and `get()` (bearer GET) |
| `src/entradex/session.zig` | `~/.config/entradex/session.json` (0600): token, default account, created_at |
| `src/entradex/openapi.zig` | official OpenAPI client (`entradex openapi accounts`), GET only; signing comes from `core.signature` |
| `.claude-plugin/marketplace.json` | makes the repo a plugin marketplace (`/plugin install wealthdesk@wealthdesk`) |
| `plugins/wealthdesk/` | Claude plugin: DNSE MCP (declared inline in its `plugin.json`), 7 skills, strategy-guard hook |
| `plugins/wealthdesk/skills/entradex/SKILL.md` | agent skill: question → command → fields, safety rules |
| `tests/mock_server.py` | local mock of login + a few endpoints |

## Hard rules

- **Read-only, by construction.** `http.zig` exposes only `login` (POST to `/auth-service/login`) and `get`. Never add other methods, and never add order, `trading-token` or OTP endpoints. A unit test in `endpoints.zig` guards the table.
- **No redirects** (`redirect_behavior = .not_allowed`) so the bearer token only reaches the chosen host.
- **Never run `entradex login` with real credentials yourself,** and never ask for, echo or log the password or token. Hieu logs in himself. Read-only commands may run against his existing session only when he asks.
- No `--password` flag (shell history). The password comes from a no-echo prompt, `--password-stdin` or `ENTRADEX_PASSWORD`.
- Don't commit `session.json`, tokens, account numbers or custody codes (redact them in fixtures, docs and logs).
- `ENTRADEX_BASE_URL_OVERRIDE` is a test hook; keep the stderr warning when it's set.
- **`core` stays network-free**, and `entradex` imports only `core` (see `build.zig`). A future write/trading CLI (e.g. for the Lightspeed API) goes in `src/trade/` as a **separate executable** with its own HTTP layer, credentials and plugin. Never add its module to `entradex`'s imports, and never move write code into `core`.

## Adding an endpoint

1. Add a row to `endpoints.all` in `src/entradex/endpoints.zig`: `command`, `host` (`api`/`api-ds`/`api-bo`), `path` (use `{account}` / `{custody}` for path substitution), `params` with a `Source` (`account`, `custody`, `from_date`, `to_date`, `page_size`, `page_index`, `literal`, or `flag = "<cli flag>"`), `default_days`, `summary`, `returns`. Set `derivative = true` when the account is the derivative sub-account (it then never falls back to the stock default).
2. If it introduces a new optional flag, add the name to `named_flags` in `main.zig`.
3. Add a `buildUrl` test, update the README command table and `plugins/wealthdesk/skills/entradex/SKILL.md`. If the new data helps a workflow, reference it from the relevant plugin skill (e.g. `portfolio-review`, `rebalance-plan`).

Endpoint inventory with response fields: see the Wealth Management project doc `portfolio/entradex-api-notes.md` (or `entradex endpoints --json`).

## Plugin (plugins/wealthdesk)

- **Scope:** wealth management across all data sources, not one broker. Keep skill wording source-neutral where it can be ("your holdings", "your accounts"), and put source-specific detail in that source's connector skill (e.g. `entradex`).
- **New data source** (e.g. a bank feed): add it as its own read-only connector (MCP server or CLI under `src/<name>/` importing `core`) with its own skill; add a row to the "Data sources" table in `plugins/wealthdesk/README.md`; never give a connector write or money-moving actions.

- Runs in both Claude Code and the Claude app, but the `entradex` CLI is **Claude Code only** (local binary + local session). Every skill must keep working without it (fall back to `holdings.md` + DNSE MCP prices). Keep the "Where it runs" table in `plugins/wealthdesk/README.md` in sync.
- Skills: `entradex`, `portfolio-review`, `rebalance-plan`, `stock-research`, `thesis`, `sector-cycle`, `market-brief`. User rules live outside the plugin in `portfolio/ips.yaml`, `theses.yaml`, `holdings.md` (claude.ai Project docs, `$WEALTHDESK_HOME` (legacy `$DNSE_WEALTH_HOME`), or `./portfolio`). Templates are in the skills' `references/`.
- DNSE MCP (`https://mcp.dnse.com.vn/mcp`, EntradeX OAuth) is declared inline in `plugin.json` under `mcpServers`; there is no `.mcp.json`.
- `hooks/hooks.json` blocks DNSE `strategy_create|save|rename|delete|activate|deactivate`. Keep it unless Hieu asks otherwise.
- Never add personal data (holdings, account numbers, targets) to the plugin; it must stay shareable.
- Validate with `claude plugin validate .` from the repo root (checks the marketplace and the plugin), and bump `version` in both `plugin.json` and `marketplace.json` when skills change.

## Zig 0.17 gotchas found so far

- `main(init: std.process.Init)`: use `init.arena`, `init.gpa`, `init.io`, `init.environ_map`, `init.minimal.args.toSlice(arena)`.
- **`std.http.Client.fetch` accepts `privileged_headers` but never writes them.** Send auth via `.headers = .{ .authorization = .{ .override = "Bearer …" } }`.
- File I/O goes through `std.Io.Dir.cwd()` with an `io` argument; permissions use `.fromMode(0o600)`, and `createFile` only applies them to new files (we also call `setPermissions`).
- Signed ints with width/fill formatting print a `+` sign (`{d:0>2}` on `i64` gave "+59"); cast to unsigned first.
- stdin line: `Io.File.stdin().reader(io, &buf)` then `.interface.takeDelimiter('\n')`; echo off via `std.posix.tcgetattr/tcsetattr` with `lflag.ECHO = false`.

## Open items

1. **First real run:** `entradex login`, `deals --pretty`, `nav-history`, `orders`, `cash`. Confirm the `deals` list key (`deals` per DNSE v1 docs) and the `accounts[].id` shape used by `firstAccount()`.
2. **Date format:** sent as `YYYY-MM-DD`, unverified for the internal endpoints. If rejected, find the working format with `--param fromDate=…`, then fix the defaults in `endpoints.zig`.
3. **`pnl --type/--range` values** are unknown (they mirror the web UI tabs). Read them in DevTools once and set sensible defaults.
4. **Daily snapshot job** for the home server: after the close, run `deals`, `nav-history`, `cash`, `corporate-actions`, strip account numbers, and write a snapshot that the weekly portfolio review reads. Probably a `snapshot` command that writes one JSON bundle.
5. Optional: `--format table` for `deals`, and pagination helpers (`--all`) for `orders`/`cash`.
