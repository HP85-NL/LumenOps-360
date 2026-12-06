# Supplier Performance Module — SAP S/4HANA-style Data Model (simulated)

**LumenTech BV, Eindhoven · 8 component vendors · Jan 2023 – Jun 2024**

> **Label:** SAP S/4HANA-style data model, simulated. The tables and field names mirror SAP MM (Materials Management) and QM (Quality Management). No SAP system was used, and every vendor behaviour was designed in `src/config_procurement.py`. The value of this module is the method — mapping SAP tables, defining OTIF correctly, and building a scorecard a purchasing team can act on — not the specific numbers.

---

## 1. Business question

LumenTech BV buys PCBs (printed circuit boards), LED chips, drivers, housings and optics from eight vendors in China, Taiwan, Germany and the Netherlands. Page 5 of the dashboard showed delivery dates only. Purchasing could not answer:

- Which vendors deliver **usable** parts, on time and in full?
- What does poor delivery and quality cost, beyond the purchase price?
- Which vendors should be preferred, monitored or put on an improvement plan?

## 2. Headline results (simulated data)

| Measure | Result |
|---|---|
| Supplier OTIF | **68.4%** of 1,080 due schedule lines (target 95%) |
| Spend with C-grade vendors | **€3.0M — 47.3%** of €6.3M component spend |
| Rejected material | **€109K** (2.19% of inspected quantity); €77K of it from C-grade vendors |
| Purchase price variance | **€30.6K** above contract (0.48%); €24.5K of it from C-grade vendors |

| Vendor | Country | Score | Grade | OTIF | Rejection | Arrival spread | PPV % |
|---|---|---|---|---|---|---|---|
| Taiwan SemiLED Corp | TW | 95.2 | A | 91.2% | 0.35% | 1.4 days | 0.10% |
| Brabant Power Systems BV | NL | 87.6 | A | 82.2% | 0.25% | 0.9 days | 0.21% |
| EuroBoard GmbH | DE | 85.2 | A | 93.4% | 1.96% | 2.2 days | 0.13% |
| Twente Optiform Kunststoffen BV | NL | 77.5 | B | 80.8% | 1.34% | 2.0 days | 0.36% |
| Ningbo AluCast Co | CN | 42.2 | C | 59.7% | 2.88% | 4.5 days | 0.37% |
| ShenZhen CircuitPro Ltd | CN | 40.2 | C | 53.2% | 2.48% | 3.3 days | 0.71% |
| Dongguan PowerDrive Electronics | CN | 34.8 | C | 53.2% | 1.98% | 5.8 days | 1.26% |
| Guangdong OptoChip Co | CN | 19.8 | C | 37.8% | 4.05% | 5.8 days | 0.94% |

**What it means:** the lowest-price vendors carry the most hidden cost — late and short deliveries, rejected lots and expedite surcharges. The A-grade vendors are priced 5–25% above the material base price, against 12–20% below base for the Chinese vendors (by design of the simulation), but they deliver predictably. Guangdong OptoChip's rejection rate doubles in 2024 (3.2% → 6.3%), which the quarterly scorecard surfaces.

**Recommendations a purchasing team could act on:**

| Decision | Who acts | Trade-off | How to monitor |
|---|---|---|---|
| Shift LED chip volume from Guangdong OptoChip to Taiwan SemiLED (already an approved source) | Category buyer, electronics | Higher unit price vs fewer line stops and returns | Quarterly score, OTIF and rejection rate |
| Improvement plan with Guangdong OptoChip on the 2024 quality slide (8D report, tightened inspection) | Supplier quality engineer | Inspection effort vs escaped defects | Rejection rate per quarter |
| Second source for drivers: increase Brabant Power share for high-voltage drivers | Category buyer, drivers | ~25% higher price vs 0.9-day arrival spread | Spend share, PPV, OTIF |
| Review safety stock for vendors with arrival spread > 4 days | Material planner | Working capital vs shortage risk | Arrival spread per vendor |

These are illustrations of how the scorecard supports decisions, not findings about real companies.

---

## 3. Data model — SAP tables to dbt staging

Raw tables are loaded as text, like a real SAP extract (leading zeros kept on keys). The staging layer renames and types every field.

| SAP table | Content | Raw CSV | Staging model | Key |
|---|---|---|---|---|
| LFA1 | Vendor master | `sap_lfa1` | `stg_sap_vendor` | `vendor_id` |
| MARA / MAKT | Material master + short text | `sap_mara` | `stg_sap_material` | `material_id` |
| EINE | Purchasing info record (contract price) | `sap_eine` | `stg_sap_info_record` | `info_record_price_key` |
| EKKO | Purchase order header | `sap_ekko` | `stg_sap_po_header` | `po_number` |
| EKPO | Purchase order item | `sap_ekpo` | `stg_sap_po_item` | `po_item_key` |
| EKET | Delivery schedule line | `sap_eket` | `stg_sap_schedule_line` | `schedule_line_key` |
| MSEG | Material document (101 receipt, 122 return) | `sap_mseg` | `stg_sap_goods_movement` | `movement_key` |
| QALS | Inspection lot (type 01, goods receipt) | `sap_qals` | `stg_sap_inspection_lot` | `inspection_lot_id` |

**Key field mapping**

| SAP field | Meaning | Renamed to |
|---|---|---|
| `LIFNR` | Vendor number | `vendor_id` (with zeros), `vendor_number` (display, zeros stripped like SAP's ALPHA conversion) |
| `EBELN` / `EBELP` / `ETENR` | PO number / item / schedule line | `po_number` / `po_item` / `schedule_line` |
| `BEDAT` | PO date | `po_date` |
| `EINDT` | Promised delivery date | `promised_date` |
| `NETPR` / `PEINH` | Net price / price unit | `net_price_eur` (= NETPR ÷ PEINH) |
| `BWART` | Movement type (101 receipt, 122 return) | `movement_type`, `is_goods_receipt`, `is_return_to_vendor` |
| `SHKZG` | Debit/credit (S/H) | `debit_credit`, `signed_qty` |
| `BUDAT` | Posting date | `posting_date` |
| `LFBNR` / `LFPOS` | Reference document of a return | `reference_doc` / `reference_doc_item` |
| `LMENGE01` / `LMENGE07` | Qty to unrestricted stock / returned to vendor | `accepted_qty` / `rejected_qty` |
| `VCODE` | Usage decision code (A accept, R reject) | `usage_decision_code`, `is_lot_rejected` |
| `ZZ_LEGACY_SUPPLIER_ID` | Custom field linking to the original `dim_supplier` | `legacy_supplier_id` |

**Simplifications (stated openly):** time-dependent prices sit on EINE validity rows instead of condition tables (A017/KONP); MAKT short text is carried on MARA; invoices (RBKP/RSEG) are out of scope, so PPV is measured at PO level.

## 4. KPI logic

Definitions are dbt variables in `lumenops/dbt_project.yml`; formulas and targets are in [`kpi_definitions.md`](kpi_definitions.md).

**Matching receipts to schedule lines.** SAP posts goods receipts against the PO item, not the schedule line. `int_sap_schedule_line_otif` allocates accepted quantity first-in-first-out: cumulative accepted quantity per item is compared with cumulative scheduled quantity, line by line. A test (`assert_sap_otif_allocation_reconciles`) proves the allocation neither creates nor loses quantity.

**Why accepted quantity.** A lot of 10,000 LED chips with 600 rejected is not "in full" for production. Stock still in inspection at the cut-off date is not counted as usable.

**Why a 2% tolerance.** With zero tolerance, one rejected chip in 100,000 fails the line and OTIF falls to 0.6% for every vendor — the KPI stops separating good from bad vendors. 2% mirrors SAP's under-delivery tolerance; rejections are still captured by the quality KPI.

**Scorecard.** Each KPI is scored 0–100 against fixed targets (not ranked against other vendors), then weighted 40/30/15/15. Fixed targets mean a vendor's score changes only when its own performance changes.

## 5. Data quality

71 tests in total: 65 schema tests (keys, accepted values, relationships) across staging, intermediate and marts, plus 6 singular tests:

| Test | What it proves |
|---|---|
| `assert_sap_schedule_qty_equals_item_qty` | Schedule lines add up to the PO item quantity |
| `assert_sap_inspection_qty_balances` | Every inspected unit is accepted or rejected; lot = receipt quantity |
| `assert_sap_returns_reference_a_receipt` | Every 122 return points to an earlier 101 receipt and never exceeds it |
| `assert_sap_otif_logic_consistent` | OTIF = on time AND in full; status agrees with flags |
| `assert_sap_otif_allocation_reconciles` | FIFO allocation creates or loses no quantity |
| `assert_sap_scorecard_valid` | Scores within 0–100, weights sum to 1, totals match line detail |

## 6. Limitations

- **Simulated data.** Vendor profiles (on-time probability, quality, price level, the 2024 quality slide) were designed in `config_procurement.py`. The scorecard finds these patterns because they were built in.
- **Small quarterly samples.** 18 of 48 vendor-quarters have fewer than 20 due schedule lines; their scores swing with a few deliveries and are flagged `is_low_volume`. Lead with the 18-month totals.
- **PO-level PPV.** Without invoices, price variance is measured when the PO is issued, not when it is paid.
- **Not connected to production.** Shortages are not yet linked to line stoppages on Pages 2–3; that link is the natural next step.

## 7. How to run

```
python src\\generate_procurement.py      # optional: CSVs are already in data\\raw
python src\\load_to_duckdb.py
cd lumenops
dbt build --profiles-dir .
```
