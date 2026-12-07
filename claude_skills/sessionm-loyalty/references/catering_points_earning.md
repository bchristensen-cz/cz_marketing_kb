# Catering points: earn basis and the expected-points audit

> Part of the `sessionm-loyalty` skill. Read `../SKILL.md` first. **Read this when:** the question is whether a catering member got the right number of `Catering Spendable Points`, expected vs issued points, a points audit, or a member complaint about missing catering points.
>
> Source: steward rulings written into the header of the catering points audit v4 (2026-12-03) and v5 (2026-12-04, Givex rule), plus the 2026-11-20 / 11-25 audit findings (Asana 1220912506368783). Codified by the 2026-12-04 query-log review; Givex rule corrected by the 2026-12-07 review.

## Steward rulings (business rules, 2026-12-03)

1. **Only catering orders earn catering points.** `order_customer.is_catering = true`. In-store orders (To Stay, Takeout) on a catering account mostly earn no catering points; do not count them as expected.
2. **Base = net sales minus fees, 1 point per dollar, rounded up, floored at 0:** `greatest(ceil(round(oc.net_sales - coalesce(oc.total_fees_amount, 0), 2)), 0)`. Comparing points to plain `net_sales` flags ~2x as many members short (2,501 vs 1,134 of 2,644 in the 11-20 audit).
3. **Givex-paid food earns nothing, using SessionM's Givex rule (v5, 2026-12-04; supersedes the v4 "non-food first" rule).** Givex (gift card) pays tips and fees first; whatever Givex is left over is prorated across food and tax, so only the food share of that remainder reduces the earn base. The steward recreated this rule from pulse orders 9121395 and 8553172. Givex amount comes from the actual tender rows in `claude.order_payment_tender.tenders` (`x.tender like '%givex%'`), not from the `payment_tender` label:
   ```sql
   -- tips + fees = paid_amt - food - tax, where food = net_sales - fees
   givex_food = least(greatest(net_sales - fees, 0),
                      coalesce(greatest(givex_amt - greatest(coalesce(paid_amt, net_sales + tax) - (net_sales - fees) - tax, 0), 0)
                               * safe_divide(greatest(net_sales - fees, 0), greatest(net_sales - fees, 0) + tax), 0))
   expected_points = greatest(ceil(round(net_sales - fees - givex_food, 2)), 0)
   ```
   where `paid_amt = (select sum(x.amount) from unnest(pt.tenders) x)` and `tax = coalesce(oc.tax, 0)`. The v4 formula (Givex covers tax before food, no proration) overstates expected points on Givex-paid orders; do not use it.
4. **No credit for orders SessionM never received.** An order with `oc.sm_external_user_id is null` (unattached) is shown as a reason for a shortfall, never adjusted into expected points. The audit still attributes it to a member via `mapped_cust_id` (except `order_source = 'ezcater'`) so the reason can be reported. Split unattached orders paid outside checkout (`pay_in_store`, `catering invoice payment`, `online payment`, `cash`, `pulse house account`, `ez cater olo` and similar) from unattached orders paid at checkout.
5. **Points = the catering ledger dated in the program year, not the balance.** From `claude.loyalty_points_activity`: `point_account_name = 'Catering Spendable Points'` and (`activity_type in ('issued', 'issued_adjustment') and pos_transaction_id is not null` or `debit_class in ('earn_reversal_void', 'earn_reversal_pos_refund')`). Expirations are excluded; manual CS grants (no `pos_transaction_id`) are excluded.
6. **Program year = 12-01 to 11-30** (the catering expiry date). Allow a lookahead of about two weeks past 11-30 for late postings before calling an audit final.

## Audit-observed facts (2026-11-20 / 11-25, not rulings)

- **Order-level matching is not possible:** ledger `pos_transaction_id` is a GUID that joins to neither `brink_order_id` nor `pulse_order_id`. Match on `sm_external_user_id` + `activity_date = business_date` (customer-day), and look +/- 45 days for a posting on a different date before calling a day short.
- **Catering online kids meals** (`rev_center_name = 'Kids Meals'`, item 642361971) earned no points through 2026-01-13, earned normally 2026-01-14 to 2026-08-21, and earn none again from 2026-08-22. On affected orders the shortfall equals the order's kids `item_net_sales` to the dollar. Report it as a reason column (`kids_net`), not as a rule change, until the steward rules on it.
