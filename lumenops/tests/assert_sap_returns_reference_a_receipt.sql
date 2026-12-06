-- Each 122 return must point to a 101 receipt on the same PO item,
-- posted on or after that receipt, and must not return more than was received.
select r.movement_key
from {{ ref('stg_sap_goods_movement') }} r
left join {{ ref('stg_sap_goods_movement') }} g
    on  g.material_doc = r.reference_doc
    and g.doc_item     = r.reference_doc_item
    and g.is_goods_receipt
where r.is_return_to_vendor
  and (
        g.movement_key is null
     or g.po_item_key  <> r.po_item_key
     or r.posting_date <  g.posting_date
     or r.quantity     >  g.quantity
  )
