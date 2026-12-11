# Term resolution: resolve the nouns against the data first

> Part of the `ask-a-data-question` skill. Read `../SKILL.md` first; this file is loaded on demand.
> **Read it when:** on every question, before asking the user anything (Step 1). Covers bounded
> discovery, the dead-question rules and every fuzzy noun the steward has ruled on.

## The rule

**Do the cheap discovery queries FIRST, then ask ONE question with clickable options.**

Not: ask → query. Not: query → apologise. The order is **resolve → ask once → query → validate → answer** (validation is Step 4, added 2026-10-26).

Discovery is cheap **if you bound it**. `store_info` is 99 rows and free. `item_name` is a
cluster field on `order_lines`, which is *not* the same as free. Asking blind is still
expensive — it costs the user a round trip and produces worse options, because you can't show
the size of a choice you haven't measured.

> ⚠️ **"`item_name` is a cluster field" was being read as "name discovery is free." It isn't —
> measured 2026-08-25.** One user's name-resolution and item-profiling queries billed
> **52.4 GB of their 62.5 GB day (84%), across 15 queries**; a second user added 11.9 GB over 8.
> Roughly **65 GB in one day** to answer "does this item exist, what is its `item_id`, and when
> did it start selling." Clustering prunes *within* the partitions you read — it does nothing
> about a `business_date >= '2023-01-01'` discovery scan, and a single
> `regexp_contains(lower(item_name), 'hot honey brisket')` over full history billed **17.7 GB**
> on its own.
>
> **Bound every discovery query, then stop using the name:**
>
> 1. **Resolve on a narrow recent window first** — 30–90 days answers "what is this called and
>    what is its `item_id`" for a live item. Widen only if it returns nothing.
> 2. **Switch to `item_id` immediately** once resolved. Never carry `regexp_contains(item_name)`
>    into the reporting query; `item_id in (…)` is exact, survives menu renames, and stops the
>    per-query regex scan. (`item_name` is not stable — the same product can appear under
>    several ids, and `item_id` is what the item-level marts key on.)
> 3. **"When did this item launch?" is a full-history question — treat it as one and say so.**
>    Run it once, on `min(business_date)` for a resolved `item_id`, not repeatedly against a
>    name pattern. Do not fish for a launch date by re-scanning history under different
>    spellings.
> 4. If the item is genuinely absent from the recent window, say "no sales in the last N days"
>    and ask before scanning history — that is a real fork, and the user usually knows.
>
> A `claude` item dimension that would make step 1 free is a logged **KB gap**, not something to
> build per-session (Asana backlog). Until it exists, the bounding rules above are the fix.

### Never ask a question the data can answer

If `store_info` has one state per store, don't ask "which stores are in the Phoenix
market" — read it. If `is_catering` is false on every matching line, don't ask about
catering — say so and move on. **Only surface a fork that is genuinely the user's call.**

> ⚠️ **Resolve catering against `order_customer`, not `order_lines` (2026-08-17).** The two
> marts disagree again: finance's definition made **store 50 (Middleton Mobile) catering**, and
> `order_lines` hasn't been given that rule — 793 orders / 30 days show `true` on one table and
> `false` on the other. So "`is_catering` is false on every matching line" can be an artefact of
> the table you asked, not a fact about the business. Check `order_customer` before telling a
> user a catering fork is dead. Resolves when the order-mart builds are chained (in flight).

### Never ask a dead question

Check whether a fork applies before presenting it. Asking about Try 2 Combo on a question
about bowls (see the Try 2 section of `scope_forks.md`) teaches the user that the
clarifications are noise.

## Noun lookup table

| The user said | Before asking anything, run |
|---|---|
| a product name | the `like` discovery query from `sales-ops-orders` (pre-query protocol item 5, `references/item_questions.md` there) — grouped by `item_id` **and** `item_size`, never with a size word inside the `item_name` predicate |
| a size ("mini", "large", "half", "kids", "party") | **a separate column, `item_size`** — it is not in `item_name`. See the size rule below |
| "market", "region", "area" | see the market rule below — it is **`store_state`** |
| a store by name | `select si.store_id, si.store_name, si.store_city, si.store_state from ... store_info si` |
| "delivery" | see the delivery rule below — default is `oc.destination = 'CZ Delivery'`; the third-party marketplaces are a different question |
| a category | `select distinct ol.rev_center_name` / `ol.item_type` on the date range |
| a campaign | the Braze / SessionM lookup in the relevant skill |
| a fuzzy date ("last week", "May") | resolve to explicit dates; the reporting week is **Mon–Sun, labelled by its Sunday** (`last_day(d, week(monday))`, D-015); trading is Mon–Sat |
| "period", "P8", "fiscal year/quarter", a holiday | `claude.date_dim` via the **`date-dimensions`** skill — resolve the fiscal window to explicit dates first. "Quarter"/"year" alone is a fork: calendar vs fiscal disagree near year-end |
| "the new item", "the LTO" | list every candidate from `claude.items` launched in the last 28 days (`first_sold_date` beside `launch_date`, units and price) and let the user pick (see `validation.md`) |

## Size lives in `item_size`, never in `item_name` (D-013, steward rule 2026-08-27)

The `order_lines` build **strips the size prefix out of `item_name`**, so the phrase a user
speaks is split across two columns. `item_name = 'Mini Chocolate Strawberry Cup'` returns
**zero rows** — and a zero here is the worst possible failure, because it reads to the user
as *we don't sell that*. Match the name without the size word, then filter `item_size`.

Re-measured 2026-09-11, trailing 30 days 2026-08-12 → 2026-09-10, stores 1111/999 excluded:

| `item_id` | `item_name` | `item_size` | Units | Avg unit price |
|---|---|---|---|---|
| 643640578 | `Chocolate Strawberry Cup` | `Mini` | 15,717 | **$9.00** |
| 643640567 | `Chocolate Strawberry Cup` | `Regular` | 5,241 | **$14.00** |

Answering on the name alone overstates the Mini by 33.3% in units / 51.9% in gross and
quotes a $10.25 blended price the product is never sold at. The prices and the split are
stable — the 2026-08-27 measurement gave the same $9.00 / $14.00 on 15,550 / 5,051 units.

✅ **`item_size` is a clean closed domain as of 2026-08-27**: `Regular`, `Half`, `Large`,
`Kids`, `Mini`, `Party`, `Tray`, plus `Not Sized` (a real product with no size concept) and
`Not Applicable` (tip, fee, discount, promotion, gift card). No NULLs, and `Regular` means an
actual regular size — 11.9% of lines, not 76%. So a size breakout is safe to show as-is; just
filter `line_item_type in ('item','modifier')` and `Not Applicable` drops out. **`Regular` is
also what the full-size Chocolate Strawberry Cup carries** (id 643640567) — it was NULL-sized
before the 2026-08-27 rebuild, so any older note calling it NULL is now wrong the other way.

⚠️ **But `item_size is null` is dead** — it returns zero rows now, which reads as "no such
thing" rather than erroring. Three different semantics shipped for this column within hours on
2026-08-27, so treat any saved query or older report touching `item_size` as suspect until
re-read. Full mechanism, the 142-of-374 name→`item_id` collision table, and the `Dubai Cup` /
`Kids Combo` twins are in `sales-ops-orders` pre-query protocol item 5.

**So on any item-specific question, size is a dimension you resolve — not a fork you ask.**
Run the discovery query grouped by `item_id` and `item_size` with the average unit price
shown, and present the *result*. If the item turns out to have one size, say nothing about
size at all (asking a dead question teaches the user the protocol is noise). If it has
more than one, the fork is clickable and its options carry the measured consequence:

> **Which Chocolate Strawberry Cup?**
> - **Mini only** — $9.00, 15,717 units in the last 30 days
> - **Full size only** (`Regular`) — $14.00, 5,241 units
> - **Both, broken out by size** *(recommended)*
> - **Both, combined** — one blended row; the $10.25 average is not a real price

The report builder artifact (`artifacts/item-sales-builder.html`) implements exactly this:
its search resolves to `item_id` and shows each size at its own price, the generated SQL is
`ol.item_id in (…)` with every id named in a comment above it, and "both, combined" is an
explicit **Roll up to item name** checkbox rather than the silent default it used to be
(steward call 2026-09-11). See `claude_skills/cowork-artifact-deploy/` to change it.

## "Market" means `store_state` (D-008, steward decision 2026-07-30)

There is **no market, region, DMA, or metro column anywhere in `sales_ops`** — verified
against `INFORMATION_SCHEMA.COLUMNS`. When a user says market, use
`sales_ops.store_info.store_state`, joined `si.store_id = ol.store_id` (or `oc.store_id`),
and **say in the answer that market = state**.

Ten values as of 2026-07-30: Utah (35 stores, 28 cities), Arizona (17), Minnesota (12),
Nevada (9), Wisconsin (8), Idaho (7), Illinois (6), Ohio (3), Texas (1), plus **one store
with a blank `store_state`** — it will form its own empty-named group in any breakdown, so
either exclude it or label it, never leave a nameless row in the output.

Caveats to state when it matters: Utah is a third of the footprint spanning Logan to
St George, so a single "Utah" row hides most of the geographic variation. If the user
wants something tighter, `store_city` is available — but note `West Valley` and
`West Valley City` are separate values for the same metro. A true metro rollup is a
**KB gap**, not something to invent per-session (Asana backlog).

## "Delivery" means CZ Delivery (D-010, steward decision 2026-08-04)

When an employee says "delivery" they mean the company's own delivery channel:

```sql
and oc.destination = 'CZ Delivery'
```

(`revenue_category = 'Digital'`.) They do **not** mean the DoorDash / UberEats / GrubHub /
Postmates marketplaces (`revenue_category = 'Third_Party'`) — even though a third-party
company physically carries CZ Delivery orders too, which is exactly how a session got this
wrong on 2026-08-03: the provider's name came up in the conversation, so the filter became
`lower(destination) like '%delivery%' or like '%doordash%'` and swept the marketplaces in.

Sizes, 2026-05-01 → 2026-07-31, stores 1111/999 excluded: **CZ Delivery 37,396 orders /
$1.49M net; marketplaces 322,728 / $9.00M** — the wrong read is ~9x the right one. Note
also that `like '%delivery%'` catches the catering delivery destinations
(`Catering Online Delivery`, `EZ Cater Delivery`, `Catering Delivery` — 14,689 / $5.13M);
that scope belongs to the **catering fork**, not this one.

If the question plausibly means third-party or "everything that gets delivered," present
the fork with these sizes in the option labels. Otherwise default to `'CZ Delivery'` and
state the resolved meaning in the answer.

## "Payment method" / "tender" means `claude.order_payment_tender.payment_tender` (D-011, steward decision 2026-08-05)

How-do-people-pay questions are answerable since 2026-08-05: join
`claude.order_payment_tender` to `claude.order_customer` on `brink_order_id` and group by
`payment_tender` (lowercase: `visa`, `mastercard`, `amex`, `discover`, `apple pay`,
`google pay`, `cash`, `gift card`, `givex`, `doordash`, `ubereats`, `grubhub`,
`postmates`, `house_account`, `discount`, `no_payment`, `unknown` (tender name unresolvable), a rare tail such as `buckid` and
`pulse house account`, plus comma-joined split tenders).

Three scope points to resolve or state, beyond the standard forks:

- **Tender ≠ channel.** `doordash` as a tender is how a third-party order *pays*; if the
  user actually wants a channel split, the axis is `revenue_category`.
- **End the range at yesterday.** The tender table loads once a day through yesterday, so
  today's orders have no tender row. The old `'stripe'` placeholder is gone (0 rows
  2026-11-27 to 12-03).
- **Amounts from this view are gross tendered (tips included), not sales.** If the user
  wants dollars by payment method, sum `oc.net_sales` grouped by `payment_tender`, and
  say so.

Full gotchas: [`data_dictionaries/claude.order_payment_tender.md`](../../../data_dictionaries/claude.order_payment_tender.md).

## "Earned" / "redeemed" discounts mean the two loyalty redemption types (D-012, steward decision 2026-08-18)

**Earned = `discount_type in ('Reward Redemption', 'In-cart Points Redemption')`** on
`claude.order_line_discount_detail`. Given = everything else — marketing offers outside the
loyalty wallet, in-store promotions, third-party discounts, service recovery, manager
discretion, employee benefit.

Both Brink ids are loyalty ids: **`643571116` is the purpose-built in-store Cafe Zupas Rewards
id** and fires only on a member wallet redemption (99.0–99.5% of reward lines carry a sessionM
`root_offer_id`), while `In-cart Points Redemption` carries the point spend directly
(`points > 0` on 100% of lines). Earned is **−$752,606.55 of −$1,485,468.22** all discounts
over 2026-05-01 → 07-31 (50.7%).

**Do not narrow it.** A wallet offer that was issued rather than points-priced is still a
member redemption. Excluding `offer_kind = 'promotional'` understates earned by −$36,798.41.

**No fork to present** — the split is decided, not a user choice. State the resolved meaning in
the answer: *"earned = redeemed through the loyalty program; marketing offers outside the
wallet, promotions and manager discounts are excluded."*

**One follow-up is worth asking**, but only when the question is about **points cost, points
liability, or what points bought** — that wants the `points_purchase` subset of earned
(−$243,048.45), not all of it. Anything phrased as redemptions, giveaway, or discount spend
wants all of earned.

Full definition, the `upper()` join trap on `root_offer_id`, the employee-meal overlap, and the
pre-2024 window rule are in `sales-ops-orders` (`references/discounts.md`) and
[`data_dictionaries/claude.order_line_discount_detail.md`](../../../data_dictionaries/claude.order_line_discount_detail.md).

## "App user" / "app customer" means the canonical App User definition (D-020, steward decision 2026-09-17, revised 2026-09-22)

When an employee asks about app users, app customers, or "how many people use the app",
resolve to the canonical definition in the sales-ops-orders skill and do **not** open a fork
about what "app user" means. The definition is a person customer with an **app purchase in
the trailing 12 months** (`oc.is_catering = false` and `oc.order_source in ('iOS', 'Android')`
**or** `oc.in_store_scan = 1`, because the steward's stated assumption is that an in-store scan is
made with the app; catering orders never count, revision 2026-09-23).
**Opening the app without buying does not count** (revision 2026-09-22; from 09-18 to 09-21 a
native-app session in 90 days also qualified, so numbers quoted in that window are not
comparable). State the window in the answer. If the question is about how app users buy, the
three modes are `app_purchase_mode` = `app_orders_and_scans` / `app_orders_only` / `scans_only`,
materialised on `customer_attribute` and exposed on `claude.order_customer`. If the question is
about people who open the app but do not buy, that is a separate population ("app openers"),
never a kind of app user; the sales-ops-orders skill says how to count it.

Two things still need resolving, and the data cannot answer them:

- **As-of date.** The windows anchor to today unless the question names a date. If it does,
  substitute that date in both windows and say so.
- **Customer definition vs channel metric.** "App users" is a customer count. "App orders" or
  "app sales" is a channel question: `oc.order_source in ('iOS', 'Android')` on orders, no
  scan component. If the wording could be either, ask, with the
  consequence in the label (customers counted once across 12 months vs orders in the period).

Never substitute a share-of-orders cut ("more than half their orders in the app") for the
definition; if it is requested, label it "app-primary" and present it as a separate, non-canonical
number. Full rules, the platform gotcha and the canonical query live in
`sales-ops-orders` (`references/definitions.md`) under *"App user" is a canonical customer
definition*.

Steward rulings behind every section above: [`decisions/DECISIONS.md`](../../../decisions/DECISIONS.md).
