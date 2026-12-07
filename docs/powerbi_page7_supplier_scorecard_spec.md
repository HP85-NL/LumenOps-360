# Power BI Page 7 — Supplier Scorecard (build spec)

Build guide for the new dashboard page on top of `mart_supplier_scorecard` and `mart_supplier_otif_lines`. Matches the existing LumenOps 360 theme (`powerbi/LumenOps_360_Theme.json`) and the header used on Pages 1–6.

**Canvas:** 1280 × 720 px (16:9), page background `#F5F3EE`.
**Page name:** `Supplier Scorecard` · **Subtitle in header:** `Supplier Scorecard (SAP-style, simulated)`

---

## 1. Data connection

In Power BI Desktop: **Home → Get data → ODBC → DuckDB DSN** (same as the other marts), then select:

| Table | Rows | Use |
|---|---|---|
| `main_marts.mart_supplier_scorecard` | 56 (8 vendors × 6 quarters + 8 TOTAL rows) | All visuals on this page |
| `main_marts.mart_supplier_otif_lines` | 1,080 | Drill-through table (section 5) |

**Vendor table and relationships.** Both marts have several rows per vendor, so link them through a small vendor table. Modeling → New table:

```DAX
dim_vendor =
SUMMARIZE (
    mart_supplier_scorecard,
    mart_supplier_scorecard[vendor_id],
    mart_supplier_scorecard[vendor_name],
    mart_supplier_scorecard[country_code]
)
```

Then in Model view create two relationships, both **one-to-many, single direction**:
- `dim_vendor[vendor_id]` (1) → `mart_supplier_scorecard[vendor_id]` (*)
- `dim_vendor[vendor_id]` (1) → `mart_supplier_otif_lines[vendor_id]` (*)

Use `dim_vendor[vendor_name]` and `dim_vendor[country_code]` in every visual that shows vendors (not the columns of the marts), so filters and drill-through reach both tables.

**Column formats** (Column tools):
- `otif_rate`, `on_time_rate`, `in_full_rate`, `rejection_rate`, `lot_rejection_rate`, `ppv_pct` → Percentage, 1 decimal
- `spend_eur`, `ppv_eur`, `rejected_value_eur` → Currency €, 0 decimals
- `supplier_score` and the four sub-scores → Decimal, 1 decimal
- `period` → Sort by column: `period` (alphabetical order is chronological: 2023-Q1 … 2024-Q2, then TOTAL)

## 2. DAX measures

Create a measure table `_Supplier Measures` (Home → Enter data → empty table), then add:

```DAX
Supplier OTIF % =
DIVIDE (
    SUMX ( mart_supplier_scorecard, mart_supplier_scorecard[otif_rate] * mart_supplier_scorecard[due_lines] ),
    SUM ( mart_supplier_scorecard[due_lines] )
)

Spend € = SUM ( mart_supplier_scorecard[spend_eur] )

C-Grade Spend % =
DIVIDE (
    CALCULATE ( [Spend €], mart_supplier_scorecard[supplier_grade] = "C" ),
    [Spend €]
)

Rejected Material € = SUM ( mart_supplier_scorecard[rejected_value_eur] )

PPV € = SUM ( mart_supplier_scorecard[ppv_eur] )

Rejection Rate % =
DIVIDE (
    SUM ( mart_supplier_scorecard[rejected_qty] ),
    SUM ( mart_supplier_scorecard[inspected_qty] )
)

Grade Colour =
SWITCH (
    SELECTEDVALUE ( mart_supplier_scorecard[supplier_grade] ),
    "A", "#4F7942",
    "B", "#D4A853",
    "C", "#E84A27",
    "#5C6B7A"
)

Heatmap Font =
IF ( UPPER ( SELECTEDVALUE ( mart_supplier_scorecard[is_low_volume] ) ) IN { "TRUE", "1" }, "#1B2A49", "#FFFFFF" )
```

`is_low_volume` arrives through ODBC as text ("true"/"false"), so `Heatmap Font` compares text rather than a Boolean.

The OTIF measure weights each vendor by its number of due lines, so the overall figure is 68.4%, not a simple average of vendor percentages.

## 3. Period slicer (controls the whole page except the heatmap)

| Property | Value |
|---|---|
| Field | `mart_supplier_scorecard[period]` |
| Style | Dropdown, **single select** |
| Default selection | `TOTAL` (select it, then save the file) |
| Selection | Turn on **Force selection**, so one period is always selected — otherwise quarter rows and TOTAL rows add up twice |
| Position | X 1060 · Y 112 · W 210 · H 56 |
| Header | "Period", Segoe UI Semibold 10 pt, `#1B2A49` |

## 4. Layout and visuals

### Header band (copy from Page 5, then edit)
- Rectangle X 0 · Y 0 · W 1280 · H 97, fill `#B9AA97`, no border.
- Title "LumenTech BV": Segoe UI Bold 20 pt, `#000000`, X 16 · Y 24.
- Subtitle "Supplier Scorecard (SAP-style, simulated)": Segoe UI Semibold 10 pt, `#1B2A49`, X 16 · Y 56.
- **Navigation:** there are now 8 buttons. Resize all to **W 112 · H 60**, gap 6 px, first button at X 334 · Y 18. Fill `#626A79`, text white Segoe UI Semibold 10 pt, rounded corners 10 px. New button "Supplier Scorecard" → Action: Page navigation → Supplier Scorecard. Add the same button to Pages 1–6.

### Row 1 — KPI cards (Y 112 · H 90)
Card style: white `#FFFFFF`, border `#E8E6E1`, rounded corners 15 px. Callout Segoe UI Semibold 28 pt `#1B2A49`; category label Segoe UI 12 pt `#5C6B7A`.

| # | Card | Measure | X | W | Value at TOTAL |
|---|---|---|---|---|---|
| 1 | Supplier OTIF | `Supplier OTIF %` | 10 | 200 | 68.4% |
| 2 | Spend with C-grade vendors | `C-Grade Spend %` | 220 | 200 | 47.3% |
| 3 | Rejected material | `Rejected Material €` | 430 | 200 | €109K |
| 4 | Price variance vs contract | `PPV €` | 640 | 200 | €31K |
| 5 | Component spend | `Spend €` | 850 | 200 | €6.3M |

Card 1: conditional colour on callout — below 0.80 `#E84A27`, 0.80–0.95 `#D4A853`, ≥ 0.95 `#4F7942`.

### Row 2 left — Supplier scorecard table (X 10 · Y 212 · W 760 · H 250)
Visual: **Table**. Title "Supplier Scorecard — weighted 40% OTIF · 30% quality · 15% stability · 15% price", Segoe UI Semibold 11 pt `#1B2A49`.

| Column | Field | Format |
|---|---|---|
| Vendor | `dim_vendor[vendor_name]` | — |
| Country | `dim_vendor[country_code]` | — |
| Grade | `supplier_grade` | Background: field value `Grade Colour`; font white, bold, centred |
| Score | `supplier_score` | Data bars, positive `#1B2A49` |
| OTIF | `otif_rate` | % 1 dp |
| Rejection | `rejection_rate` | % 2 dp |
| Arrival spread (days) | `arrival_stddev_days` | 1 dp |
| PPV % | `ppv_pct` | % 2 dp |
| Spend | `spend_eur` | € 0 dp |
| Action | `grade_action` | — |

Sort by Score descending. Font: values Segoe UI 10 pt `#2D2D2D`, column headers Segoe UI Semibold 10 pt `#1B2A49`, row padding 4 px, alternate row `#F5F3EE`.

### Row 2 right — Why lines miss OTIF (X 780 · Y 212 · W 490 · H 250)
Visual: **Stacked bar chart** (horizontal).
- Y-axis: `dim_vendor[vendor_name]`; X-axis: `late_lines`, `short_lines`, `too_early_lines`, `not_delivered_lines`
- Rename series: Late · Short · Too early · Not delivered
- Colours: Late `#E84A27` · Short `#D4A853` · Too early `#6B8CAE` · Not delivered `#5C6B7A`
- Title "Why schedule lines miss OTIF (count of lines)", Segoe UI Semibold 11 pt
- Legend top, Segoe UI 9 pt; sort by total descending

### Row 3 left — Score by quarter heatmap (X 10 · Y 472 · W 620 · H 238)
Visual: **Matrix**.
- Rows: `dim_vendor[vendor_name]` · Columns: `period` · Values: `supplier_score` (Sum)
- **Visual-level filter:** `period_type` = QUARTER
- **Edit interactions:** select the Period slicer → Format → Edit interactions → set this matrix to **None**, so the heatmap always shows all six quarters.
- Cell background: rules — `< 60` → `#E84A27`, `60–79.9` → `#D4A853`, `≥ 80` → `#4F7942`
- Font colour: Format style **Field value**, based on measure `Heatmap Font` — white normally, navy `#1B2A49` for low-volume quarters
- Tooltip: add `due_lines` so the number of deliveries behind each score is visible on hover
- Title "Supplier score by quarter (navy text = fewer than 20 deliveries)"

### Row 3 right — Spend vs score (X 640 · Y 472 · W 630 · H 238)
Visual: **Scatter chart**.
- X-axis: `spend_eur` (€) · Y-axis: `supplier_score` (0–100, fixed) · Values (details): `dim_vendor[vendor_name]` · Legend: `supplier_grade` · Size: `ppv_eur`
- Legend colours: A `#4F7942`, B `#D4A853`, C `#E84A27`
- **Analytics pane:** Y-axis constant line at 60, colour `#5C6B7A`, dashed, label "Improvement plan threshold"
- Category labels on, Segoe UI 9 pt
- Title "Spend vs supplier score — where the money sits"

### Data note in the header (X 16 · Y 76 · W 310 · H 18)
Text box, Segoe UI 8 pt `#1B2A49`: "SAP S/4HANA-style data model, simulated. OTIF: on time −3/+0 days, in full ≥ 98% accepted qty."

## 5. Drill-through page (optional, hidden)

Page "Supplier OTIF detail", hidden. Drill-through field: `dim_vendor[vendor_name]`. Right-click a vendor in the scorecard table → Drill through → Supplier OTIF detail.
- Table: `po_number`, `po_item`, `schedule_line`, `material_description`, `promised_date`, `first_receipt_date`, `arrival_deviation_days`, `scheduled_qty`, `accepted_qty_by_due`, `otif_status`
- Conditional font on `otif_status`: OTIF `#4F7942`, LATE `#E84A27`, SHORT `#D4A853`, TOO_EARLY `#6B8CAE`

## 6. Check before publishing

| Check | Expected (period = TOTAL) |
|---|---|
| Supplier OTIF card | 68.4% |
| C-grade spend card | 47.3% |
| Top of table | Taiwan SemiLED Corp, 95.2, A |
| Bottom of table | Guangdong OptoChip Co, 19.8, C |
| Heatmap Guangdong OptoChip 2024-Q1 | 7.4 (red) |

Then export a screenshot to `powerbi/screenshots/page7_supplier_scorecard.png` (1280 × 720) for the README.
