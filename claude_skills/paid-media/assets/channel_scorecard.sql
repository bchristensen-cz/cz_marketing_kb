-- Channel scorecard for a window (paid-media): spend, delivery and platform-attributed efficiency by platform.
-- Change: @start / @end. CPA/ROAS are platform-reported (never revenue); Spotify has no conversions;
-- TikTok CPA/ROAS not final for windows ending in the last 3 days. Check per-platform coverage first.
select
ads.platform as platform
, round(sum(ads.spend), 2) as spend
, sum(ads.impressions) as impressions
, sum(ads.clicks) as clicks
, round(sum(ads.conversions), 1) as conversions
, round(safe_divide(sum(ads.spend), sum(ads.impressions)) * 1000, 2) as cpm
, round(safe_divide(sum(ads.clicks), sum(ads.impressions)) * 100, 2) as ctr_pct
, round(safe_divide(sum(ads.spend), sum(ads.clicks)), 2) as cpc
, round(safe_divide(sum(ads.spend), sum(ads.conversions)), 2) as cpa
, round(safe_divide(sum(ads.conversion_value), sum(ads.spend)), 2) as roas
from `marketing-data-442316`.claude.ad_spend_daily ads
where 1=1
and ads.business_date between @start and @end
group by ads.platform
order by spend desc
