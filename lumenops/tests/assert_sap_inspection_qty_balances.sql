-- Every inspection lot quantity is either accepted or rejected, never both
-- missing or more than received; the lot matches its goods receipt quantity.
select
    l.inspection_lot_id,
    l.lot_qty,
    l.accepted_qty,
    l.rejected_qty,
    m.quantity as gr_qty
from {{ ref('stg_sap_inspection_lot') }} l
join {{ ref('stg_sap_goods_movement') }} m on m.movement_key = l.gr_movement_key
where l.accepted_qty + l.rejected_qty <> l.lot_qty
   or l.lot_qty <> m.quantity
   or l.accepted_qty < 0
   or l.rejected_qty < 0
