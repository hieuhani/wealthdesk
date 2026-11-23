# entradex

Read-only CLI for a DNSE **EntradeX** account, written in Zig 0.17.

It talks to the same endpoints the EntradeX web app uses (reverse-engineered, undocumented), authenticated with your normal username/password. It **cannot place, modify or cancel orders**: the HTTP layer only knows how to POST the login form and send authenticated GETs. It also keeps the original HMAC client for DNSE's official OpenAPI (`entradex openapi accounts`).

> These internal endpoints can change without notice. If a command starts returning 404 or a different shape, check the request in the web app's DevTools and update the row in `src/entradex/endpoints.zig`.

## Build

```sh
zig build                                   # debug build → zig-out/bin/entradex
zig build -Doptimize=ReleaseSafe            # release build
zig build test                              # unit tests
cp zig-out/bin/entradex ~/.local/bin/       # or anywhere on PATH
```

## Sign in

```sh
entradex login                                    # prompts; password typed with echo off
entradex login --username 064Cxxxxxx              # prompts for the password only
op read "op://Private/DNSE/password" | entradex login --username you@example.com --password-stdin
```

- Username can be your email, phone or custody code (`--username`, `ENTRADEX_USERNAME`, or prompt).
- The password is read from `ENTRADEX_PASSWORD`, `--password-stdin` or a no-echo prompt. There is deliberately **no `--password` flag**, so it never lands in shell history.
- The JWT (valid ~8h) and your default sub-account are saved to `~/.config/entradex/session.json` with mode `0600` (override the directory with `ENTRADEX_HOME` or `XDG_CONFIG_HOME`). The password is never stored.
- The token is only for read-only calls. Trading needs a separate OTP token, which this tool never requests.

```sh
entradex status        # session file, default account, token expiry (no network)
entradex use <account> # change the default sub-account
entradex logout
```

## Commands

| Command | What it returns | Default window |
|---|---|---|
| `me` | user profile | |
| `accounts` | sub-accounts (`accounts[].id` is the account number) | |
| `balance` | cash, available, withdrawable, NAV | |
| `assets` | full asset snapshot (its `costPriceVM` is **not** the real cost) | |
| `deals` | open positions with **real cost basis** (`breakEvenPrice`, incl. fees/tax), sellable vs locked quantity | |
| `nav-history` | daily account value: `netAssetValue`, `totalCash`, `stockValue`, `totalDebt` | 180d |
| `pnl` | daily P&L vs VN-Index (needs `--type`, `--range`) | |
| `orders` | order history: fills, average price, fees, tax | 90d |
| `deal-history` | closed deals | 365d |
| `realized` | realized profit report | 365d |
| `cash` | cash statement: deposits, withdrawals, dividends, fees | 90d |
| `corporate-actions` | dividends/rights on your holdings | |
| `golden-egg` | "Trứng vàng" fixed-income product | |
| `market-events` | market-wide corporate action calendar | |
| `calendar` | trading calendar: current/next trading day, T+2 date, dividend tax rate | |
| `efficiency` | scorecard per period (week…5Y): return, ranking, win rate, biggest win/loss, most-traded symbol | |
| `weekly-pnl` | weekly P&L split by stocks / Trứng vàng / derivatives | |
| `fees` | lifetime fees, turnover, order count (uses your custody code) | |
| `golden-egg-history` | daily Trứng vàng balance and interest | 180d |
| `golden-egg-terms` | rates of the Trứng vàng products you hold | |
| `golden-egg-catalog` | Trứng vàng terms currently offered | |

**Derivatives.** These commands use your *derivative* sub-account and never fall back to the stock default. Set it once with `entradex use --derivative <account>`, or pass `--account` / `ENTRADEX_DERIVATIVE_ACCOUNT`.

| Command | What it returns | Default window |
|---|---|---|
| `derivative-deals` | open positions | |
| `derivative-orders` | order history with fee totals | 90d |
| `derivative-deal-history` | closed deals, `totalPnl` | 365d |
| `derivative-payments` | daily settlement: net P&L, tax/fees, collateral fee | 30d |
| `derivative-history` | daily account value | 180d |
| `derivative-cash` | cash account | |
| `derivative-loan-packages` | margin rates and fee schedules | |
| `derivative-report` | margin cash ledger (uses custody code) | 30d |
| `efficiency-derivative` | derivatives scorecard per period | |

```sh
entradex deals --pretty
entradex orders --symbol DSE --from 2026-01-01
entradex nav-history --days 365
entradex cash --to 2026-10-31 --days 31
entradex corporate-actions --symbol MSN
```

Common flags: `--account`, `--custody` (custody code; otherwise `ENTRADEX_CUSTODY_CODE`, the session, or looked up once from `me` and cached), `--from/--to` (YYYY-MM-DD), `--days`, `--page-size`, `--page`, `--pretty`, and `--param key=value` to override or add any query parameter (repeatable).

Tools for exploring:

```sh
entradex endpoints            # every endpoint, its URL template and params
entradex endpoints --json     # same, machine-readable (used by the agent skill)
entradex url orders --days 7  # print the URL without calling it
entradex raw '/deal-service/deals?accountNo={account}' --host api
```

Output is the API's JSON on stdout; messages go to stderr. Exit codes: `0` ok, `1` error, `2` not logged in / session expired, `3` HTTP error.

## Things to verify on first run

Parameter **names** were captured from the web app; some **value formats** were not:

- Dates are sent as `YYYY-MM-DD`. If an endpoint wants another format, pass it explicitly, e.g. `--param fromDate=01/11/2026`.
- `fees` is assumed to be on the `api` host (`/trade-analytics/fee-statistics/{custody}`); if it 404s, try `entradex raw '/trade-analytics-api/…' --host api-ds`.
- `efficiency`, `weekly-pnl` and `efficiency-derivative` send `txnDate` = `--to` (default today).
- `pnl --type/--range`: values mirror the web UI tabs (overview / stock / derivative; 1W…5Y) but the exact strings are unconfirmed. Read them from DevTools once and pass them with `--type`/`--range`.

When you confirm a format, update the defaults in `src/entradex/endpoints.zig`.

## Claude plugin: dnse-wealth

`plugins/dnse-wealth/` is a Claude plugin that pairs this CLI with DNSE's MCP server (market, company, financial, sector and strategy data). It adds skills for portfolio reviews against your written rules, rebalancing plans, stock research, theses, sector cycles and market briefs. Its `entradex` skill (`plugins/dnse-wealth/skills/entradex/SKILL.md`) tells Claude which CLI command answers which question.

This repo is also a plugin marketplace, so in Claude Code:

```
/plugin marketplace add ~/Code/hieuhani/entradex     # or <owner>/entradex once it's on GitHub
/plugin install dnse-wealth@entradex
```

The plugin also runs in the Claude app (claude.ai web, desktop or mobile), but **this CLI only works in Claude Code on your own machine**, because only Claude Code can run local commands. In Claude Code, put the CLI on your PATH (`zig build -Doptimize=ReleaseSafe --prefix ~/.local`) and run `entradex login` yourself. In the Claude app, or wherever the CLI isn't installed, the plugin uses DNSE market data plus your `portfolio/holdings.md` snapshot. See `plugins/dnse-wealth/README.md` for setup, the DNSE sign-in and the strategy guard.

## Testing without hitting DNSE

`tests/mock_server.py` mocks the login and a few endpoints. `ENTRADEX_BASE_URL_OVERRIDE` redirects every host to it (the CLI prints a warning whenever it's set):

```sh
python3 tests/mock_server.py 8765 &
export ENTRADEX_BASE_URL_OVERRIDE=http://127.0.0.1:8765 ENTRADEX_HOME=/tmp/edx
echo demo | ./zig-out/bin/entradex login --username demo --password-stdin
./zig-out/bin/entradex deals --pretty
```

## Official OpenAPI

```sh
ENTRADEX_API_KEY=... ENTRADEX_API_SECRET=... entradex openapi accounts
```

## Layout

```
build.zig                    two modules: core + entradex (entradex may import only core)
src/core/                    shared, network-free helpers: dates, JWT, HMAC signing, terminal, config files
src/entradex/main.zig        CLI parsing, commands
src/entradex/endpoints.zig   declarative endpoint table + URL builder (add endpoints here)
src/entradex/http.zig        login POST + bearer GET (no other methods, no redirects)
src/entradex/session.zig     session file (0600)
src/entradex/openapi.zig     official OpenAPI client (GET /accounts)
.claude-plugin/              marketplace.json (this repo is a plugin marketplace)
plugins/dnse-wealth/         Claude plugin: DNSE MCP + portfolio skills + the entradex skill
tests/                       mock server
```
