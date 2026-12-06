-- Schedule lines must add up to the ordered quantity of their PO item.
-- Returns failing items (an empty result = pass).
select
    i.po_item_key,
    i.order_qty,
    sum(s.scheduled_qty) as scheduled_qty
from {{ ref('stg_sap_po_item') }} i
join {{ ref('stg_sap_schedule_line') }} s on s.po_item_key = i.po_item_key
group by i.po_item_key, i.order_qty
having sum(s.scheduled_qty) <> i.order_qty
