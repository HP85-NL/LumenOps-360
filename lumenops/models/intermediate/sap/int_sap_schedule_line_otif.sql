-- ═══════════════════════════════════════════════════════════════
--  OTIF (on time, in full) per delivery schedule line
-- ═══════════════════════════════════════════════════════════════
--  Definitions (dbt_project.yml vars):
--    On time  : the first accepted goods for the line arrive between
--               promised_date − 3 days and promised_date + 0 days.
--    In full  : at least 98% of the line quantity ACCEPTED (goods receipt
--               minus quantity rejected at inspection) by the promised date.
--               The 2% mirrors SAP's under-delivery tolerance (EKPO-UNTTO).
--    OTIF     : on time AND in full. Each missed line gets one root
--               cause in otif_status: TOO_EARLY, LATE, SHORT, NOT_DELIVERED.
--
--  How receipts are matched to schedule lines:
--    SAP posts goods receipts against the PO item, not the schedule line.
--    Accepted quantities are therefore allocated first-in-first-out:
--    cumulative accepted quantity per item is compared with cumulative
--    scheduled quantity, line by line in schedule order.
--
--  Accepted quantity counts only for lots with a usage decision by the
--  cutoff date; stock still in inspection is not yet usable.
--  Only lines due on or before the cutoff date are evaluated (is_due).
-- ═══════════════════════════════════════════════════════════════

{% set cutoff = "date '" ~ var('sap_data_cutoff_date') ~ "'" %}
{% set early = var('sap_otif_early_tolerance_days') %}
{% set late = var('sap_otif_late_tolerance_days') %}
{% set tol = var('sap_in_full_tolerance_pct') %}

with schedule as (
    select * from {{ ref('stg_sap_schedule_line') }}
),

items as (
    select * from {{ ref('stg_sap_po_item') }}
),

headers as (
    select * from {{ ref('stg_sap_po_header') }}
),

receipts as (
    select * from {{ ref('stg_sap_goods_movement') }}
    where is_goods_receipt
),

lots as (
    select * from {{ ref('stg_sap_inspection_lot') }}
),

-- Accepted quantity per goods receipt
accepted_receipts as (
    select
        r.po_item_key,
        r.posting_date,
        case
            when l.has_usage_decision then l.accepted_qty
            else 0
        end as accepted_qty
    from receipts r
    left join lots l on l.gr_movement_key = r.movement_key
),

-- Cumulative accepted quantity per PO item, by posting date
cumulative_accepted as (
    select
        po_item_key,
        posting_date,
        sum(sum(accepted_qty)) over (
            partition by po_item_key
            order by posting_date
            rows between unbounded preceding and current row
        ) as cum_accepted_qty
    from accepted_receipts
    group by po_item_key, posting_date
),

-- Cumulative scheduled quantity per PO item, in schedule-line order
schedule_cumulative as (
    select
        s.*,
        sum(s.scheduled_qty) over (
            partition by s.po_item_key
            order by s.schedule_line
            rows between unbounded preceding and current row
        ) as cum_scheduled_qty
    from schedule s
),

-- FIFO allocation: when did each line start and finish being covered?
allocation as (
    select
        sc.schedule_line_key,
        min(case when ca.cum_accepted_qty > sc.cum_scheduled_qty - sc.scheduled_qty
                 then ca.posting_date end)                        as first_receipt_date,
        min(case when ca.cum_accepted_qty >= sc.cum_scheduled_qty
                 then ca.posting_date end)                        as completed_date,
        coalesce(max(case when ca.posting_date <= sc.promised_date + {{ late }}
                          then ca.cum_accepted_qty end), 0)       as cum_accepted_by_due,
        coalesce(max(ca.cum_accepted_qty), 0)                     as cum_accepted_to_date
    from schedule_cumulative sc
    left join cumulative_accepted ca on ca.po_item_key = sc.po_item_key
    group by sc.schedule_line_key
)

select
    sc.schedule_line_key,
    sc.po_item_key,
    sc.po_number,
    sc.po_item,
    sc.schedule_line,
    h.vendor_id,
    i.material_id,
    i.material_group,
    h.po_date,
    sc.promised_date,
    strftime(sc.promised_date, '%Y-%m')                           as promised_year_month,
    sc.scheduled_qty,
    i.net_price_eur,
    sc.scheduled_qty * i.net_price_eur                            as scheduled_value_eur,

    a.first_receipt_date,
    a.completed_date,

    -- Accepted quantity allocated to this line (capped at the line quantity)
    least(sc.scheduled_qty, greatest(0,
        a.cum_accepted_by_due - (sc.cum_scheduled_qty - sc.scheduled_qty)))   as accepted_qty_by_due,
    least(sc.scheduled_qty, greatest(0,
        a.cum_accepted_to_date - (sc.cum_scheduled_qty - sc.scheduled_qty)))  as accepted_qty_to_date,

    -- Lead times in days from PO date
    sc.promised_date - h.po_date                                  as planned_lead_time_days,
    a.first_receipt_date - h.po_date                              as actual_lead_time_days,
    a.first_receipt_date - sc.promised_date                       as arrival_deviation_days,  -- − early, + late
    a.completed_date - sc.promised_date                           as completion_deviation_days,

    -- ── KPI flags ──
    sc.promised_date <= {{ cutoff }}                              as is_due,

    -- On time: first accepted goods for this line arrive inside the window
    a.first_receipt_date is not null
        and a.first_receipt_date between sc.promised_date - {{ early }}
                                     and sc.promised_date + {{ late }}       as is_on_time,

    -- In full: ≥ (1 − tolerance) of the line quantity accepted by the promised date
    a.cum_accepted_by_due - (sc.cum_scheduled_qty - sc.scheduled_qty)
        >= sc.scheduled_qty * (1 - {{ tol }})                     as is_in_full,

    -- OTIF = on time AND in full (so the line was also completed in the window)
    a.first_receipt_date is not null
        and a.first_receipt_date between sc.promised_date - {{ early }}
                                     and sc.promised_date + {{ late }}
        and a.cum_accepted_by_due - (sc.cum_scheduled_qty - sc.scheduled_qty)
            >= sc.scheduled_qty * (1 - {{ tol }})                 as is_otif,

    -- One root cause per line, for the miss breakdown
    case
        when sc.promised_date > {{ cutoff }}                          then 'NOT_DUE'
        when a.first_receipt_date is null                             then 'NOT_DELIVERED'
        when a.first_receipt_date < sc.promised_date - {{ early }}    then 'TOO_EARLY'
        when a.first_receipt_date > sc.promised_date + {{ late }}     then 'LATE'
        when a.cum_accepted_by_due - (sc.cum_scheduled_qty - sc.scheduled_qty)
             < sc.scheduled_qty * (1 - {{ tol }})                     then 'SHORT'
        else 'OTIF'
    end                                                           as otif_status

from schedule_cumulative sc
join items i     on i.po_item_key = sc.po_item_key
join headers h   on h.po_number = sc.po_number
join allocation a on a.schedule_line_key = sc.schedule_line_key
