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


def _normalize_place_text(series: pd.Series) -> pd.Series:
    return (
        series.astype("string")
        .fillna("")
        .str.strip()
        .str.replace(r"\s+", "", regex=True)
    )


def _build_shortname_city_dummy(
    short_name: pd.Series,
    city_name: pd.Series,
) -> pd.Series:
    short_clean = _normalize_place_text(short_name)
    city_clean = _normalize_place_text(city_name)
    city_core = city_clean.str.replace(
        r"(特别行政区|自治州|自治县|地区|盟|市|县|区)$",
        "",
        regex=True,
    )

    contains_city = [
        float(bool(city) and ((city in short) or (bool(core) and core in short)))
        for short, city, core in zip(
            short_clean.to_numpy(dtype=str),
            city_clean.to_numpy(dtype=str),
            city_core.to_numpy(dtype=str),
        )
    ]
    return pd.Series(contains_city, index=short_name.index, dtype="float64")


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
    panel["isCapital"] = (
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


def build_analyst_quarterly(af: pd.DataFrame) -> pd.DataFrame:
    if af.empty:
        return pd.DataFrame(columns=["Stkcd", "Accper", "AnalystAttention"])

    df = af.copy()
    df["Stkcd"] = df["Stkcd"].astype(str).str.zfill(6)
    df["Rptdt"] = pd.to_datetime(df["Rptdt"], errors="coerce")
    df = df.dropna(subset=["Stkcd", "Rptdt", "ReportID"])

    df["Accper"] = df["Rptdt"].dt.to_period("Q").dt.to_timestamp("Q")
    
    # proxy for institutional investor attention: log(1 + report counts)
    cnt = df.groupby(["Stkcd", "Accper"], as_index=False)["ReportID"].nunique()
    cnt["AnalystAttention"] = np.log1p(cnt["ReportID"])
    return cnt[["Stkcd", "Accper", "AnalystAttention"]]


def build_market_quarterly(
    monthly_returns: pd.DataFrame,
    monthly_turnover: pd.DataFrame,
) -> pd.DataFrame:
    out = pd.DataFrame(columns=["Stkcd", "Accper", "Return", "Turnover"])

    ret = monthly_returns.copy()
    ret["Stkcd"] = ret["Stkcd"].astype(str).str.zfill(6)
    ret["Trdmnt"] = pd.to_datetime(ret["Trdmnt"], errors="coerce")
    ret["Mretnd"] = pd.to_numeric(ret["Mretnd"], errors="coerce")
    ret = ret.dropna(subset=["Stkcd", "Trdmnt"])
    ret["Accper"] = ret["Trdmnt"].dt.to_period("Q").dt.to_timestamp("Q")

    ret_q = (
        ret.groupby(["Stkcd", "Accper"], as_index=False)["Mretnd"]
        .sum()
        .rename(columns={"Mretnd": "Return"})
    )
    out = ret_q

    turn = monthly_turnover.copy()
    turn["Stkcd"] = turn["Stkcd"].astype(str).str.zfill(6)
    turn["Trdmnt"] = pd.to_datetime(turn["Trdmnt"], errors="coerce")
    turn["ToverOsM"] = pd.to_numeric(turn["ToverOsM"], errors="coerce")
    turn = turn.dropna(subset=["Stkcd", "Trdmnt"])
    turn["Accper"] = turn["Trdmnt"].dt.to_period("Q").dt.to_timestamp("Q")

    turn_q = (
        turn.groupby(["Stkcd", "Accper"], as_index=False)["ToverOsM"]
        .mean()
        .rename(columns={"ToverOsM": "Turnover"})
    )
    out = out.merge(turn_q, on=["Stkcd", "Accper"], how="outer")

    return out[["Stkcd", "Accper", "Return", "Turnover"]]


def build_panel_data() -> pd.DataFrame:
    sources = load_panel_sources(typrep="A", quarter_only=True)
    value = sources["value"]
    control = sources["control"]
    returns = sources["returns"]
    turnover = sources["turnover"]
    scenic = sources["scenic"]
    guba = sources["guba"]
    af_forecast = sources["af_forecast"]
    eva = sources["eva"]
    company_city = sources["company_city"]
    gdp_city = sources["gdp_city"]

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

    market_q = build_market_quarterly(returns, turnover)
    panel = panel.merge(market_q, on=["Stkcd", "Accper"], how="left")

    panel["year"] = panel["Accper"].dt.year.astype("Int64")

    panel = panel.merge(
        company_city[["Stkcd", "CITY", "CITYCODE", "Industry"]],
        on="Stkcd",
        how="inner",
    )
    panel["isService"] = (panel["Industry"] >= "F").astype(float)

    panel = panel.merge(eva[["Stkcd", "SOE"]], on="Stkcd", how="left")

    panel["SOE"] = pd.to_numeric(panel["SOE"], errors="coerce").fillna(0.0)
    panel["CITYCODE"] = _citycode_to_4(panel["CITYCODE"])
    panel["CityInName"] = _build_shortname_city_dummy(panel["ShortName"], panel["CITY"])

    panel = build_city_treatment(panel, scenic)

    attention_q = build_attention_quarterly(guba)
    panel = panel.merge(attention_q, on=["Stkcd", "Accper"], how="left")
    
    analyst_q = build_analyst_quarterly(af_forecast)
    panel = panel.merge(analyst_q, on=["Stkcd", "Accper"], how="left")
    # Fill NA with 0 since missing typically means no analyst reports
    panel["AnalystAttention"] = panel["AnalystAttention"].fillna(0.0)

    panel = panel.merge(gdp_city, on=["CITYCODE", "year"], how="left")

    panel["log_assets"] = _safe_log(panel["Assets"])
    panel["log_revenue"] = _safe_log(panel["Revenue"])
    panel["log_shareholders"] = _safe_log(panel["Shareholders"])

    panel = panel.dropna(subset=["Accper"]).copy()

    return panel
