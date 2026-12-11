-- Top campaigns on one platform by spend (paid-media).
-- Change: @start / @end, platform. The catering-account exclusion applies to Facebook only; drop it
-- (and say so) if the question includes catering media.
select
ads.campaign as campaign
, round(sum(ads.spend), 2) as spend
, round(sum(ads.conversions), 1) as conversions
, round(safe_divide(sum(ads.spend), sum(ads.conversions)), 2) as cpa
from `marketing-data-442316`.claude.ad_spend_daily ads
where 1=1
and ads.business_date between @start and @end
and ads.platform = 'facebook'
and ads.account_name <> 'Cafe Zupas Catering'
group by ads.campaign
order by spend desc
