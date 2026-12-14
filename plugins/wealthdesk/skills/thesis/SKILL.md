---
name: thesis
description: This skill should be used when the user wants to write, review or update the reason they own a stock — "write a thesis for MSN", "why do I own DBC", "review my theses", "is my thesis on HSG broken", "set exit conditions for X" — or when a portfolio review flags a holding with no thesis or a triggered review level. Maintains theses.yaml entries with kill criteria, review levels, target weight and add conditions.
---

# Thesis

A thesis is the user's written reason to own a stock and the conditions that would end it. The cut/buy-more rules in `ips.yaml` only work against written theses. The user owns the reasoning: interview them, supply facts, and write their view down, rather than inventing a thesis for them.

Locate `theses.yaml` the same way the portfolio-review skill finds the portfolio docs; if it's missing, create it from `references/theses-template.yaml`.

## Write mode (new or missing thesis)

1. Get the facts with the stock-research skill (results trend, valuation vs peers, sector, events, the user's position).
2. Ask the user, briefly and one round at a time:
   - Why did you buy it? What has to happen for it to work, and by when?
   - Which one or two numbers would you check each quarter?
   - What would make you sell regardless of price?
3. Draft the entry from their answers. Turn vague reasons into checkable statements ("margins recover" → "gross margin back above X% within 4 quarters"). Propose `review_level_pct`, `target_weight_pct` and `max_position` from `ips.yaml` sizing rules.
4. If the user can't state a reason, record `status: no_thesis` and point to the policy: write one within 30 days, move the money to core, or exit.
5. Show the entry and write it to `theses.yaml` only after the user confirms.

## Review mode (existing theses)

For each thesis (or the one asked about):
1. Pull the latest quarterly result and events (stock-research skill, results and events sections only).
2. Check each `kill_criteria` item: hit / not hit / can't tell yet, citing the number.
3. Check `key_metrics` against the expectation in `bought_because`.
4. Check price vs `review_level_pct` and vs sector peers.
5. Verdict per thesis: **intact**, **weakening** (metric off track, no kill criterion hit), or **broken** (kill criterion hit → the policy says exit). Propose a `status` update and a note with today's date; write only after the user confirms.

## Output

Write mode: the YAML entry plus one paragraph on what the user should watch each quarter.
Review mode: a table (symbol · verdict · evidence · policy step that applies) and the proposed YAML changes.

The verdict applies the user's own written criteria; it isn't a recommendation.
