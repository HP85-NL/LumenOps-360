#!/usr/bin/env python3
"""
LumenOps 360 — Procurement Data Generator (SAP S/4HANA-style, simulated)
========================================================================
Generates purchase-to-receipt data for LumenTech BV's component suppliers,
using SAP MM table and field names:

  sap_lfa1   vendor master                (LFA1)
  sap_mara   material master             (MARA, with MAKT short text)
  sap_eine   purchasing info record       (EINE, price validity simplified*)
  sap_ekko   purchase order header        (EKKO)
  sap_ekpo   purchase order item          (EKPO)
  sap_eket   delivery schedule line       (EKET)
  sap_mseg   material documents           (MSEG: 101 receipt, 122 return)
  sap_qals   inspection lots              (QALS: goods receipt inspection)

  * In SAP, time-dependent prices live in condition tables (A017/KONP).
    Here each info record carries datab/datbi validity rows instead.

Runs independently of generate_data.py with its own seed (4242), so the
original 14 CSVs and every published dashboard number stay unchanged.

Seed:   4242 (deterministic, reproducible)
Output: 8 CSV files in data/raw/ (prefix sap_)
Run:    python src/generate_procurement.py
"""

import os
import sys
from datetime import date, timedelta

import numpy as np
import pandas as pd

sys.path.insert(0, os.path.dirname(__file__))
import config_procurement as pcfg

RNG = np.random.default_rng(pcfg.RANDOM_SEED)
MAT = {m["matnr"]: m for m in pcfg.MATERIALS}


# ═══════════════════════════════════════════════════════════════
#  HELPERS
# ═══════════════════════════════════════════════════════════════

def _next_business_day(d):
    """Goods receipts are posted on weekdays only."""
    while d.weekday() >= 5:
        d += timedelta(days=1)
    return d


def _add_business_days(d, n):
    while n > 0:
        d += timedelta(days=1)
        if d.weekday() < 5:
            n -= 1
    return d


def _round_qty(q):
    """Order quantities in practical pack multiples."""
    step = 1000 if q >= 20000 else 100 if q >= 2000 else 50
    return int(max(step, round(q / step) * step))


def _info_price(vendor, matnr, on_date):
    """Contract price valid on a date (before or after the annual revision)."""
    base = MAT[matnr]["base_price"] * vendor["price_index"]
    if on_date >= pcfg.PRICE_REVISION_DATE:
        base *= 1 + pcfg.PRICE_REVISION_BY_COUNTRY[vendor["land1"]]
    return round(base, 4)


def _reject_rate(vendor, on_date):
    rate = vendor["reject_rate"]
    drift_from = vendor.get("quality_drift_from")
    if drift_from and on_date >= drift_from:
        rate *= vendor["quality_drift_factor"]
    return rate


# ═══════════════════════════════════════════════════════════════
#  MASTER DATA
# ═══════════════════════════════════════════════════════════════

def generate_lfa1():
    rows = []
    for v in pcfg.VENDORS:
        rows.append({
            "lifnr": v["lifnr"],
            "name1": v["name1"],
            "land1": v["land1"],
            "ort01": v["ort01"],
            "ktokk": v["ktokk"],
            "sperr": "",                       # posting block (none)
            "erdat": date(2022, 6, 1),         # created before the data window
            "zz_legacy_supplier_id": v["legacy_supplier_id"],  # custom field → dim_supplier
        })
    df = pd.DataFrame(rows)
    df["zz_legacy_supplier_id"] = df["zz_legacy_supplier_id"].astype("Int64")
    return df


def generate_mara():
    return pd.DataFrame([{
        "matnr": m["matnr"],
        "maktx": m["maktx"],
        "mtart": "ROH",          # raw material
        "matkl": m["matkl"],
        "meins": "ST",           # piece
    } for m in pcfg.MATERIALS])


def generate_eine():
    rows, infnr = [], 5300000000
    for v in pcfg.VENDORS:
        for matnr in v["materials"]:
            infnr += 1
            periods = [
                (pcfg.START_DATE.replace(year=2022), pcfg.PRICE_REVISION_DATE - timedelta(days=1)),
                (pcfg.PRICE_REVISION_DATE, date(9999, 12, 31)),
            ]
            for datab, datbi in periods:
                rows.append({
                    "infnr": str(infnr),
                    "lifnr": v["lifnr"],
                    "matnr": matnr,
                    "ekorg": pcfg.PURCH_ORG,
                    "werks": pcfg.PLANT,
                    "netpr": _info_price(v, matnr, datab),
                    "peinh": 1,
                    "waers": pcfg.CURRENCY,
                    "aplfz": v["aplfz"],
                    "datab": datab,
                    "datbi": datbi,
                })
    return pd.DataFrame(rows)


# ═══════════════════════════════════════════════════════════════
#  TRANSACTIONS
# ═══════════════════════════════════════════════════════════════

def generate_transactions(eine_df):
    ekko, ekpo, eket, mseg, qals = [], [], [], [], []
    ebeln_n, mblnr_n, prueflos_n = 4500000000, 5000000000, 890000000000

    infnr_lookup = (eine_df.drop_duplicates(["lifnr", "matnr"])
                    .set_index(["lifnr", "matnr"])["infnr"].to_dict())

    def post_receipt(v, ebeln, ebelp, matnr, qty, price, arrival):
        """Post a 101 receipt, its inspection lot and any 122 return.
        Returns the accepted quantity (0 if the whole lot is rejected),
        the rejected quantity and whether the lot was fully rejected."""
        nonlocal mblnr_n, prueflos_n
        budat = _next_business_day(arrival)
        if budat > pcfg.END_DATE:
            return None
        mblnr_n += 1
        mblnr = str(mblnr_n)
        mseg.append({
            "mblnr": mblnr, "mjahr": budat.year, "zeile": 1, "bwart": "101",
            "shkzg": "S", "matnr": matnr, "werks": pcfg.PLANT, "lifnr": v["lifnr"],
            "ebeln": ebeln, "ebelp": ebelp, "menge": qty, "meins": "ST",
            "dmbtr": round(qty * price, 2), "waers": pcfg.CURRENCY,
            "budat": budat, "lfbnr": "", "lfpos": None,
        })

        # Goods receipt inspection
        rate = _reject_rate(v, budat)
        # About half the rejected quantity comes from whole lots failing,
        # half from defects found in otherwise accepted lots
        lot_rejected = RNG.random() < rate * 0.5
        if lot_rejected:
            rejected = qty
        else:
            share = RNG.gamma(shape=2.0, scale=rate / 4.0)
            rejected = int(round(qty * min(share, 0.08)))
        accepted = qty - rejected
        vdatum = _add_business_days(budat, int(RNG.integers(1, 4)))
        prueflos_n += 1
        qals.append({
            "prueflos": str(prueflos_n), "art": "01", "matnr": matnr,
            "werks": pcfg.PLANT, "lifnr": v["lifnr"], "ebeln": ebeln, "ebelp": ebelp,
            "mblnr": mblnr, "mjahr": budat.year, "zeile": 1,
            "losmenge": qty, "lmenge01": accepted, "lmenge07": rejected,
            "enstehdat": budat,
            "vdatum": vdatum if vdatum <= pcfg.END_DATE else None,
            "vcode": ("R" if lot_rejected else "A") if vdatum <= pcfg.END_DATE else "",
        })

        # Return to vendor for rejected quantity
        if rejected > 0 and vdatum <= pcfg.END_DATE:
            mblnr_n += 1
            mseg.append({
                "mblnr": str(mblnr_n), "mjahr": vdatum.year, "zeile": 1, "bwart": "122",
                "shkzg": "H", "matnr": matnr, "werks": pcfg.PLANT, "lifnr": v["lifnr"],
                "ebeln": ebeln, "ebelp": ebelp, "menge": rejected, "meins": "ST",
                "dmbtr": round(rejected * price, 2), "waers": pcfg.CURRENCY,
                "budat": vdatum, "lfbnr": mblnr, "lfpos": 1,
            })
        return accepted, rejected, lot_rejected, vdatum

    month = pcfg.START_DATE.replace(day=1)
    while month <= pcfg.END_DATE:
        month_days = pd.bdate_range(month, (month + pd.offsets.MonthEnd(0)).date())
        for v in pcfg.VENDORS:
            n_pos = int(RNG.integers(pcfg.POS_PER_VENDOR_PER_MONTH[0],
                                     pcfg.POS_PER_VENDOR_PER_MONTH[1] + 1))
            for _ in range(n_pos):
                bedat = month_days[int(RNG.integers(0, len(month_days)))].date()
                ebeln_n += 1
                ebeln = str(ebeln_n)
                n_items = min(int(RNG.integers(pcfg.ITEMS_PER_PO[0], pcfg.ITEMS_PER_PO[1] + 1)),
                              len(v["materials"]))
                mats = list(RNG.choice(v["materials"], size=n_items, replace=False))

                ekko.append({
                    "ebeln": ebeln, "bukrs": pcfg.COMPANY_CODE, "bsart": "NB",
                    "lifnr": v["lifnr"], "ekorg": pcfg.PURCH_ORG,
                    "ekgrp": pcfg.PURCH_GROUP[MAT[mats[0]]["matkl"]],
                    "waers": pcfg.CURRENCY, "bedat": bedat, "aedat": bedat,
                })

                for i, matnr in enumerate(mats, start=1):
                    ebelp = i * 10
                    lo, hi = MAT[matnr]["qty"]
                    menge = _round_qty(RNG.uniform(lo, hi))

                    # PO price: contract price, sometimes deviating (expedite,
                    # spot buy, freight surcharge; occasionally a discount)
                    info = _info_price(v, matnr, bedat)
                    netpr = info
                    if RNG.random() < v["ppv_events"]:
                        dev = RNG.uniform(*v["ppv_range"])
                        if RNG.random() < 0.2:
                            dev = -dev / 2
                        netpr = round(info * (1 + dev), 4)

                    # Schedule lines
                    eindt1 = _next_business_day(bedat + timedelta(days=v["aplfz"]))
                    if RNG.random() < pcfg.SPLIT_SCHEDULE_PROB:
                        q1 = _round_qty(menge * RNG.uniform(0.5, 0.7))
                        q1 = min(q1, menge - 50)
                        gap = int(RNG.integers(pcfg.SPLIT_GAP_DAYS[0], pcfg.SPLIT_GAP_DAYS[1] + 1))
                        lines = [(1, eindt1, q1),
                                 (2, _next_business_day(eindt1 + timedelta(days=gap)), menge - q1)]
                    else:
                        lines = [(1, eindt1, menge)]

                    item_net_received = 0
                    all_lines_closed = True
                    for etenr, eindt, qty in lines:
                        # Arrival relative to the promised date
                        if RNG.random() < v["on_time_prob"]:
                            offset = int(np.clip(round(RNG.normal(-0.5, v["lt_noise_sd"])), -6, 0))
                        else:
                            offset = int(min(40, max(1, round(RNG.exponential(v["late_mean_days"])))))
                        arrival = eindt + timedelta(days=offset)

                        # Short first delivery, remainder follows
                        if RNG.random() < v["partial_prob"]:
                            first = int(round(qty * RNG.uniform(0.6, 0.95)))
                            receipts = [(first, arrival),
                                        (qty - first, arrival + timedelta(days=int(RNG.integers(5, 16))))]
                        else:
                            receipts = [(qty, arrival)]

                        line_net = 0
                        for r_qty, r_date in receipts:
                            res = post_receipt(v, ebeln, ebelp, matnr, r_qty, netpr, r_date)
                            if res is None:
                                all_lines_closed = False
                                continue
                            accepted, rejected, lot_rejected, vdatum = res
                            line_net += r_qty - (rejected if vdatum <= pcfg.END_DATE else 0)
                            # Vendor replaces a fully rejected lot
                            if lot_rejected:
                                repl_date = vdatum + timedelta(days=int(RNG.integers(10, 21)))
                                res2 = post_receipt(v, ebeln, ebelp, matnr, r_qty, netpr, repl_date)
                                if res2 is None:
                                    all_lines_closed = False
                                else:
                                    line_net += r_qty - res2[1]

                        item_net_received += line_net
                        eket.append({"ebeln": ebeln, "ebelp": ebelp, "etenr": etenr,
                                     "eindt": eindt, "menge": qty, "wemng": line_net})

                    ekpo.append({
                        "ebeln": ebeln, "ebelp": ebelp, "matnr": matnr,
                        "txz01": MAT[matnr]["maktx"], "matkl": MAT[matnr]["matkl"],
                        "werks": pcfg.PLANT, "menge": menge, "meins": "ST",
                        "netpr": netpr, "peinh": 1, "netwr": round(menge * netpr, 2),
                        "infnr": infnr_lookup[(v["lifnr"], matnr)],
                        "loekz": "", "elikz": "X" if all_lines_closed else "",
                    })

        month = (month + pd.offsets.MonthBegin(1)).date()

    return (pd.DataFrame(ekko), pd.DataFrame(ekpo), pd.DataFrame(eket),
            pd.DataFrame(mseg).astype({"lfpos": "Int64"}), pd.DataFrame(qals))


# ═══════════════════════════════════════════════════════════════
#  MAIN
# ═══════════════════════════════════════════════════════════════

def main():
    print("=" * 60)
    print("  LumenOps 360 — Procurement Generator (SAP-style, simulated)")
    print(f"  Seed: {pcfg.RANDOM_SEED}   Range: {pcfg.START_DATE} → {pcfg.END_DATE}")
    print("=" * 60)

    project_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    out_dir = os.path.join(project_root, pcfg.OUTPUT_DIR)
    os.makedirs(out_dir, exist_ok=True)

    lfa1 = generate_lfa1()
    mara = generate_mara()
    eine = generate_eine()
    ekko, ekpo, eket, mseg, qals = generate_transactions(eine)

    tables = {"sap_lfa1": lfa1, "sap_mara": mara, "sap_eine": eine,
              "sap_ekko": ekko, "sap_ekpo": ekpo, "sap_eket": eket,
              "sap_mseg": mseg, "sap_qals": qals}
    for name, df in tables.items():
        path = os.path.join(out_dir, f"{name}.csv")
        df.to_csv(path, index=False)
        print(f"  {name:<10} {len(df):>6,} rows → {path}")

    # Integrity checks
    print("\n▸ Integrity checks...")
    checks = {
        "EKPO items without header": (~ekpo.ebeln.isin(ekko.ebeln)).sum(),
        "EKET lines without item": (~eket.set_index(["ebeln", "ebelp"]).index
                                    .isin(ekpo.set_index(["ebeln", "ebelp"]).index)).sum(),
        "MSEG docs without PO item": (~mseg.set_index(["ebeln", "ebelp"]).index
                                      .isin(ekpo.set_index(["ebeln", "ebelp"]).index)).sum(),
        "QALS lots without 101 doc": (~qals.mblnr.isin(mseg.loc[mseg.bwart == "101", "mblnr"])).sum(),
        "Schedule qty ≠ item qty": (eket.groupby(["ebeln", "ebelp"]).menge.sum()
                                    .sub(ekpo.set_index(["ebeln", "ebelp"]).menge).ne(0)).sum(),
        "Receipts after END_DATE": (pd.to_datetime(mseg.budat) > pd.Timestamp(pcfg.END_DATE)).sum(),
    }
    for label, n in checks.items():
        print(f"  {label:<28} {n}  {'✓' if n == 0 else '❌'}")
    if any(n for n in checks.values()):
        sys.exit(1)
    print("\n  ✅ Procurement data ready. Next: python src/load_to_duckdb.py")


if __name__ == "__main__":
    main()
