-- SAP MSEG → material document lines for purchase order goods movements
-- 101 = goods receipt (debit, S); 122 = return to vendor (credit, H).
with source as (
    select * from {{ source('raw', 'sap_mseg') }}
)

select
    mblnr || '-' || mjahr || '-' || zeile                     as movement_key,
    mblnr                                                     as material_doc,
    cast(mjahr as integer)                                    as doc_year,
    cast(zeile as integer)                                    as doc_item,
    bwart                                                     as movement_type,
    shkzg                                                     as debit_credit,
    matnr                                                     as material_id,
    werks                                                     as plant,
    lifnr                                                     as vendor_id,
    ebeln                                                     as po_number,
    cast(ebelp as integer)                                    as po_item,
    ebeln || '-' || ebelp                                     as po_item_key,
    cast(menge as integer)                                    as quantity,
    case shkzg when 'H' then -1 else 1 end
        * cast(menge as integer)                              as signed_qty,
    cast(dmbtr as decimal(14, 2))                             as amount_eur,
    cast(budat as date)                                       as posting_date,
    lfbnr                                                     as reference_doc,   -- 122 → original 101
    cast(lfpos as integer)                                    as reference_doc_item,
    bwart = '101'                                             as is_goods_receipt,
    bwart = '122'                                             as is_return_to_vendor

from source
