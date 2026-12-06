-- ═══════════════════════════════════════════════════════════════
--  Inbound quality per inspection lot
-- ═══════════════════════════════════════════════════════════════
--  Rejection rate (quantity) = rejected_qty / lot_qty
--  Lot rejection rate        = lots with usage decision R / lots decided
--  Only lots with a usage decision by the cutoff date are evaluated.
-- ═══════════════════════════════════════════════════════════════

with lots as (
    select * from {{ ref('stg_sap_inspection_lot') }}
),

items as (
    select * from {{ ref('stg_sap_po_item') }}
),

receipts as (
    select * from {{ ref('stg_sap_goods_movement') }}
)

select
    l.inspection_lot_id,
    l.po_item_key,
    l.po_number,
    l.vendor_id,
    l.material_id,
    i.material_group,
    r.posting_date                                                as receipt_date,
    strftime(r.posting_date, '%Y-%m')                             as receipt_year_month,
    l.usage_decision_date,
    l.usage_decision_code,
    l.has_usage_decision,
    l.is_lot_rejected,
    l.lot_qty,
    l.accepted_qty,
    l.rejected_qty,
    l.rejected_qty * i.net_price_eur                              as rejected_value_eur,
    round(l.rejected_qty / nullif(l.lot_qty, 0), 4)               as lot_rejection_share,
    l.usage_decision_date - r.posting_date                        as inspection_days

from lots l
join items i    on i.po_item_key = l.po_item_key
join receipts r on r.movement_key = l.gr_movement_key
