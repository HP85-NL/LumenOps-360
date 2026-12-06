-- SAP EKET → delivery schedule line (what was promised, when)
-- An item can have several schedule lines; OTIF is measured per line.
with source as (
    select * from {{ source('raw', 'sap_eket') }}
)

select
    ebeln || '-' || ebelp || '-' || etenr     as schedule_line_key,
    ebeln || '-' || ebelp                     as po_item_key,
    ebeln                                     as po_number,
    cast(ebelp as integer)                    as po_item,
    cast(etenr as integer)                    as schedule_line,
    cast(eindt as date)                       as promised_date,
    cast(menge as integer)                    as scheduled_qty,
    cast(wemng as integer)                    as net_received_qty   -- SAP WEMNG, net of returns

from source
