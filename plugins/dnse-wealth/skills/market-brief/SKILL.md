---
name: market-brief
description: This skill should be used when the user asks about the state of the Vietnamese stock market — "how's the market", "market brief", "is the market overheated", "what's driving VN-Index", "foreign flows", "market breadth", "should I be more cautious" — or for the market-conditions part of a monthly review. Summarises cash flow, sentiment, valuation, index drivers, breadth, derivatives positioning and macro, to set how cautious to be, not what to buy.
---

# Market brief

A short read on Vietnamese market conditions. The aim is to judge the backdrop (cautious / neutral / constructive), which affects how strictly the user applies their buy-more policy. It's not a stock-picking tool and never a timing call for the whole account.

## Gather (call independent tools in parallel)

| Area | Source |
|---|---|
| Cash flow, sentiment, valuation, index influencers | DNSE MCP `market_get_overview` |
| Who moved the index | DNSE MCP `market_get_stock_influences` for VNINDEX and VN30 |
| Index trend | DNSE MCP `price_get_history` for VNINDEX, VN30 (and VNMID if available via `market_list_index_codes`) |
| Sector breadth | DNSE MCP `sector_get_overview` |
| Derivatives positioning | DNSE MCP `price_list_derivative_contracts` → `price_get_derivative_net_transaction` (net by investor type), `price_get_derivatives` |
| Macro (not in the MCP) | Web search: SBV policy and interbank rates, USD/VND, margin debt balance, foreign net buying YTD, FTSE/MSCI upgrade news. Cite sources and dates |

## Compute (in Python)

- VN-Index 1W/1M/3M/YTD returns; distance from 52-week high; 50- and 200-day moving averages from the OHLC history.
- Concentration of index gains: share of the move explained by the top 5 influencers (a narrow rally is weaker than it looks).
- Turnover vs its 20-day average if the overview exposes it.

## Read the backdrop

Score each as supportive / neutral / headwind, with the evidence:
1. **Trend:** index vs its moving averages; drawdown from high.
2. **Breadth:** narrow (few large caps) vs broad participation.
3. **Liquidity and leverage:** turnover trend, margin debt (high and rising = fragile).
4. **Valuation:** market P/E and P/B from the overview vs recent history.
5. **Flows:** foreign net buying/selling; derivatives positioning.
6. **Macro:** rates, FX.

Overall: **cautious**, **neutral** or **constructive**, with the two strongest reasons.

## Output

```
Market brief — <date>
Backdrop: cautious / neutral / constructive — two reasons
| Area | Reading | Evidence |
What this means for your rules: e.g. "cautious → stick strictly to buy_more_policy; prefer routing new money to core"
Watch next: up to 3 dated items (rate decisions, index reviews, earnings season)
Sources.
Context for applying your rules, not a market-timing call or financial advice.
```

Keep under ~350 words. Don't repeat news the user already gets from a daily news brief; focus on conditions.
