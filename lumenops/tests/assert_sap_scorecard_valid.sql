-- Scores stay within 0–100, weights add up to 1, every vendor has a TOTAL
-- row, and the TOTAL OTIF matches the line-level detail.
with sc as (
    select * from {{ ref('mart_supplier_scorecard') }}
),

line_totals as (
    select vendor_id, avg(case when is_otif then 1.0 else 0.0 end) as otif_rate
    from {{ ref('mart_supplier_otif_lines') }}
    group by vendor_id
)

select 'score out of range' as issue, scorecard_key as detail
from sc
where supplier_score not between 0 and 100
   or otif_score not between 0 and 100
   or quality_score not between 0 and 100
   or stability_score not between 0 and 100
   or price_score not between 0 and 100

union all
select 'weights do not sum to 1', null
where abs({{ var('sap_score_weight_otif') }} + {{ var('sap_score_weight_quality') }}
        + {{ var('sap_score_weight_stability') }} + {{ var('sap_score_weight_price') }} - 1) > 0.0001

union all
select 'vendor without TOTAL row', v.vendor_id
from {{ ref('stg_sap_vendor') }} v
left join sc on sc.vendor_id = v.vendor_id and sc.period_type = 'TOTAL'
where sc.vendor_id is null

union all
select 'TOTAL OTIF differs from detail', sc.vendor_id
from sc
join line_totals lt on lt.vendor_id = sc.vendor_id
where sc.period_type = 'TOTAL'
  and abs(sc.otif_rate - lt.otif_rate) > 0.0001
