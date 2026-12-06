-- FIFO allocation must not create or lose quantity: per PO item, the accepted
-- quantity allocated to its schedule lines equals the accepted quantity
-- received (capped at the ordered quantity).
with allocated as (
    select po_item_key, sum(accepted_qty_to_date) as allocated_qty
    from {{ ref('int_sap_schedule_line_otif') }}
    group by po_item_key
),

accepted as (
    select
        r.po_item_key,
        sum(case when l.has_usage_decision then l.accepted_qty else 0 end) as accepted_qty
    from {{ ref('stg_sap_goods_movement') }} r
    left join {{ ref('stg_sap_inspection_lot') }} l on l.gr_movement_key = r.movement_key
    where r.is_goods_receipt
    group by r.po_item_key
)

select a.po_item_key, a.allocated_qty, least(coalesce(c.accepted_qty, 0), i.order_qty) as expected_qty
from allocated a
join {{ ref('stg_sap_po_item') }} i on i.po_item_key = a.po_item_key
left join accepted c on c.po_item_key = a.po_item_key
where a.allocated_qty <> least(coalesce(c.accepted_qty, 0), i.order_qty)
