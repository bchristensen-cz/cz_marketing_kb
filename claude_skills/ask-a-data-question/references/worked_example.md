# Worked example: a question that looks complete and isn't

> Part of the `ask-a-data-question` skill. Read `../SKILL.md` first; this file is loaded on demand.
> **Read it when:** you want to see the whole resolve → ask once → answer flow on a real case,
> or a user's question "looks complete" and you are tempted to answer it literally.

Most people are not good at writing data questions, and they shouldn't have to be. A
question like

> "sales data by market for the following items from May 3rd 2026 to June 27th 2026?
> Ultimate Grilled Cheese / Honey Bacon Club / Power Bowl / Hot Honey Cottage Cheese Bowl"

reads as complete and specific. It is neither. It contains a dimension that doesn't exist
in the warehouse, a measure with two valid meanings, an unstated catering decision, an
unstated combo decision, and four product names that each match more rows than intended.
Answered literally, it produces a clean, confident, wrong number.

**What you do before saying anything:**

1. Check for a market column → none exists → market = `store_state`.
2. Run the `like` discovery on the four names. Result (that window, store 1111 excluded):

| Wanted | Also matches |
|---|---|
| Ultimate Grilled Cheese (110,699 lines) | Ultimate Grilled Cheese Box (43), Brisket Grilled Cheese (104,946), Grilled Cheese Sandwich — kids (93,433) |
| Honey Bacon Club (111,833) | Honey Bacon Club Box (92), Honey Bacon Club Sand — Party Trays (73) |
| Power Bowl (84,790) | TRAY Power Bowl (1) |
| Hot Honey Cottage Cheese Bowl (84,905) | a `Discount`-type row (319) |

3. Note the two sandwiches are combo-eligible and the two bowls are not.

**Then ask once** — four options groups: which item names to include (exact four vs.
include the catering Box/Tray SKUs), measure (units, dollars, or both), catering
(exclude / include / catering only), and combo handling for the two sandwiches only
(split standalone vs combo `(Recommended)`, standalone only, combined).

**Then answer.** With market = state, non-catering, sandwiches split and bowls
standalone-only, the four items did **$3.14M** of item gross over that window, 40% of it
in Utah. Ultimate Grilled Cheese in Utah: 10,307 standalone units against 25,647 priced
combo components — i.e. answering "standalone only" without asking would have understated
that item by about 71%.
