-- SAP EKPO → purchase order item
with source as (
    select * from {{ source('raw', 'sap_ekpo') }}
)

select
    ebeln || '-' || ebelp                                     as po_item_key,
    ebeln                                                     as po_number,
    cast(ebelp as integer)                                    as po_item,
    matnr                                                     as material_id,
    txz01                                                     as item_text,
    matkl                                                     as material_group,
    werks                                                     as plant,
    cast(menge as integer)                                    as order_qty,
    meins                                                     as order_unit,
    cast(netpr as decimal(12, 4)) / cast(peinh as integer)    as net_price_eur,
    cast(netwr as decimal(14, 2))                             as net_value_eur,
    infnr                                                     as info_record_id,
    coalesce(loekz, '') = 'L'                                 as is_deleted,
    coalesce(elikz, '') = 'X'                                 as is_delivery_completed

from source
