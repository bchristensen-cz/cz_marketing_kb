-- Trailing N complete fiscal periods (date-dimensions), step 1 only.
-- Answers: start/end dates of the 13 complete periods before the current one.
-- Change: 13 to N. Then run step 2 of fiscal_window.sql with the returned literals.
-- run_period / run_week exist so this needs no year-boundary arithmetic.

-- step 1: current period, then the window of the 13 complete periods before it
select
min(dd.cal_date) as start_date
, max(dd.cal_date) as end_date
from `marketing-data-442316`.claude.date_dim dd
where 1=1
and dd.run_period between (
		select dd2.run_period - 13
		from `marketing-data-442316`.claude.date_dim dd2
		where dd2.cal_date = current_date('America/Denver')
	)
	and (
		select dd2.run_period - 1
		from `marketing-data-442316`.claude.date_dim dd2
		where dd2.cal_date = current_date('America/Denver')
	)
