-- 2612_push_active: approved 2026-12-01. Steps 1, 2 and 4 (the test_arm_v union, now in sql/holdout.braze_feed.sql) deployed 2026-12-01; step 3 runs at the freeze.
-- question (pre-registered): among customers who actually tap pushes, does a push alone lift orders vs no message, and does it match email alone?
-- follow-up to 2611_channel_mix (read in data_dictionaries/holdout.md, 2026-11-30): post hoc, push_only matched email_only among push-active people
--   (+10.3% vs +9.1% order rate vs holdout, z 1.81 / 1.59) and did nothing among the other 76%. This test confirms it on a base defined before the draw.
-- base: identified person buyers (365 days to the freeze, ex catering) with an em anchor where at least one Braze profile tapped a push in the 90 days
--   to the freeze AND at least one profile is email subscribed/opted_in with no email bounce in 6 months. No email-engagement gate (43,655 people on
--   2026-11-30 vs 31,385 with the 2611 engagement gate). Push-inactive people are out of the test and get everything as usual.
-- arms off one bucket draw (seed = layer_code), equal thirds: 0-3332 holdout, 3333-6665 push_only, 6666-9999 email_only.
--   No email_push arm: 2611 showed no gain from both over one, and dropping it makes each arm about 14,550 instead of 10,900.
-- braze (D-057): holdout -> cz_program_holdouts ['2612_push_active']; push_only and email_only -> cz_test_arms ['2612_push_active:<arm>'].
--   Both treatment arms are marked (each must be excluded from one channel step), so about 29K profiles get an arm write plus about 14.5K holdout writes.
--   Canvas rules: exclude the holdout from entry, exclude :push_only from the email step, exclude :email_only from the push step.
--   Remove every 2611_channel_mix exclusion from the canvases; those marks stay on profiles forever and must not gate new sends.
-- drops: Tue / Thu / Sat 10:00 local, 2026-12-08, 12-10, 12-12, 12-15, 12-17, 12-19 (6 drops). No offers in any drop.
--   Freeze Mon 2026-12-07; decision Tue 2026-12-22 (the Sat 12-19 window closes Mon 12-21 10:00, identity matures overnight).
--   Ends before the 12-24/25 closures and before global_2027 goes live 2026-12-28.
-- read (fixed now, before launch): intent to treat by assigned arm, em anchors only. Outcome = any non-catering person order in the D-026 window
--   (24h, Saturday 48h) starting 10:00 MT on each drop day; pooled over all 6 drops; CUPED on 2026-11-09..12-06 (4 weeks to the freeze).
--   Primary: push_only vs holdout, order rate. Secondary: email_only vs holdout, order rate; push_only vs email_only, order rate; net sales per person.
--   Report reach per drop (push sent / email delivered as share of arm) and the leak check (0 holdout sends, 0 cross-channel test sends).
-- sizing: with 2611's push-active effect (+1.18 pp on 11.47%, z 1.81 at holdout 3,171 / arm 9,267 over 5 drops), equal thirds of 43,655 over 6 drops
--   give 80% power if the true lift is at least about 80% of the 2611 estimate (8.3% relative). A smaller true lift will likely read as not significant.
--   push_only vs email_only is an equivalence check, not powered to detect a difference.

-- 1. register (planned until the freeze)
insert into `marketing-data-442316.holdout.layer_register` (layer_code, layer_type, holdout_pct, status, start_date, end_date, conversion_window_days, freeze_date, decision_date, audience_definition, owner, notes, created_at, updated_at)
values (
'2612_push_active'
, 'test'
, numeric '33.33'
, 'planned'
, null
, null
, 2
, null
, null
, 'Identified person buyers in claude.order_customer in the 365 days to the freeze (ex catering) with an em anchor where at least one Braze profile tapped a push in the 90 days to the freeze and at least one profile is email subscribed/opted_in with no email bounce in 6 months. Frozen once; see sql/holdout_flights/2612_push_active.sql step 3.'
, 'bchristensen'
, 'Arms: bucket 0-3332 holdout, 3333-6665 push_only, 6666-9999 email_only. Primary: push_only vs holdout order rate, ITT, any order in the D-026 window from 10:00 MT of each drop day, pooled over 6 drops, CUPED on the 4 weeks to the freeze.'
, current_timestamp()
, current_timestamp()
);

-- 2. arm per anchor
create or replace view `marketing-data-442316.holdout.push_active_arm`
options (description = '2612_push_active arm per anchor, derived from assignment.bucket: holdout <3333, push_only <6666, else email_only.')
as
select
a.anchor_key
, a.bucket
, case
	when a.arm = 'holdout' then 'holdout'
	when a.bucket < 6666 then 'push_only'
	else 'email_only'
end as test_arm
, a.assigned_at
from `marketing-data-442316.holdout.assignment` a
where 1=1
and a.layer_code = '2612_push_active'
and a.released_at is null;

-- 3. freeze (run once 2026-12-07 ~18:00 MT): audience, draw, activate
insert into `marketing-data-442316.holdout.layer_audience` (layer_code, anchor_key, added_at)
with push_active as (
select distinct
user_id as braze_id
from `marketing-data-442316.braze.pushnotification_open`
where event_date between date_sub(current_date('America/Denver'), interval 90 day) and current_date('America/Denver')
)
, email_bad as (
select distinct
user_id as braze_id
from `marketing-data-442316.braze.email_bounce`
where event_date between date_sub(current_date('America/Denver'), interval 6 month) and current_date('America/Denver')
)
, reach as (
select
p.anchor_key
from `marketing-data-442316.holdout.profile_anchor` p
	join `marketing-data-442316.braze.users` u
	on u.braze_id = p.braze_id
	left join push_active pa
	on pa.braze_id = p.braze_id
	left join email_bad eb
	on eb.braze_id = p.braze_id
where p.anchor_type = 'em'
group by 1
having logical_or(pa.braze_id is not null)
and logical_or(u.email_subscribe in ('subscribed', 'opted_in') and eb.braze_id is null)
)
, buyers as (
select distinct
concat('em:', oc.mapped_email_hash) as anchor_key
from `marketing-data-442316.claude.order_customer` oc
where oc.business_date between date_sub(current_date('America/Denver'), interval 365 day) and date_sub(current_date('America/Denver'), interval 1 day)
and oc.customer_type = 'person'
and not oc.is_catering
and oc.mapped_email_hash is not null
)
select
'2612_push_active'
, r.anchor_key
, current_timestamp()
from reach r
	join buyers b
	on b.anchor_key = r.anchor_key
where not exists (select 1 from `marketing-data-442316.holdout.layer_audience` x where x.layer_code = '2612_push_active');

call `marketing-data-442316.holdout.write_assignments`('2612_push_active');

update `marketing-data-442316.holdout.layer_register`
set status = 'active'
, freeze_date = date '2026-12-07'
, start_date = date '2026-12-08'
, end_date = date '2026-12-19'
, decision_date = date '2026-12-22'
, updated_at = current_timestamp()
where layer_code = '2612_push_active';

-- close 2611_channel_mix at the same freeze (steward 2026-12-01); its canvases stop applying 2611 rules from 12/8
update `marketing-data-442316.holdout.layer_register`
set status = 'closed'
, end_date = date '2026-11-30'
, notes = concat(notes, ' Closed 2026-12-07 at the 2612_push_active freeze. Canvases also enforced the arm rules on 2026-11-28 (bbeab036) and 2026-11-30 (467a4cc6), outside the registered drops.')
, updated_at = current_timestamp()
where layer_code = '2611_channel_mix';

-- 4. before refresh_braze_feed: union this layer into holdout.test_arm_v. Make the same edit in sql/holdout.braze_feed.sql
--    and commit it with the deploy, so the repo matches live (view-drift-check blocks otherwise).
--    , union all
--    select
--    '2612_push_active' as layer_code
--    , m.anchor_key
--    , m.test_arm
--    , concat('2612_push_active:', m.test_arm) as arm_code
--    , m.test_arm in ('push_only', 'email_only') as braze_mark
--    from `marketing-data-442316.holdout.push_active_arm` m
--    where m.test_arm <> 'holdout'

call `marketing-data-442316.holdout.refresh_braze_feed`();
