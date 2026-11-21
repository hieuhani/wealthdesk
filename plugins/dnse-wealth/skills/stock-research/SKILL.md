---
name: stock-research
description: This skill should be used when the user asks to research or analyse a Vietnamese stock — "research MWG", "is HSG still worth holding", "compare ACB with its peers", "what's going on with DCM", "valuation of FPT", "should I add to X" — or when the thesis skill needs a fact base. Builds a one-page fact sheet from DNSE MCP company, financial, price and sector data, with the user's position and rules alongside.
---

# Stock research

Produce a factual one-pager on a listed Vietnamese stock. Facts first, sourced from DNSE MCP; any judgement is framed against the user's own rules and thesis, never as a buy/sell recommendation.

## Gather (DNSE MCP tools; call independent ones in parallel)

| Section | Tools |
|---|---|
| Business and ownership | `company_get_profile_with_news` (profile, management, shareholders, recent news) |
| Results | `financial_get_business_result_catalog` → `financial_get_business_result` (quarterly and annual history); `financial_get_report_summary` |
| Valuation and ratios | `financial_get_index` |
| Price | `price_get_history` for the symbol and VNINDEX (daily OHLC, past year) |
| Peers | `company_get_related_symbols`, then `financial_get_index` and `price_get_history` for the 3–5 closest peers |
| Events | `company_get_company_events` (dividends, AGMs, issues, insider/major-holder activity) |
| Sector context | `sector_list_catalog` → `sector_get_overview` for the stock's sector |
| Covered warrants (optional) | `company_get_covered_warrants` |

For macro or commodity drivers the MCP doesn't cover (steel, urea, hog prices, rates), use web search and cite the source.

User context: the user's position from the entradex skill (quantity, breakeven, unrealized %), and the stock's entry in `theses.yaml` if one exists.

## Compute (in Python)

- Revenue and profit growth: latest quarter YoY, trailing 4 quarters vs prior 4; margin trend.
- Valuation vs peers (P/E, P/B, ROE from `financial_get_index`): median and the stock's rank.
- Price: 1M, 3M, 6M, 12M return vs VN-Index; drawdown from 52-week high; average daily traded value vs the user's position size (liquidity).
- Only one year of price history is available from `price_get_history`; don't claim longer-term valuation ranges from it.

## Output

```
<SYMBOL> — <company>, <sector> · <date>
Snapshot: price, market cap, P/E, P/B, ROE, 52w range
Your position: qty (sellable), breakeven, unrealized %, weight — or "not held"
Business: 2–3 sentences
Results: table of the last 4–6 quarters (revenue, net profit, margin, YoY) + one-line read
Valuation vs peers: small table + one-line read
Price vs VN-Index: returns table + drawdown
Upcoming events: dates
Against your rules: review trigger status, position-size limit, thesis kill criteria hit or not
Open questions: what would change the picture
Sources: DNSE MCP tools used; web sources linked
Facts and rule checks, not financial advice.
```
