-- ═══════════════════════════════════════════════════════════════
--  Supplier OTIF detail — one row per due schedule line
--  Drill-through for the scorecard page: miss causes, trend by
--  month, and which materials and POs drive a vendor's score.
--  Data is simulated (SAP S/4HANA-style model).
-- ═══════════════════════════════════════════════════════════════

with lines as (
    select * from {{ ref('int_sap_schedule_line_otif') }}
),

vendors as (
    select * from {{ ref('stg_sap_vendor') }}
),

materials as (
    select * from {{ ref('stg_sap_material') }}
)

select
    l.schedule_line_key,
    l.po_number,
    l.po_item,
    l.schedule_line,
    l.vendor_id,
    v.vendor_name,
    v.country_code,
    l.material_id,
    m.material_description,
    l.material_group,
    l.po_date,
    l.promised_date,
    l.promised_year_month,
    strftime(l.promised_date, '%Y') || '-Q' || quarter(l.promised_date)    as promised_quarter,
    l.first_receipt_date,
    l.completed_date,
    l.scheduled_qty,
    l.accepted_qty_by_due,
    l.scheduled_qty - l.accepted_qty_by_due                                as qty_missing_at_due,
    round(l.scheduled_value_eur, 2)                                        as scheduled_value_eur,
    l.planned_lead_time_days,
    l.actual_lead_time_days,
    l.arrival_deviation_days,
    l.is_on_time,
    l.is_in_full,
    l.is_otif,
    l.otif_status

from lines l
join vendors v   on v.vendor_id = l.vendor_id
join materials m on m.material_id = l.material_id
where l.is_due
