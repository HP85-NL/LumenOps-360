-- SAP MARA (with MAKT short text) → purchased component master
with source as (
    select * from {{ source('raw', 'sap_mara') }}
)

select
    matnr   as material_id,
    maktx   as material_description,
    mtart   as material_type,      -- ROH = raw material
    matkl   as material_group,     -- PCB, LED_CHIP, DRIVER, HOUSING, OPTICS
    meins   as base_unit           -- ST = piece

from source
