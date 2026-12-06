-- ═══════════════════════════════════════════════════════════════
--  PPV (purchase price variance) per purchase order item
-- ═══════════════════════════════════════════════════════════════
--  PPV = (PO net price − contract price valid on the PO date) × PO quantity
--  Positive = paid more than the contract (unfavourable).
--  Negative = paid less than the contract (favourable).
--  Measured at PO level: the price is committed when the PO is issued.
-- ═══════════════════════════════════════════════════════════════

with items as (
    select * from {{ ref('stg_sap_po_item') }}
),

headers as (
    select * from {{ ref('stg_sap_po_header') }}
),

info_records as (
    select * from {{ ref('stg_sap_info_record') }}
)

select
    i.po_item_key,
    i.po_number,
    i.po_item,
    h.vendor_id,
    i.material_id,
    i.material_group,
    h.po_date,
    strftime(h.po_date, '%Y-%m')                                  as po_year_month,
    i.order_qty,
    i.net_price_eur,
    ir.contract_price_eur,
    i.net_value_eur,
    i.order_qty * ir.contract_price_eur                           as contract_value_eur,

    i.net_price_eur - ir.contract_price_eur                       as ppv_per_unit_eur,
    round((i.net_price_eur - ir.contract_price_eur) * i.order_qty, 2) as ppv_eur,
    round((i.net_price_eur - ir.contract_price_eur)
          / nullif(ir.contract_price_eur, 0), 4)                  as ppv_pct,

    case
        when i.net_price_eur > ir.contract_price_eur then 'UNFAVOURABLE'
        when i.net_price_eur < ir.contract_price_eur then 'FAVOURABLE'
        else 'AT_CONTRACT'
    end                                                           as ppv_direction

from items i
join headers h on h.po_number = i.po_number
left join info_records ir
    on  ir.info_record_id = i.info_record_id
    and h.po_date between ir.valid_from and ir.valid_to
where not i.is_deleted
