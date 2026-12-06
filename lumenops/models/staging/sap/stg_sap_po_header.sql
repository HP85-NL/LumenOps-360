-- SAP EKKO → purchase order header
with source as (
    select * from {{ source('raw', 'sap_ekko') }}
)

select
    ebeln                   as po_number,
    bukrs                   as company_code,
    bsart                   as po_type,           -- NB = standard purchase order
    lifnr                   as vendor_id,
    ekorg                   as purchasing_org,
    ekgrp                   as purchasing_group,
    waers                   as currency,
    cast(bedat as date)     as po_date,
    cast(aedat as date)     as changed_date

from source
