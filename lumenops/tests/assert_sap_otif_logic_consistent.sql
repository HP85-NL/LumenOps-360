-- OTIF must equal on time AND in full, the status must agree with the flags,
-- and allocated quantities can never exceed the scheduled quantity.
select schedule_line_key
from {{ ref('int_sap_schedule_line_otif') }}
where is_otif <> (is_on_time and is_in_full)
   or (is_due and is_otif <> (otif_status = 'OTIF'))
   or accepted_qty_by_due > scheduled_qty
   or accepted_qty_to_date > scheduled_qty
   or accepted_qty_by_due > accepted_qty_to_date
   or (completed_date is not null and completed_date < first_receipt_date)
