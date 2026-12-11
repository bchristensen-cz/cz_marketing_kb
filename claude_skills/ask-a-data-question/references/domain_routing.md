# Domain routing: which domain references the settled scope needs

> Part of the `ask-a-data-question` skill. Read `../SKILL.md` first; this file is loaded on demand.
> **Read it when:** the forks are settled and before writing any SQL (Step 2b).

The domain skills are split into an always-read `SKILL.md` plus `references/*.md` files that
are read on demand (restructured 2026-10-07). Once the forks are settled you know which ones
apply — open them **before** writing SQL, not after a wrong number. Paths below are relative
to `claude_skills/`.

| Scope you settled on | Read (in addition to the domain `SKILL.md` and its `gotchas.md` / `caveats.md`) |
|---|---|
| Any sales, item, store or channel number | `sales-ops-orders/references/recipes.md` |
| New / repeat / lapsed customers, retention, any cohort | `sales-ops-orders/references/cohorts.md` |
| Per-customer values (LTV, frequency, win-back lists) | `sales-ops-orders/references/customer_attribute.md` |
| Discounts, promotions, offers, employee meals, "what did we give away" | `sales-ops-orders/references/discounts.md` |
| An item itself (launch date, status), or **any menu-price question** (what it costs, cost on a date, when the price changed) | `sales-ops-orders/references/items.md` → `claude.item_price_history` |
| What a soup / sandwich / salad / bowl is worth **inside a Try 2 Combo** | `sales-ops-orders/references/items.md` → `claude.try2_component_price` (allocated value, not a rung price) |
| How people pay | `sales-ops-orders/references/payment_tender.md` |
| Guest orders, identity coverage | `sales-ops-orders/references/identity.md` |
| Hour-of-day, daypart, anything joined to Braze on time, a column-name error | `sales-ops-orders/references/schema_changes.md` |
| Any customer / guest / `order_source` figure dated 2026-09-15 or later | `sales-ops-orders/references/incidents_and_gaps.md` |
| Braze campaign questions | `braze-campaigns/references/caveats.md` always; `holdouts.md`, `channel_value.md`, `canvas_message_report.md` per the table in that skill; column docs from `data_dictionaries/braze/<channel>.md` |

The full trigger list is in each domain `SKILL.md`; when in doubt, read the file — a reference
you did not need costs a few thousand tokens, one you skipped costs a wrong answer.
