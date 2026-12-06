"""
LumenOps 360 — Procurement Module Configuration
================================================
Parameters for the SAP S/4HANA-style procurement data (simulated).

The table and field names mirror standard SAP MM (Materials Management)
tables so the dbt staging layer has to do what a real SAP extract needs:
rename cryptic fields, cast types and join header, item and schedule data.

  LFA1  vendor master            EKKO  purchase order header
  MARA  material master          EKPO  purchase order item
  EINE  purchasing info record   EKET  delivery schedule line
  MSEG  material document (goods movements: 101 receipt, 122 return)
  QALS  inspection lot (goods receipt inspection, usage decision)

Every vendor behaviour below is a deliberate simulation choice. The
dbt models and the dashboard must not present these patterns as
discoveries about a real company.

The four existing suppliers (dim_supplier 1-4) keep their on-time
baselines and planned lead times; four fictional vendors are added for
drivers, housings and optics, which appear in the product BOMs.
"""

from datetime import date

# ─── Global ──────────────────────────────────────────────────
# Separate seed so the original 14 CSVs (seed 42) stay byte-identical.
RANDOM_SEED = 4242
START_DATE = date(2023, 1, 1)
END_DATE = date(2024, 6, 30)       # goods receipts after this date are not posted
OUTPUT_DIR = "data/raw"

PLANT = "NL01"                     # LumenTech BV, Eindhoven
PURCH_ORG = "1000"
COMPANY_CODE = "1000"
CURRENCY = "EUR"

# ─── Volume targets ─────────────────────────────────────────
POS_PER_VENDOR_PER_MONTH = (2, 5)  # inclusive range, drawn per vendor-month
ITEMS_PER_PO = (1, 3)              # capped by the vendor's material count
SPLIT_SCHEDULE_PROB = 0.25         # item delivered in two scheduled tranches
SPLIT_GAP_DAYS = (7, 21)

# Price revision on all info records (annual contract renegotiation)
PRICE_REVISION_DATE = date(2024, 1, 1)

# Tolerance used by the dbt OTIF logic (documented here for one source of truth)
OTIF_EARLY_TOLERANCE_DAYS = 3      # up to 3 days early still counts as on time
OTIF_LATE_TOLERANCE_DAYS = 0       # no grace for late deliveries

# ─── Material master (from the product BOMs in config.py) ───
# matnr, description, material group, base price EUR, typical PO qty range
MATERIALS = [
    {"matnr": "PCB-PNL-001", "maktx": "PCB panel, aluminium core",      "matkl": "PCB",      "base_price": 2.40, "qty": (1500, 6000)},
    {"matnr": "PCB-STR-001", "maktx": "PCB strip, edge-lit",            "matkl": "PCB",      "base_price": 1.60, "qty": (1500, 6000)},
    {"matnr": "PCB-RND-001", "maktx": "PCB round, bulb",                "matkl": "PCB",      "base_price": 0.45, "qty": (5000, 20000)},
    {"matnr": "LED-SMD-001", "maktx": "LED chip SMD 2835",              "matkl": "LED_CHIP", "base_price": 0.11, "qty": (40000, 150000)},
    {"matnr": "LED-COB-001", "maktx": "COB module 15W",                 "matkl": "LED_CHIP", "base_price": 0.95, "qty": (2000, 8000)},
    {"matnr": "DRV-STD-001", "maktx": "LED driver 40W constant current","matkl": "DRIVER",   "base_price": 3.20, "qty": (1000, 4000)},
    {"matnr": "DRV-HV-001",  "maktx": "LED driver 150W high voltage",   "matkl": "DRIVER",   "base_price": 8.90, "qty": (400, 1500)},
    {"matnr": "DRV-CMP-001", "maktx": "LED driver compact (bulb/COB)",  "matkl": "DRIVER",   "base_price": 0.85, "qty": (3000, 12000)},
    {"matnr": "HSG-DCS-001", "maktx": "Housing die-cast aluminium",     "matkl": "HOUSING",  "base_price": 7.80, "qty": (500, 2000)},
    {"matnr": "HSG-FIN-001", "maktx": "Housing finned (high bay)",      "matkl": "HOUSING",  "base_price": 9.50, "qty": (300, 1200)},
    {"matnr": "HSG-ALU-001", "maktx": "Housing aluminium downlight",    "matkl": "HOUSING",  "base_price": 1.90, "qty": (1000, 4000)},
    {"matnr": "HSG-PC-001",  "maktx": "Housing polycarbonate",          "matkl": "HOUSING",  "base_price": 1.70, "qty": (1000, 4000)},
    {"matnr": "OPT-LNS-001", "maktx": "Lens array PMMA",                "matkl": "OPTICS",   "base_price": 0.70, "qty": (1500, 6000)},
    {"matnr": "OPT-DIF-001", "maktx": "Diffuser opal PC",               "matkl": "OPTICS",   "base_price": 0.55, "qty": (2000, 8000)},
    {"matnr": "OPT-LGP-001", "maktx": "Light guide plate 600x600",      "matkl": "OPTICS",   "base_price": 2.10, "qty": (800, 3000)},
]

# ─── Vendor master and simulated behaviour profiles ─────────
# legacy_supplier_id links to dim_supplier (None = new vendor)
# aplfz           planned delivery time in days (info record)
# on_time_prob    probability a schedule line arrives within tolerance
# late_mean_days  mean lateness when late (exponential)
# lt_noise_sd     day-to-day noise on early/on-time arrivals
# partial_prob    probability the first receipt is short (rest follows later)
# reject_rate     mean share of a lot rejected at inspection
# price_index     vendor price vs material base price (1.00 = base)
# ppv_events      probability a PO price deviates from the info record
# ppv_range       relative deviation when it happens (e.g. expedite surcharge)
# materials       materials this vendor supplies (info records)
VENDORS = [
    {"lifnr": "0000100001", "legacy_supplier_id": 1, "name1": "ShenZhen CircuitPro Ltd",
     "land1": "CN", "ort01": "Shenzhen", "ktokk": "LIEF",
     "aplfz": 21, "on_time_prob": 0.82, "late_mean_days": 5.0, "lt_noise_sd": 1.5,
     "partial_prob": 0.10, "reject_rate": 0.022, "price_index": 0.85,
     "ppv_events": 0.18, "ppv_range": (0.03, 0.12),
     "materials": ["PCB-PNL-001", "PCB-STR-001", "PCB-RND-001"]},
    {"lifnr": "0000100002", "legacy_supplier_id": 2, "name1": "Guangdong OptoChip Co",
     "land1": "CN", "ort01": "Guangzhou", "ktokk": "LIEF",
     "aplfz": 28, "on_time_prob": 0.79, "late_mean_days": 6.0, "lt_noise_sd": 2.0,
     "partial_prob": 0.14, "reject_rate": 0.020, "price_index": 0.82,
     "ppv_events": 0.20, "ppv_range": (0.04, 0.15),
     # quality drift: reject rate multiplied from this date (simulated story)
     "quality_drift_from": date(2024, 1, 1), "quality_drift_factor": 2.2,
     "materials": ["LED-SMD-001", "LED-COB-001"]},
    {"lifnr": "0000100003", "legacy_supplier_id": 3, "name1": "Taiwan SemiLED Corp",
     "land1": "TW", "ort01": "Hsinchu", "ktokk": "LIEF",
     "aplfz": 18, "on_time_prob": 0.91, "late_mean_days": 3.0, "lt_noise_sd": 1.0,
     "partial_prob": 0.05, "reject_rate": 0.008, "price_index": 1.05,
     "ppv_events": 0.06, "ppv_range": (0.02, 0.06),
     "materials": ["LED-SMD-001", "LED-COB-001"]},
    {"lifnr": "0000100004", "legacy_supplier_id": 4, "name1": "EuroBoard GmbH",
     "land1": "DE", "ort01": "Nürnberg", "ktokk": "LIEF",
     "aplfz": 10, "on_time_prob": 0.95, "late_mean_days": 2.0, "lt_noise_sd": 0.7,
     "partial_prob": 0.03, "reject_rate": 0.006, "price_index": 1.18,
     "ppv_events": 0.05, "ppv_range": (0.01, 0.04),
     "materials": ["PCB-PNL-001", "PCB-STR-001"]},
    {"lifnr": "0000100005", "legacy_supplier_id": None, "name1": "Dongguan PowerDrive Electronics",
     "land1": "CN", "ort01": "Dongguan", "ktokk": "LIEF",
     "aplfz": 30, "on_time_prob": 0.76, "late_mean_days": 7.0, "lt_noise_sd": 2.5,
     "partial_prob": 0.15, "reject_rate": 0.018, "price_index": 0.80,
     "ppv_events": 0.22, "ppv_range": (0.04, 0.14),
     "materials": ["DRV-STD-001", "DRV-HV-001", "DRV-CMP-001"]},
    {"lifnr": "0000100006", "legacy_supplier_id": None, "name1": "Brabant Power Systems BV",
     "land1": "NL", "ort01": "Tilburg", "ktokk": "LIEF",
     "aplfz": 7, "on_time_prob": 0.93, "late_mean_days": 2.0, "lt_noise_sd": 0.6,
     "partial_prob": 0.04, "reject_rate": 0.005, "price_index": 1.25,
     "ppv_events": 0.05, "ppv_range": (0.01, 0.04),
     "materials": ["DRV-STD-001", "DRV-HV-001"]},
    {"lifnr": "0000100007", "legacy_supplier_id": None, "name1": "Ningbo AluCast Co",
     "land1": "CN", "ort01": "Ningbo", "ktokk": "LIEF",
     "aplfz": 35, "on_time_prob": 0.80, "late_mean_days": 6.0, "lt_noise_sd": 2.5,
     "partial_prob": 0.12, "reject_rate": 0.015, "price_index": 0.88,
     "ppv_events": 0.15, "ppv_range": (0.03, 0.10),
     "materials": ["HSG-DCS-001", "HSG-FIN-001", "HSG-ALU-001"]},
    {"lifnr": "0000100008", "legacy_supplier_id": None, "name1": "Twente Optiform Kunststoffen BV",
     "land1": "NL", "ort01": "Enschede", "ktokk": "LIEF",
     "aplfz": 12, "on_time_prob": 0.88, "late_mean_days": 3.0, "lt_noise_sd": 1.0,
     "partial_prob": 0.06, "reject_rate": 0.010, "price_index": 1.10,
     "ppv_events": 0.08, "ppv_range": (0.02, 0.06),
     "materials": ["HSG-PC-001", "OPT-LNS-001", "OPT-DIF-001", "OPT-LGP-001"]},
]

# Price revision at PRICE_REVISION_DATE, by vendor country (contract renegotiation)
PRICE_REVISION_BY_COUNTRY = {"CN": 0.06, "TW": 0.03, "DE": 0.02, "NL": 0.025}

# Purchasing groups (EKGRP) by material group
PURCH_GROUP = {"PCB": "E01", "LED_CHIP": "E01", "DRIVER": "E02", "HOUSING": "M01", "OPTICS": "M01"}
