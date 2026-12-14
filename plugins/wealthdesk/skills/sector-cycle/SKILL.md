---
name: sector-cycle
description: This skill should be used when the user asks about Vietnamese sector or industry cycles — "which sectors are in an upcycle", "monthly sector scorecard", "is steel bottoming", "where are banks in the cycle", "sector rotation" — or when a monthly review or the thesis/buy-more policy needs a sector's phase. Scores sectors on four signals and assigns a cycle phase, to tilt the satellite sleeve only.
---

# Sector cycle scorecard

Score each relevant sector and assign a phase: **early recovery**, **expansion**, **late**, or **contraction**. The scorecard tilts which satellite stocks the user holds or adds; it never decides how much of the account is invested.

## Scope

Default sectors: those the user holds (from the entradex skill or `holdings.md`) plus any on their watchlist; otherwise the main sectors in `references/sector-drivers.md`. The user can name specific sectors.

## Four signals per sector

| Signal | Source | Scoring |
|---|---|---|
| **Driver trend** | Web search for the driver indicators in `references/sector-drivers.md` (cite each source and date) | +1 improving · 0 flat · −1 worsening, over the last 3–6 months |
| **Earnings momentum** | DNSE MCP `financial_get_business_result` for the 3–5 largest names in the sector: latest quarter YoY profit growth vs the prior quarter's YoY | +1 accelerating · 0 stable · −1 decelerating/negative |
| **Valuation** | DNSE MCP `financial_get_index` for the same names (P/B, P/E) vs their peer median and vs the market | +1 cheap · 0 fair · −1 expensive; only one year of price history is available, so say so rather than inventing long-run ranges |
| **Relative strength** | DNSE MCP `sector_get_overview`, `sector_get_volatility_chart` (1M/3M/1Y), or `price_get_history` of sector leaders vs VNINDEX | +1 outperforming over 3 and 6 months · 0 mixed · −1 underperforming |

Compute everything in Python. Use `sector_list_catalog` to find sector codes.

## Phase rules

- **Early recovery:** driver improving, earnings still weak but less negative, valuation cheap, relative strength turning up.
- **Expansion:** driver and earnings improving, valuation fair, relative strength positive.
- **Late:** earnings still strong but decelerating, valuation expensive, driver flattening, relative strength fading.
- **Contraction:** driver and earnings worsening, relative strength negative; valuation may look cheap on peak earnings.

When the signals conflict, say which one is the outlier and lower the confidence. Don't force a phase.

## Output

```
Sector cycle — <month YYYY>
| Sector | Driver | Earnings | Valuation | Rel. strength | Phase (confidence) | Change vs last month |
One line per sector: the key evidence with source.
Implications for your holdings: for each held sector, how the phase interacts with ips.yaml buy_more_policy (e.g. "late → no adds to HSG").
Sources.
Analysis to tilt satellites, not financial advice.
```

If a Projects tool is available, save as `portfolio/sector-cycle/<YYYY-MM>.md` so next month can show the change.
