-- ═══════════════════════════════════════════════════════════════
--  Supplier scorecard — one row per vendor per period
-- ═══════════════════════════════════════════════════════════════
--  period_type = 'QUARTER' (2023-Q1 … 2024-Q2) or 'TOTAL' (full 18 months)
--
--  KPI → points (0–100, fixed targets in dbt_project.yml):
--    OTIF               50% → 0      95% → 100
--    Rejection rate     5.0% → 0     0.5% → 100
--    Arrival std dev    7 days → 0   1 day → 100
--    PPV % of contract  3% → 0       0% or below → 100
--  Weighted score = 40% OTIF + 30% quality + 15% stability + 15% price
--  Grade: A ≥ 80 (preferred) · B 60–79 (monitor) · C < 60 (improvement plan)
--  is_low_volume: fewer than 20 due schedule lines in the period, so the
--  score swings with a handful of deliveries — read with care.
--
--  Each KPI is dated by its own event: OTIF and stability by promised
--  date, quality by goods receipt date, PPV by PO date.
--  Data is simulated (SAP S/4HANA-style model).
-- ═══════════════════════════════════════════════════════════════

{% set otif_r = var('sap_score_otif_range') %}
{% set rej_r = var('sap_score_reject_range') %}
{% set stab_r = var('sap_score_stability_range') %}
{% set ppv_r = var('sap_score_ppv_range') %}

with otif_lines as (
    select
        *,
        strftime(promised_date, '%Y') || '-Q' || quarter(promised_date) as period
    from {{ ref('int_sap_schedule_line_otif') }}
    where is_due
),

quality_lots as (
    select
        *,
        strftime(receipt_date, '%Y') || '-Q' || quarter(receipt_date) as period
    from {{ ref('int_sap_inbound_quality') }}
    where has_usage_decision
),

price_items as (
    select
        *,
        strftime(po_date, '%Y') || '-Q' || quarter(po_date) as period
    from {{ ref('int_sap_price_variance') }}
),

vendors as (
    select * from {{ ref('stg_sap_vendor') }}
),

-- ── Delivery KPIs, by quarter and in total ──
delivery as (
    select
        vendor_id,
        coalesce(period, 'TOTAL')                                         as period,
        count(*)                                                          as due_lines,
        avg(case when is_otif then 1.0 else 0.0 end)                      as otif_rate,
        avg(case when is_on_time then 1.0 else 0.0 end)                   as on_time_rate,
        avg(case when is_in_full then 1.0 else 0.0 end)                   as in_full_rate,
        sum(case when otif_status = 'LATE' then 1 else 0 end)             as late_lines,
        sum(case when otif_status = 'SHORT' then 1 else 0 end)            as short_lines,
        sum(case when otif_status = 'TOO_EARLY' then 1 else 0 end)        as too_early_lines,
        sum(case when otif_status = 'NOT_DELIVERED' then 1 else 0 end)    as not_delivered_lines,
        avg(arrival_deviation_days)                                       as avg_arrival_deviation_days,
        stddev_samp(arrival_deviation_days)                               as arrival_stddev_days,
        avg(actual_lead_time_days)                                        as avg_actual_lead_time_days,
        avg(planned_lead_time_days)                                       as avg_planned_lead_time_days
    from otif_lines
    group by grouping sets ((vendor_id, period), (vendor_id))
),

-- ── Quality KPIs ──
quality as (
    select
        vendor_id,
        coalesce(period, 'TOTAL')                                         as period,
        count(*)                                                          as inspection_lots,
        sum(lot_qty)                                                      as inspected_qty,
        sum(rejected_qty)                                                 as rejected_qty,
        sum(rejected_qty) * 1.0 / nullif(sum(lot_qty), 0)                 as rejection_rate,
        avg(case when is_lot_rejected then 1.0 else 0.0 end)              as lot_rejection_rate,
        sum(rejected_value_eur)                                           as rejected_value_eur
    from quality_lots
    group by grouping sets ((vendor_id, period), (vendor_id))
),

-- ── Price KPIs ──
price as (
    select
        vendor_id,
        coalesce(period, 'TOTAL')                                         as period,
        count(*)                                                          as po_items,
        sum(net_value_eur)                                                as spend_eur,
        sum(contract_value_eur)                                           as contract_value_eur,
        sum(ppv_eur)                                                      as ppv_eur,
        sum(ppv_eur) / nullif(sum(contract_value_eur), 0)                 as ppv_pct
    from price_items
    group by grouping sets ((vendor_id, period), (vendor_id))
),

periods as (
    select vendor_id, period from delivery
    union
    select vendor_id, period from quality
    union
    select vendor_id, period from price
),

combined as (
    select
        p.vendor_id,
        p.period,
        case when p.period = 'TOTAL' then 'TOTAL' else 'QUARTER' end      as period_type,
        d.* exclude (vendor_id, period),
        q.* exclude (vendor_id, period),
        pr.* exclude (vendor_id, period)
    from periods p
    left join delivery d on d.vendor_id = p.vendor_id and d.period = p.period
    left join quality q  on q.vendor_id = p.vendor_id and q.period = p.period
    left join price pr   on pr.vendor_id = p.vendor_id and pr.period = p.period
),

scored as (
    select
        *,
        {{ score_linear('otif_rate', otif_r[0], otif_r[1]) }}             as otif_score,
        {{ score_linear('rejection_rate', rej_r[0], rej_r[1]) }}          as quality_score,
        {{ score_linear('arrival_stddev_days', stab_r[0], stab_r[1]) }}   as stability_score,
        {{ score_linear('ppv_pct', ppv_r[0], ppv_r[1]) }}                 as price_score
    from combined
),

weighted as (
    select
        *,
        round(
              {{ var('sap_score_weight_otif') }}      * otif_score
            + {{ var('sap_score_weight_quality') }}   * quality_score
            + {{ var('sap_score_weight_stability') }} * stability_score
            + {{ var('sap_score_weight_price') }}     * price_score
        , 1)                                                              as supplier_score
    from scored
)

select
    w.vendor_id || '-' || w.period                                        as scorecard_key,
    w.vendor_id,
    v.vendor_number,
    v.vendor_name,
    v.country_code,
    v.legacy_supplier_id,
    w.period,
    w.period_type,

    -- ── Score and grade ──
    w.supplier_score,
    case
        when w.supplier_score >= {{ var('sap_grade_a_min') }} then 'A'
        when w.supplier_score >= {{ var('sap_grade_b_min') }} then 'B'
        else 'C'
    end                                                                   as supplier_grade,
    case
        when w.supplier_score >= {{ var('sap_grade_a_min') }} then 'Preferred'
        when w.supplier_score >= {{ var('sap_grade_b_min') }} then 'Monitor'
        else 'Improvement plan'
    end                                                                   as grade_action,
    coalesce(w.due_lines, 0) < {{ var('sap_score_min_lines') }}           as is_low_volume,
    round(w.otif_score, 1)                                                as otif_score,
    round(w.quality_score, 1)                                             as quality_score,
    round(w.stability_score, 1)                                           as stability_score,
    round(w.price_score, 1)                                               as price_score,

    -- ── Delivery ──
    w.due_lines,
    round(w.otif_rate, 4)                                                 as otif_rate,
    round(w.on_time_rate, 4)                                              as on_time_rate,
    round(w.in_full_rate, 4)                                              as in_full_rate,
    w.late_lines,
    w.short_lines,
    w.too_early_lines,
    w.not_delivered_lines,
    round(w.avg_arrival_deviation_days, 2)                                as avg_arrival_deviation_days,
    round(w.arrival_stddev_days, 2)                                       as arrival_stddev_days,
    round(w.avg_planned_lead_time_days, 1)                                as avg_planned_lead_time_days,
    round(w.avg_actual_lead_time_days, 1)                                 as avg_actual_lead_time_days,

    -- ── Quality ──
    w.inspection_lots,
    w.inspected_qty,
    w.rejected_qty,
    round(w.rejection_rate, 4)                                            as rejection_rate,
    round(w.lot_rejection_rate, 4)                                        as lot_rejection_rate,
    round(w.rejected_value_eur, 2)                                        as rejected_value_eur,

    -- ── Price ──
    w.po_items,
    round(w.spend_eur, 2)                                                 as spend_eur,
    round(w.ppv_eur, 2)                                                   as ppv_eur,
    round(w.ppv_pct, 4)                                                   as ppv_pct

from weighted w
join vendors v on v.vendor_id = w.vendor_id
