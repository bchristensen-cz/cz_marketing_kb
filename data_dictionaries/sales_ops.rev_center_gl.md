# Data Dictionary: `marketing-data-442316.sales_ops.rev_center_gl`

**Revenue center -> GL sales account.** One row per revenue center name as it appears in
`order_lines.rev_center_name` (and `parent_rev_center_name`), with the 3xxx "Sales - ..." account Brink
posts it to. Exposed to standard users as the pass-through view `claude.rev_center_gl`
([`sql/claude.rev_center_gl.sql`](../sql/claude.rev_center_gl.sql)).

- **Grain:** `rev_center_name`, unique. 46 rows on 2026-12-16: 16 current + 16 legacy mapped, 11 Brink
  revenue centers with no GL mapping, 3 synthetic `order_lines` names.
- **Build:** [`sql/sales_ops.rev_center_gl.sql`](../sql/sales_ops.rev_center_gl.sql), scheduled query
  `sales_ops rev_center_gl`, `every day 14:20` UTC (07:20 MST / 08:20 MDT). Full rebuild, under 1 MB.
- **Source:** Brink's own mapping, `brink.brinkRevenueCenterAccCode` x `brink.AccountingCodes` x
  `brink.brinkRevenueCenter`. Built 2026-12-16 (steward request, D-071).

## Columns

| Column | Type | Notes |
|---|---|---|
| `rev_center_name` | STRING | Exact text in `order_lines`. Legacy (pre-2023) names are ALL CAPS and separate rows (`SOUPS`, `Soups`) |
| `brink_rev_center_id` | INTEGER | Brink revenue center id. NULL on synthetic rows |
| `rev_center_era` | STRING | `current`, `legacy` (Brink `IsOldData = 1`, the ALL-CAPS ids last rung 2023-02 to 2023-05) or `synthetic` |
| `gl_account_code` | INTEGER | 3xxx GL sales account. NULL when Brink maps none |
| `gl_account_name` | STRING | Brink's description, e.g. `Sales - Soup`, `Sales - Delivery Charge` |
| `is_brink_mapped` | BOOLEAN | FALSE on the 14 unmapped rows |
| `gl_note` | STRING | Why a row has no GL account |
| `is_active`, `store_count` | BOOLEAN, INTEGER | From `brinkRevenueCenter` |
| `built_at` | TIMESTAMP | Run stamp |

## Current mapping (2026-12-16)

| GL | Name | Revenue centers |
|---|---|---|
| 3005 | Sales - Soup | Soups |
| 3010 | Sales - Salad | Salads |
| 3013 | Sales - Bowls | Bowls |
| 3015 | Sales - Sandwiches | Sandwiches |
| 3020 | Sales - Combos | Combos |
| 3025 | Sales - Kids Meals | Kids Meals |
| 3030 | Sales - Desserts | Desserts |
| 3035 | Sales - Catering | Cater Beverages, Cater Desserts |
| 3040 | Sales - Party Trays & Food | Party Trays & Food |
| 3045 | Sales - Box Lunches | Box Lunches |
| 3055 | Sales - Beverages | Bottled Beverages, Foutain Beverages |
| 3060 | Sales - Sides/Modifications | Modifiers, Sides/Misc Items |
| 3090 | Sales - Delivery Charge | Non Food/Bev Mis (carries the `fee` lines) |

No GL in Brink: Gift Cards, Charity, EMPL Purchases, Marketing/Staff, Text to Pay / TextToPay,
SEASONAL SAN/SAL/SOUP, Warm Bowls (a current revenue center with no lines yet), plus the synthetic
`Discount`, `Promotion` and `Surcharge`. All carry `$0` `item_net_sales` on recent data (2026-12-07..13).

## Gotchas

- **Join on the exact string, not `lower()`.** `SOUPS` and `Soups` are separate rows that map to the
  same account; a case-folded join fans out.
- **Try 2 Combo revenue lands on the components, not 3020.** `order_marts` allocates the combo price onto
  the soup / sandwich / salad / bowl lines (D-051, D-063), so `Combos` carries ~$0 and those dollars show
  up in 3005 / 3010 / 3013 / 3015. Brink's own sales journal posts the combo to 3020. A GL view built from
  `order_lines` therefore will not match finance's 3020 line or the component lines one for one; the total
  ties. Say so whenever a GL breakdown goes to finance.
- **Net vs gross.** `item_net_sales` is after discounts (the `Discount` / `Promotion` lines carry $0).
  A Brink journal books gross to 3xxx and discounts separately, so compare `item_gross_sales` by account to
  a journal and `item_net_sales` to reported net sales. Not yet tied out against finance's GL (open).
- **The 9xxx codes are not published.** Brink pairs every mapped revenue center with a second code equal to
  the 3xxx code + 6000 (Soups 9005 'FOUNTAIN BEV COUNT', Bottled Beverages 9055 'LABOR DOLLARS'). The
  descriptions do not describe the revenue center, so they are left out on purpose.
- **Order-level sales still come from `order_customer.net_sales`.** This table splits line sales by
  account; `item_net_sales` never ties exactly to order `net_sales` (see `references/net_sales.md`).
