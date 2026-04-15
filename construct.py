import numpy as np
import pandas as pd

from read_data import load_panel_sources


def _safe_log(series: pd.Series) -> pd.Series:
    return np.log(series.where(series > 0))


def _citycode_to_4(series: pd.Series) -> pd.Series:
    code = series.astype("string").str.strip()
    code = code.str.replace(r"\D", "", regex=True)
    code = code.where(code.str.len() >= 4)
    return code.str.slice(0, 4).str.zfill(4)


def build_city_treatment(panel: pd.DataFrame, scenic_5a: pd.DataFrame) -> pd.DataFrame:
    events = scenic_5a.copy()
    events = events[events["ScenicSpotGrade"] == "5A"]
    events["CityCode"] = _citycode_to_4(events["CityCode"])
    events["GradeYear"] = pd.to_numeric(events["GradeYear"], errors="coerce")
    events = events.dropna(subset=["CityCode", "GradeYear"])
    events["GradeYear"] = events["GradeYear"].astype(int)

    city_event_years = (
        events.groupby("CityCode")["GradeYear"]
        .apply(lambda x: np.sort(x.to_numpy(dtype=int)))
        .to_dict()
    )

    panel = panel.copy()
    panel["year"] = panel["Accper"].dt.year.astype("Int64")
    panel["Tourism5A_count"] = 0

    for city_code, years in city_event_years.items():
        mask = panel["CITYCODE"] == city_code
        if not mask.any():
            continue
        panel.loc[mask, "Tourism5A_count"] = np.searchsorted(
            years,
            panel.loc[mask, "year"].to_numpy(dtype=int),
            side="right",
        )

    panel["Tourism5A_dummy"] = (panel["Tourism5A_count"] > 0).astype(float)
    panel["IsCapital"] = (
        panel["CITYCODE"]
        .replace({pd.NA: None})
        .map(lambda x: 1 if x and x.endswith("01") else 0)
    )

    first_5a_year_map = {
        city_code: int(years.min()) for city_code, years in city_event_years.items()
    }
    panel["first_5a_year"] = panel["CITYCODE"].map(first_5a_year_map)

    return panel


def build_attention_quarterly(guba_monthly: pd.DataFrame) -> pd.DataFrame:
    if guba_monthly.empty:
        return pd.DataFrame(columns=["Stkcd", "Accper", "Attention"])

    guba = guba_monthly.copy()
    guba["Stkcd"] = guba["Scode"].astype(str).str.zfill(6)
    guba["Month"] = pd.to_datetime(guba["Month"], errors="coerce")
    guba = guba.dropna(subset=["Stkcd", "Month"])

    for col in ["Tpostnum_mean", "Readnum_mean", "Commentnum_mean"]:
        guba[col] = pd.to_numeric(guba[col], errors="coerce")

    guba["Accper"] = guba["Month"].dt.to_period("Q").dt.to_timestamp("Q")

    attn_q = (
        guba.groupby(["Stkcd", "Accper"], as_index=False)
        .agg(
            {
                "Tpostnum_mean": "mean",
                "Readnum_mean": "mean",
                "Commentnum_mean": "mean",
            }
        )
        .rename(
            columns={
                "Tpostnum_mean": "Tpostnum_qmean",
                "Readnum_mean": "Readnum_qmean",
                "Commentnum_mean": "Commentnum_qmean",
            }
        )
    )
    attn_q["Attention"] = np.log1p(attn_q["Tpostnum_qmean"].clip(lower=0))
    return attn_q


def build_iv_by_city(school: pd.DataFrame, city_name_map: pd.DataFrame) -> pd.DataFrame:
    if school.empty:
        return pd.DataFrame(columns=["CITYCODE", "IV_school"])

    iv = school.copy()
    iv["Province"] = iv["Province"].astype(str).str.strip()
    iv["City"] = iv["City"].astype(str).str.strip()
    iv["Citacade"] = pd.to_numeric(iv["Citacade"], errors="coerce")
    iv = iv.dropna(subset=["Province", "City", "Citacade"])

    merged = iv.merge(
        city_name_map,
        left_on=["Province", "City"],
        right_on=["PROVINCE", "CITY"],
        how="left",
    )
    merged = merged.dropna(subset=["CITYCODE"])

    out = merged.groupby("CITYCODE", as_index=False)["Citacade"].max()
    out["CITYCODE"] = _citycode_to_4(out["CITYCODE"])
    out = out.dropna(subset=["CITYCODE"])
    out["IV_school"] = np.log1p(out["Citacade"] + 1)

    return out[["CITYCODE", "IV_school"]]


def build_panel_data() -> pd.DataFrame:
    sources = load_panel_sources(typrep="A", quarter_only=True)
    value = sources["value"]
    control = sources["control"]
    scenic = sources["scenic"]
    school = sources["school"]
    guba = sources["guba"]
    company_city = sources["company_city"]
    city_name_map = sources["city_name_map"]
    gdp_city = sources["gdp_city"]
    rdls_city = sources["rdls_city"]

    value = value.rename(
        columns={
            "F100101B": "PE",
            "F100201B": "PS",
            "F100301B": "PCF",
            "F100401A": "PB",
            "F101001A": "BMR",
            "F100901A": "TobinQ",
            "F100801A": "MarketValue",
        }
    )
    value["Stkcd"] = value["Stkcd"].astype(str).str.zfill(6)
    value["Accper"] = pd.to_datetime(value["Accper"], errors="coerce")
    value = value[value["Source"] == 0].copy()

    control = control.rename(
        columns={
            "FS_Combas.Stkcd": "Stkcd",
            "FS_Combas.Accper": "Accper",
            "FS_Combas.A003000000": "Equity",
            "FS_Combas.A004000000": "Assets",
            "HLD_Shrpro.S0101": "Shareholders",
            "HLD_CR.Shrcr4": "Top10Share",
            "FS_Comins.B001100000": "Revenue",
            "FI_T3.F031501A": "CurrentLiabRatio",
            "FI_T7.F070101B": "FinancialLeverage",
        }
    )
    control["Stkcd"] = control["Stkcd"].astype(str).str.zfill(6)
    control["Accper"] = pd.to_datetime(control["Accper"], errors="coerce")

    panel = value.merge(control, on=["Stkcd", "Accper"], how="left")
    panel = panel.merge(company_city[["Stkcd", "CITYCODE"]], on="Stkcd", how="left")
    panel["CITYCODE"] = _citycode_to_4(panel["CITYCODE"])

    panel = build_city_treatment(panel, scenic)

    attention_q = build_attention_quarterly(guba)
    panel = panel.merge(attention_q, on=["Stkcd", "Accper"], how="left")

    iv_city = build_iv_by_city(school, city_name_map)
    panel = panel.merge(iv_city, on="CITYCODE", how="left")

    if not gdp_city.empty:
        panel = panel.merge(gdp_city, on=["CITYCODE", "year"], how="left")

    if not rdls_city.empty:
        panel = panel.merge(rdls_city, on="CITYCODE", how="left")

    numeric_cols = [
        "TobinQ",
        "PE",
        "PS",
        "PCF",
        "PB",
        "BMR",
        "MarketValue",
        "Equity",
        "Assets",
        "Shareholders",
        "Top10Share",
        "Revenue",
        "CurrentLiabRatio",
        "FinancialLeverage",
        "Tourism5A_count",
        "Tourism5A_dummy",
        "Attention",
        "IV_school",
        "IV_Rdls",
    ]
    for col in numeric_cols:
        if col in panel.columns:
            panel[col] = pd.to_numeric(panel[col], errors="coerce")

    panel["log_assets"] = _safe_log(panel["Assets"])
    panel["log_revenue"] = _safe_log(panel["Revenue"])
    panel["log_shareholders"] = _safe_log(panel["Shareholders"])
    panel = panel.dropna(subset=["Accper"]).copy()
    return panel
