---
name: entradex
description: Read a DNSE EntradeX brokerage account through the read-only `entradex` CLI — positions with cost basis, cash, account value history, P&L, orders, cash flows, dividends, fees, trading scorecard, Trứng vàng, derivatives. Use for any question about the user's own EntradeX/DNSE portfolio or trades, and whenever another dnse-wealth skill needs live account data.
---

# EntradeX (read-only)

The `entradex` CLI wraps the EntradeX web app's read-only endpoints. Every data command prints the API's JSON to stdout and messages to stderr. It cannot trade, and you must never try to make it trade.

**Claude Code only.** The CLI is a local binary that uses the session saved on the user's machine. It's unavailable in the Claude app (claude.ai web, desktop chat, mobile) and in cloud sessions. There, don't attempt shell commands; use the fallback in step 0 and briefly tell the user that live account data needs Claude Code.

## Before the first call

0. Run `command -v entradex` (when you have a shell). If you have no shell or it isn't found (Claude app, cloud session, another machine), live account data isn't available here: use the user's `portfolio/holdings.md` snapshot (see the portfolio-review skill for where it lives), state its date, and take current prices from DNSE MCP `price_get_history`. Don't try to install or build the CLI unless the user asks.
1. Run `entradex status`.
   - Exit `0`: logged in; it shows the default account and how long the token lasts.
   - Exit `2`: not logged in or expired. **Ask the user to run `entradex login` themselves** in their terminal. Never ask for, type, or handle their password, and never set `ENTRADEX_PASSWORD` yourself.
2. If the user has several sub-accounts, `entradex accounts` lists them; pass `--account <id>` or use the default.

Exit codes for every command: `0` ok · `1` usage/local error · `2` not logged in / session expired (stop and ask the user to log in) · `3` HTTP error (body on stderr).

## Which command answers which question

| The user asks… | Run | Read these fields |
|---|---|---|
| "What do I hold?", "what's my cost?", "am I up or down on X?" | `entradex deals` | `deals[]`: `symbol`, `accumulateQuantity` (held), `tradeQuantity` (sellable now), `breakEvenPrice` (cost incl. fees+tax), `costPrice`, `averageCostPrice`, `marketPrice`, `unrealizedProfit` |
| "How much cash do I have?" | `entradex balance` | `totalCash`, `availableCash`, `withdrawableCash`, `netAssetValue`, `totalDebt`, `cashDividendReceiving` |
| "Total account value / allocation" | `entradex assets` | `totalValue`, `accounts[].equity.portfolio[]` (qty × marketPrice), cash. **Ignore its `costPriceVM`** (it resets to the reference price; use `deals` for cost) |
| "How has my account performed?", drawdown, returns | `entradex nav-history --days 365` | `data.<account>[]`: `time`, `netAssetValue`, `totalCash`, `stockValue`, `totalDebt` |
| "P&L vs VN-Index" | `entradex pnl --type <t> --range <r>` | `data.pnl[]` (`txnDate`, `dailyPnl`, `totalProfitAmount`, `totalLossAmount`), `data.pnlVnIndex[]` |
| "What did I buy/sell?", fees paid | `entradex orders --from YYYY-MM-DD [--symbol X] [--side NB\|NS]` | `data[]`: `transDate`, `symbol`, `side`, `fillQuantity`, `averagePrice`, `fillValue`, `dnseFee`, `exchangeFee`, `tax`, `orderStatus`; `total` |
| "How much have I deposited?", contributions | `entradex cash --from YYYY-MM-DD` | `items[]`: `transactionDate`, `transactionCode`, `transactionDesc`, `creditAmount`, `debitAmount`; `beginBalance`, `endBalance` |
| "Realized gains this year" | `entradex realized --from <Jan 1>` | `data[]`, `total` |
| Closed positions | `entradex deal-history --from YYYY-MM-DD` | `data[]`, `total` |
| Dividends / rights on my stocks | `entradex corporate-actions [--symbol X]` | `data[]`: `symbol`, `type`, `reportDate`, `actionDate`, `ratio`, `qty`, `amount`, `amountAfterTax`, `status` |
| Upcoming market-wide events | `entradex market-events` | event list |
| "Trứng vàng" balance | `entradex golden-egg` | per-account summary |
| "Am I a good stock picker?", win rate, overtrading | `entradex efficiency` | per period (`week`, `month`, `month3`, `month6`, `ytd`, `year`, `year3`, `year5`): `hieuSuatDauTu.hieuSuatChuKy` (period return), `.ranking`; `interestAndLoss.winRate`, `interestNumber`/`lossNumber`/`drawNumber`, `maxInterestAmount/Rate`, `maxLossAmount/Rate`, `sumNetProfitAmount`; `dealHistory.maxCntName` (most traded), `symbolMaxProfitName`, `minProfitName`, `sectorMaxProfitName` |
| "How did this week go?" | `entradex weekly-pnl` | P&L split by stocks / Trứng vàng / derivatives |
| "How much have I paid in fees?" | `entradex fees` | `totalFeeAmount`, `totalExeAmount` (turnover), `totalOrderCount`, `comparedFeeRate` |
| Trứng vàng history / yield | `entradex golden-egg-history`, `golden-egg-terms`, `golden-egg-catalog` | `date`, `totalAmount`, `totalInterest`; `savingsProduct.nominalAnnualInterestRate`; `bestNominalInterestRate` |
| "Is tomorrow a trading day?", settlement date, dividend tax | `entradex calendar` | `currentTradingDate`, `nextTradingDate`, `t2`, `dividendTaxRate` |
| Derivatives: positions, orders, closed deals, daily settlement, value history, cash, margin rates, ledger, scorecard | `derivative-deals`, `derivative-orders`, `derivative-deal-history`, `derivative-payments`, `derivative-history`, `derivative-cash`, `derivative-loan-packages`, `derivative-report`, `efficiency-derivative` | Needs the derivative account. If the command says none is set, ask the user which account from `entradex accounts` is the derivative one (they can run `entradex use --derivative <account>`) |
| Who am I logged in as | `entradex me` | profile |

Not sure which endpoint fits? `entradex endpoints --json` lists every command with its URL, parameters and response fields. `entradex url <command> [flags]` shows the exact request without sending it.

## Working with the output

- Save JSON to a file and compute with code (`jq`, Python). Don't do arithmetic on numbers in your head, and don't page large responses into the conversation.
  ```sh
  entradex deals > /tmp/deals.json
  python3 - <<'EOF'
  import json
  d = json.load(open('/tmp/deals.json'))['deals']
  for x in d:
      q = x['accumulateQuantity']; be = x['breakEvenPrice']; px = x['marketPrice']
      print(x['symbol'], q, x['tradeQuantity'], be, px, f"{(px/be-1)*100:.1f}%" if be else 'n/a')
  EOF
  ```
- Prices and amounts are in **VND**. Unrealized % = `marketPrice / breakEvenPrice − 1`.
- `breakEvenPrice` of `0` means the cost isn't recorded (common for ESOP or transferred-in shares). Say so; don't report it as +100%.
- `tradeQuantity < accumulateQuantity` means shares are locked (ESOP, or T+ settlement: check `t0/t1/t2ReceivingQuantity`).
- The same symbol can appear in several deals (lots); sum quantities and weight costs by quantity when reporting per-symbol totals.
- Dates: `--from/--to` take `YYYY-MM-DD` (Vietnam local); `--days N` sets the window. Default windows: nav-history 180d, orders 90d, cash 90d, realized and deal-history 365d.
- Pagination: `--page-size` (default 100) and `--page`. If `total` is larger than the rows returned, fetch more pages.
- If an endpoint rejects a parameter format, retry once with `--param key=value` (e.g. `--param fromDate=01/11/2026`), then report what worked so the default can be fixed in `src/entradex/endpoints.zig`.
- **Data gaps in history.** `nav-history` (and the web chart) can have days where stock value is missing, e.g. a day with only the Trứng vàng part. Before computing returns or drawdown, flag days where `netAssetValue` or `stockValue` drops sharply and recovers the next day, or is 0/missing. Skip or forward-fill them and say so; never report them as a real crash.
- The full account value is the sum of the stock account (`nav-history`), Trứng vàng (`golden-egg-history`) and derivatives (`derivative-history`).
- `pnl --type/--range` values are not confirmed; they mirror the web UI tabs (overview/stock/derivative; 1W, 1M, 3M, 6M, YTD, 1Y, 3Y, 5Y). If unsure, ask the user or try `nav-history` instead.

## Rules

- **Read-only.** Never construct requests to order, trading-token or OTP endpoints, and never use `raw` for anything except GET reads.
- **Credentials stay with the user.** Never print, log or copy the token from `session.json`; never read that file unless debugging an auth problem the user asked about.
- **Privacy.** Account numbers and custody codes are personal: redact them in anything shared or saved outside the user's own machine.
- **These are undocumented internal APIs.** If a command returns 404 or an unexpected shape, say the endpoint may have changed rather than guessing values.
- **Not advice.** Report numbers and rule checks; leave buy/sell decisions to the user.
