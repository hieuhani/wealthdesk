---
name: portfolio-review
description: This skill should be used when the user asks for a portfolio review, weekly or monthly check, "how is my portfolio doing", "check my portfolio against my rules", "any rule breaches", or when a scheduled run asks for the weekly portfolio review. Checks holdings against the user's written investment rules (ips.yaml), reports breaches, stocks under review, material news, and at most three rule-based actions.
---

# Portfolio review

Check the portfolio against the user's own written rules and report what needs attention. The default outcome is "no action". Never place orders, and never present output as financial advice.

## 1. Load the rules and holdings

Find the portfolio docs in this order and use the first that exists:
1. A claude.ai Project doc folder `portfolio/` (read with the Projects tool if available).
2. `$WEALTHDESK_HOME/` on disk (older setups: `$DNSE_WEALTH_HOME/`).
3. `./portfolio/` in the current folder.

Files: `ips.yaml` (rules), `theses.yaml` (reason to own each stock), `holdings.md` (last snapshot). If `ips.yaml` is missing, offer to create one from `references/ips-template.yaml` and stop the review until the user has filled in their targets: a review without written rules is just opinion.

Holdings: prefer live data from the entradex skill (`entradex deals`, `balance`, `nav-history`). Otherwise use `holdings.md` and state its date.

If `entradex` is available, run `entradex calendar` first: when today isn't a trading day, compare against `currentTradingDate` (the last session) and say so.

Prices: live from `entradex deals`, or DNSE MCP `price_get_history` (daily OHLC, past year) for each symbol plus VNINDEX, VN30.

## 2. Compute (in Python, never by hand)

- Market value, weight and unrealized % vs breakeven per stock; aggregate lots of the same symbol.
- Layer split (core funds/ETFs, satellite stocks, cash) vs `ips.yaml` targets and bands. Exclude any `legacy_concentration` position from layer targets but include it in sector caps.
- Sector exposure: classify each symbol with DNSE MCP `company_get_profile` (cache the sector in `holdings.md`).
- 1-week and since-last-review change per holding vs VN-Index.
- With `nav-history`: account drawdown from peak, skipping gap days (a day where `stockValue` is missing or drops sharply and recovers the next day). Full account value = `nav-history` + `golden-egg-history` + `derivative-history`.

## 3. Check every rule

For each rule in `ips.yaml`, compare the metric with its threshold and list breaches only: layer bands, single-stock and sector caps, satellite count, minimum position size, margin, review triggers (price vs breakeven, 3-month underperformance vs VN-Index, events).

For each stock past a review trigger, apply the `cut_loss_policy` steps in order, and compare the stock's move with its sector peers (`company_get_related_symbols` + `price_get_history`) to separate stock-specific problems from market-wide ones. Flag satellites with no entry in `theses.yaml`.

## 4. Material news (holdings only)

For each holding, prioritising the largest position, anything under review and anything with a corporate action: DNSE MCP `company_get_profile_with_news` and `company_get_company_events`. Keep only items that touch a thesis, a kill criterion or an upcoming date (earnings, ex-dividend, ESOP unlock, AGM). Don't write a general market recap; the market-brief skill does that.

## 5. Monthly section (first review of each month)

Add: month-on-month change vs VN-Index, contribution of the largest position vs the rest, layer drift trend, and where this month's new money goes under `contributions.routing` (hand off to the rebalance-plan skill for numbers).

With `entradex` available, add a **stock-picking scorecard**: `entradex efficiency` for `month`, `month3` and `year` (period return, ranking, win rate, average size of wins vs losses, most-traded symbol) and `entradex fees` (fees paid and turnover). Read it against the question the rules care about: are the individually picked stocks beating what the same money would have done in core funds/ETFs?

## Output

```
Portfolio review — <date>
Bottom line: 1–2 sentences.
Numbers: account value · week change vs VN-Index · largest position weight · top sector weight · layers vs targets
Rule check: breaches only, one line each (rule · metric · value · threshold)
Under review: each triggered stock · which policy step applies · what the user must decide
Holdings news: material items with source and one clause on why it matters
Actions (max 3): each tied to a rule — or "No action this week — rules are within bounds."
Open decisions: anything pending in ips.yaml (TODOs, PENDING decisions, missing theses, missing cost data)
Rule-based monitoring, not financial advice; the user makes every decision.
```

Keep it under ~450 words. If a Projects tool is available, save the report as `portfolio/reviews/<YYYY-MM-DD>.md`.
