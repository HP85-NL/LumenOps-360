-- SAP QALS → goods receipt inspection lots (inspection type 01)
-- lmenge01 = accepted to unrestricted stock; lmenge07 = returned to vendor.
with source as (
    select * from {{ source('raw', 'sap_qals') }}
)

select
    prueflos                                  as inspection_lot_id,
    art                                       as inspection_type,
    matnr                                     as material_id,
    werks                                     as plant,
    lifnr                                     as vendor_id,
    ebeln                                     as po_number,
    cast(ebelp as integer)                    as po_item,
    ebeln || '-' || ebelp                     as po_item_key,
    mblnr || '-' || mjahr || '-' || zeile     as gr_movement_key,      -- → 101 receipt
    cast(losmenge as integer)                 as lot_qty,
    cast(lmenge01 as integer)                 as accepted_qty,
    cast(lmenge07 as integer)                 as rejected_qty,
    cast(enstehdat as date)                   as lot_created_date,
    cast(vdatum as date)                      as usage_decision_date,
    nullif(vcode, '')                         as usage_decision_code,  -- A accept, R reject
    vdatum is not null                        as has_usage_decision,
    coalesce(vcode, '') = 'R'                 as is_lot_rejected

from source
