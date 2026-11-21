---
name: rebalance-plan
description: This skill should be used when the user asks "should I rebalance", "where should this month's money go", "how much should I buy or sell to get back to target", "plan my contributions", "how big can this position be", or after a portfolio review finds a band breach. Produces a rule-based plan of contributions and trades sized to the user's ips.yaml; never places orders.
---

# Rebalance plan

Turn drift against `ips.yaml` into concrete numbers. New money first, selling last. The output is a plan for the user to act on in EntradeX; never place, stage or simulate orders through any tool.

## Inputs

- Rules: `ips.yaml` (locate it as the portfolio-review skill describes).
- Holdings and cash: entradex skill (`entradex deals`, `entradex balance`), else `holdings.md` with its date.
- Prices: `entradex deals` `marketPrice`, else DNSE MCP `price_get_history` (latest close).
- New money this month: `context.monthly_to_stock_account_vnd`, unless the user gives another amount.
- Locked shares: `accumulateQuantity − tradeQuantity` in `deals`, plus any ESOP schedule in `legacy_concentration`. Locked shares can't be sold; exclude them from sell candidates.

## Steps (compute in Python)

1. **Current state:** value per layer and per stock; weights vs targets and bands; sector weights including any legacy position.
2. **Contribution routing (default plan):** allocate the new money to the most underweight layer first (`contributions.routing`), then the next. Never route new money into a stock or sector that is over its cap or under review.
3. **Band breaches:** only if a layer is still outside its band after the contribution, compute the trade needed to return to the band edge (not the exact target) to minimise turnover.
4. **Sizing check for any buy:** `max_position = account_value × risk_per_satellite_pct ÷ distance_to_review_level`, also capped by `max_single_stock_pct`. Round share quantities down to the 100-share board lot.
5. **Costs:** estimate the fee rate from `entradex fees` (`totalFeeAmount ÷ totalExeAmount`) or recent `entradex orders` (`dnseFee` + `exchangeFee` relative to `fillValue`), plus the tax on sales (look up the current rate; don't assume it). `entradex calendar` gives `t2` (when sale proceeds settle) and `dividendTaxRate`. Without the CLI (Claude app), use a fee rate from `holdings.md` or `ips.yaml`, or ask the user. Label it an estimate, and count settlement as T+2 trading days. Show the total cost of the plan.
6. **Legacy position:** apply `legacy_concentration.decision`. If it's PENDING, show how its weight evolves under contributions alone over 12/24/36 months, but don't propose selling it.

## Output

```
Rebalance plan — <date>
Summary: one sentence (e.g. "Within bands: route 40M to core; no trades.")
Now vs target: table of layers (value, %, target, band, status)
This month's new money: where it goes, VND and shares (rounded to 100), with the rule behind each line
Trades (only if a band is still breached): symbol, side, shares, approx. VND, rule, est. cost
Sizing limits: max position per candidate
Locked / excluded: what can't be sold and why
Not financial advice; the user places any orders themselves.
```

If nothing is outside its bands, say so plainly; "do nothing except invest the new money as routed" is a valid and common plan.
