-- SAP LFA1 → vendor master
-- lifnr keeps its leading zeros as the join key; vendor_number is the
-- display form (SAP's ALPHA conversion strips the zeros on screen).
with source as (
    select * from {{ source('raw', 'sap_lfa1') }}
)

select
    lifnr                                   as vendor_id,
    ltrim(lifnr, '0')                       as vendor_number,
    name1                                   as vendor_name,
    land1                                   as country_code,
    ort01                                   as city,
    ktokk                                   as account_group,
    coalesce(sperr, '') = 'X'               as is_posting_blocked,
    cast(erdat as date)                     as created_date,
    cast(zz_legacy_supplier_id as integer)  as legacy_supplier_id   -- → stg_dim_supplier

from source
