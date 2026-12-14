# wealthdesk

Personal wealth management with Claude: your whole financial picture, checked against rules you wrote yourself. Portfolio management is the first main feature; more parts of your finances join as data sources are added.

## Data sources

| Area | Source | Status |
|---|---|---|
| Stock portfolio (Vietnam) | DNSE MCP + the `entradex` CLI | Available |
| Bank accounts and cash flow | a bank-feed API | Planned |

Each source is a connector: an MCP server, or a read-only CLI with its own skill. The planning skills read from whichever connectors are present and fall back to your own snapshot files when one isn't.

## Stock portfolio

The stock features combine:

- **DNSE MCP** (`https://mcp.dnse.com.vn/mcp`): market, company, financial, price, sector, derivatives and strategy data (42 tools, sign-in with EntradeX OAuth).
- **`entradex` CLI** (optional, local): your positions with real cost basis, cash, account value history, orders, cash flows and dividends, read-only.
- **Your written rules**: `ips.yaml` (investment policy) and `theses.yaml` (reason to own each stock).

Nothing in this plugin places orders or moves money.

## Where it runs

The plugin installs in both **Claude Code** and the **Claude app** (claude.ai on the web, desktop or mobile). The **`entradex` CLI works only in Claude Code on your own machine.** It is a local binary that reads the session file `entradex login` saved, and only Claude Code can run shell commands there.

| | Claude Code (terminal, IDE, or the Code tab in the desktop app) | Claude app (claude.ai chat, desktop chat, mobile) |
|---|---|---|
| Skills | Yes | Yes |
| DNSE MCP market data | Yes (OAuth on first use) | Yes (add it as a connector) |
| `entradex` CLI: live positions, real cost basis, cash, NAV history, orders, fees | Yes, after you build it and run `entradex login` | **No.** There is no shell on your machine |
| Holdings come from | `entradex deals` / `balance` (live) | your `holdings.md` snapshot + DNSE prices |
| Portfolio rules (`ips.yaml`, …) | `$WEALTHDESK_HOME` or `./portfolio` | claude.ai Project docs |
| Strategy guard hook | Enforced | Not run (hooks are a Claude Code feature); see [Safety](#safety) |

Claude Code on the web and other cloud sessions run on a remote machine that has neither the binary nor your session, so they work like the Claude app column.

**What you lose without the CLI:**

- Real cost basis (`breakEvenPrice`, incl. fees and tax) and sellable vs locked quantity. You get these only if you write them in `holdings.md`.
- Cash balance, account value history and drawdown.
- Order history, fees paid and the stock-picking scorecard (`efficiency`) in monthly reviews.
- Dividends and rights on your own holdings, and the trading calendar (T+2 date, dividend tax rate).

Every skill still works and falls back to `holdings.md`. Each answer states the snapshot's date. A simple routine: refresh `holdings.md` from Claude Code ("update my holdings.md from entradex") and keep the copy in your claude.ai Project up to date.

## Skills

| Skill | Use it for |
|---|---|
| `portfolio-review` | Weekly/monthly check against your rules: breaches, stocks under review, material news, max 3 actions |
| `rebalance-plan` | Where this month's money goes; trades only if a band is still breached; position-size limits |
| `stock-research` | One-page fact sheet: results, valuation vs peers, price vs VN-Index, events, your position |
| `thesis` | Write or review a stock's reason-to-own, kill criteria and review level |
| `sector-cycle` | Monthly sector scorecard (driver, earnings, valuation, relative strength → phase) |
| `market-brief` | Market backdrop: trend, breadth, liquidity/leverage, valuation, flows, macro |
| `entradex` | Live account data through the `entradex` CLI (**Claude Code only**) |

Try: "review my portfolio", "where should this month's 40M go", "research HSG", "is my DBC thesis broken", "monthly sector scorecard", "how's the market".

## Setup

1. **Install the plugin.** It lives in the `wealthdesk` repo, which is also a plugin marketplace:
   ```
   /plugin marketplace add hieuhani/wealthdesk              # from GitHub
   /plugin marketplace add ~/Code/hieuhani/wealthdesk       # or from a local clone, while developing
   /plugin install wealthdesk@wealthdesk
   ```
   In the Claude app, install the packaged `.plugin` file instead.
2. **Connect DNSE MCP**: on first use you'll be sent to the EntradeX sign-in page to approve access. Reconnect the same way when the session expires. In the Claude app you can also add it under Settings → Connectors with the URL above.
3. **Optional, Claude Code only, for live account data:** from the repo root run `zig build -Doptimize=ReleaseSafe --prefix ~/.local` so `entradex` is on your `PATH`, then run `entradex login` yourself. Skip this step in the Claude app. The skills then use your `holdings.md` snapshot plus DNSE prices (see [Where it runs](#where-it-runs)).
4. **Your rules:** the skills look for a `portfolio/` folder with `ips.yaml`, `theses.yaml` and `holdings.md`:
   - in a claude.ai Project's docs, or
   - in `$WEALTHDESK_HOME`, or
   - in `./portfolio` of the current folder.

   Templates: `skills/portfolio-review/references/ips-template.yaml` and `skills/thesis/references/theses-template.yaml`. Ask "set up my portfolio rules" to create them.

## Environment variables

| Variable | Purpose |
|---|---|
| `WEALTHDESK_HOME` | Optional folder holding `ips.yaml`, `theses.yaml`, `holdings.md` (`DNSE_WEALTH_HOME` is still read) |
| `ENTRADEX_HOME` | Optional; where the `entradex` CLI keeps its session (Claude Code only) |

No API keys are needed: DNSE MCP uses OAuth, and the CLI uses your own login.

## Safety

- **DNSE strategies are read-only.** A hook blocks `strategy_create`, `strategy_save`, `strategy_rename`, `strategy_delete`, `strategy_activate` and `strategy_deactivate`. Listing strategies, templates, backtest results, signals and performance still works. If backtests turn out to need a draft from `strategy_create`, remove `create` from the matcher in `hooks/hooks.json`. Hooks run in Claude Code; in the Claude app, the skills' instructions are the guard, so keep DNSE's per-tool approval set to "Needs approval" for those tools.
- **Credentials stay with you.** Claude never asks for your EntradeX password; you sign in to DNSE MCP and to `entradex` yourself.
- **Every recommendation cites a rule** from your `ips.yaml`, defaults to "no action", and is not financial advice.

## Known gaps

- DNSE MCP price history covers one year (daily OHLC). Longer valuation history needs another source.
- DNSE MCP has no commodity or macro data. The sector-cycle and market-brief skills use web search for those.
- The `entradex` CLI uses undocumented web endpoints that can change.

## Privacy

DNSE MCP is operated by DNSE; see its data protection notice: https://hdsd.dnse.com.vn/san-pham-dich-vu/dnse-mcp/bao-ve-du-lieu-ca-nhan-va-bao-mat-cho-tien-ich-dnse-mcp. This plugin stores nothing itself; your rules and holdings stay in your own `portfolio/` files.
