-- SAP EINE → purchasing info record (contract price per vendor and material)
-- One row per price validity period. In SAP, time-dependent prices sit in
-- condition tables (A017/KONP); the simulation carries validity on EINE.
with source as (
    select * from {{ source('raw', 'sap_eine') }}
)

select
    infnr || '-' || datab                                     as info_record_price_key,
    infnr                                                     as info_record_id,
    lifnr                                                     as vendor_id,
    matnr                                                     as material_id,
    ekorg                                                     as purchasing_org,
    werks                                                     as plant,
    cast(netpr as decimal(12, 4)) / cast(peinh as integer)    as contract_price_eur,
    waers                                                     as currency,
    cast(aplfz as integer)                                    as planned_lead_time_days,
    cast(datab as date)                                       as valid_from,
    cast(datbi as date)                                       as valid_to

from source
