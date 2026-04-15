from __future__ import annotations

import argparse
from pathlib import Path

import numpy as np
import pandas as pd
from linearmodels.panel import PanelOLS
from scipy.stats import norm

from read_data import read_5a, read_control, read_guba, read_school, read_value


DATA_DIR = Path("data")
COMPANY_PATH = DATA_DIR / "STK_LISTEDCOINFOANL.csv"
GDP_PATH = DATA_DIR / "CRE_Gdpct.csv"
RDLS_PATH = DATA_DIR / "Rdls.xlsx"

DEP_VAR = "BMR"


def _safe_log(series: pd.Series) -> pd.Series:
    return np.log(series.where(series > 0))


def _citycode_to_4(series: pd.Series) -> pd.Series:
    code = series.astype("string").str.strip()
    code = code.str.replace(r"\D", "", regex=True)
    code = code.where(code.str.len() >= 4)
    return code.str.slice(0, 4).str.zfill(4)


def _print_coef_table(title: str, result: PanelOLS, focus: list[str]) -> None:
    rows: list[dict[str, float | str]] = []
    for var in focus:
        if var not in result.params.index:
            continue
        rows.append(
            {
                "variable": var,
                "coef": float(result.params[var]),
                "std_err": float(result.std_errors[var]),
                "p_value": float(result.pvalues[var]),
            }
        )

    print(f"\n=== {title} ===")
    if rows:
        print(pd.DataFrame(rows).to_string(index=False))
    else:
        print("no focus coefficients available")
    print(
        f"nobs={int(result.nobs)}, "
        f"r2_within={float(result.rsquared_within):.4f}, "
        f"r2_overall={float(result.rsquared_overall):.4f}"
    )


def read_company_city_map() -> tuple[pd.DataFrame, pd.DataFrame]:
    usecols = ["Symbol", "EndDate", "CITYCODE", "CITY", "PROVINCE"]
    raw = pd.read_csv(
        COMPANY_PATH,
        usecols=usecols,
        dtype={
            "Symbol": "string",
            "CITYCODE": "string",
            "CITY": "string",
            "PROVINCE": "string",
        },
        engine="python",
        on_bad_lines="skip",
    )

    raw["EndDate"] = pd.to_datetime(raw["EndDate"], errors="coerce")
    raw["Symbol"] = raw["Symbol"].str.strip()
    raw["CITYCODE"] = raw["CITYCODE"].str.strip()
    raw["CITY"] = raw["CITY"].str.strip()
    raw["PROVINCE"] = raw["PROVINCE"].str.strip()
    raw["CITYCODE4"] = _citycode_to_4(raw["CITYCODE"])

    clean = raw[
        raw["EndDate"].notna()
        & raw["Symbol"].str.fullmatch(r"\d{6}", na=False)
        & raw["CITYCODE4"].notna()
    ].copy()
    clean["Stkcd"] = clean["Symbol"].str.zfill(6)
    clean["CITYCODE"] = clean["CITYCODE4"]

    latest_city_by_firm = (
        clean.sort_values("EndDate")
        .drop_duplicates(subset=["Stkcd"], keep="last")
        .loc[:, ["Stkcd", "CITYCODE", "CITY", "PROVINCE"]]
    )

    city_name_map = (
        clean.dropna(subset=["PROVINCE", "CITY", "CITYCODE"])
        .groupby(["PROVINCE", "CITY", "CITYCODE"], as_index=False)
        .size()
        .sort_values("size", ascending=False)
        .drop_duplicates(subset=["PROVINCE", "CITY"], keep="first")
        .loc[:, ["PROVINCE", "CITY", "CITYCODE"]]
    )

    return latest_city_by_firm, city_name_map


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
    merged = merged.dropna(subset=["CITYCODE"])  # only keep city rows that map to codes

    out = merged.groupby("CITYCODE", as_index=False)["Citacade"].max()
    out["CITYCODE"] = _citycode_to_4(out["CITYCODE"])
    out = out.dropna(subset=["CITYCODE"])
    out["IV_school"] = np.log1p(out["Citacade"] + 1)

    print(out)
    return out[["CITYCODE", "IV_school"]]


def build_gdp_city(gdp_path: Path) -> pd.DataFrame:
    gdp = pd.read_csv(gdp_path, engine="python", on_bad_lines="skip")
    gdp["Sgnyea"] = pd.to_numeric(gdp["Sgnyea"], errors="coerce")
    gdp["CITYCODE"] = _citycode_to_4(gdp["Ctnm_id"])

    gdp["Gdpct01"] = pd.to_numeric(gdp["Gdpct01"], errors="coerce")
    gdp["GDP_PerCapita"] = pd.to_numeric(gdp["GDP_PerCapita"], errors="coerce")

    gdp = gdp.dropna(subset=["Sgnyea", "CITYCODE", "Gdpct01", "GDP_PerCapita"])
    gdp = gdp[(gdp["Gdpct01"] > 0) & (gdp["GDP_PerCapita"] > 0)].copy()

    gdp["year"] = gdp["Sgnyea"].astype("Int64")
    gdp["log_city_gdp"] = np.log(gdp["Gdpct01"])
    gdp["log_city_pop"] = np.log(gdp["Gdpct01"] / gdp["GDP_PerCapita"])

    out = gdp.groupby(["CITYCODE", "year"], as_index=False)[
        ["log_city_gdp", "log_city_pop"]
    ].mean()
    return out


def build_rdls_city(rdls_path: Path) -> pd.DataFrame:
    rdls = pd.read_excel(rdls_path)
    rdls["CITYCODE"] = _citycode_to_4(rdls["Code"])
    rdls["IV_Rdls"] = pd.to_numeric(rdls["Rdls"], errors="coerce")
    rdls = rdls.dropna(subset=["CITYCODE", "IV_Rdls"])
    out = rdls.groupby("CITYCODE", as_index=False)["IV_Rdls"].mean()
    return out


def build_panel_data() -> pd.DataFrame:
    value = read_value().to_pandas()
    control = read_control(typrep="A", quarter_only=True).to_pandas()
    scenic = read_5a().to_pandas()
    school = read_school().to_pandas()
    guba = read_guba().to_pandas()

    company_city, city_name_map = read_company_city_map()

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

    if GDP_PATH.exists():
        gdp_city = build_gdp_city(GDP_PATH)
        panel = panel.merge(gdp_city, on=["CITYCODE", "year"], how="left")

    if RDLS_PATH.exists():
        rdls_city = build_rdls_city(RDLS_PATH)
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


def _fit_twfe(
    panel: pd.DataFrame,
    dep_var: str,
    exog_vars: list[str],
    cluster_col: str = "CITYCODE",
) -> tuple[PanelOLS, pd.DataFrame]:
    needed = [dep_var, *exog_vars, "Stkcd", "Accper", cluster_col]
    model_df = panel[needed].dropna().copy()
    if model_df.empty:
        raise ValueError(f"no valid rows for {dep_var} with exog {exog_vars}")

    model_df = model_df.set_index(["Stkcd", "Accper"]).sort_index()
    y = model_df[dep_var].astype(float)
    x = model_df[exog_vars].astype(float)
    clusters = pd.DataFrame(
        {"city_cluster": pd.Categorical(model_df[cluster_col]).codes.astype("int64")},
        index=model_df.index,
    )

    model = PanelOLS(
        y,
        x,
        entity_effects=True,
        time_effects=True,
        drop_absorbed=True,
        check_rank=False,
    )
    result = model.fit(cov_type="clustered", clusters=clusters)
    return result, model_df


def run_baseline(panel: pd.DataFrame, controls: list[str]) -> None:
    result_dummy, _ = _fit_twfe(panel, DEP_VAR, ["Tourism5A_dummy", *controls])
    _print_coef_table(
        "Baseline TWFE (Dummy)", result_dummy, ["Tourism5A_dummy", *controls]
    )

    result_count, _ = _fit_twfe(panel, DEP_VAR, ["Tourism5A_count", *controls])
    _print_coef_table(
        "Baseline TWFE (Count)", result_count, ["Tourism5A_count", *controls]
    )


def bootstrap_indirect_effect(
    panel: pd.DataFrame,
    controls: list[str],
    n_boot: int,
    seed: int,
) -> dict[str, float | int] | None:
    if n_boot <= 0:
        return None

    base_cols = [
        "Stkcd",
        "Accper",
        "CITYCODE",
        DEP_VAR,
        "Attention",
        "Tourism5A_dummy",
        *controls,
    ]
    base = panel[base_cols].dropna().copy()
    if base.empty:
        return None

    cities = base["CITYCODE"].dropna().unique()
    if len(cities) < 10:
        return None

    rng = np.random.default_rng(seed)
    effects: list[float] = []

    for b in range(n_boot):
        sampled_cities = rng.choice(cities, size=len(cities), replace=True)
        chunks: list[pd.DataFrame] = []

        for j, city in enumerate(sampled_cities):
            city_df = base[base["CITYCODE"] == city].copy()
            if city_df.empty:
                continue
            city_df["Stkcd"] = city_df["Stkcd"].astype(str) + f"__boot{b}_{j}"
            chunks.append(city_df)

        if not chunks:
            continue

        boot_df = pd.concat(chunks, ignore_index=True)
        try:
            med_a, _ = _fit_twfe(boot_df, "Attention", ["Tourism5A_dummy", *controls])
            med_b, _ = _fit_twfe(
                boot_df,
                DEP_VAR,
                ["Tourism5A_dummy", "Attention", *controls],
            )
            a = float(med_a.params.get("Tourism5A_dummy", np.nan))
            b_coef = float(med_b.params.get("Attention", np.nan))
            if np.isfinite(a) and np.isfinite(b_coef):
                effects.append(a * b_coef)
        except Exception:
            continue

        if (b + 1) % 20 == 0:
            print(f"[bootstrap] completed {b + 1}/{n_boot}")

    if not effects:
        return None

    arr = np.asarray(effects, dtype=float)
    return {
        "mean": float(arr.mean()),
        "std": float(arr.std(ddof=1)),
        "ci_low": float(np.percentile(arr, 2.5)),
        "ci_high": float(np.percentile(arr, 97.5)),
        "n_valid": int(arr.size),
    }


def run_mediation(
    panel: pd.DataFrame,
    controls: list[str],
    bootstrap_iter: int,
    seed: int,
) -> None:
    step1, _ = _fit_twfe(panel, DEP_VAR, ["Tourism5A_dummy", *controls])
    _print_coef_table("Mediation Step1: Value on 5A", step1, ["Tourism5A_dummy"])

    med_sample = panel.dropna(subset=["Attention"]).copy()
    step2, _ = _fit_twfe(med_sample, "Attention", ["Tourism5A_dummy", *controls])
    _print_coef_table("Mediation Step2: Attention on 5A", step2, ["Tourism5A_dummy"])

    step3, _ = _fit_twfe(
        med_sample,
        DEP_VAR,
        ["Tourism5A_dummy", "Attention", *controls],
    )
    _print_coef_table(
        "Mediation Step3: Value on 5A + Attention",
        step3,
        ["Tourism5A_dummy", "Attention"],
    )

    if (
        "Tourism5A_dummy" in step2.params.index
        and "Attention" in step3.params.index
        and "Tourism5A_dummy" in step2.std_errors.index
        and "Attention" in step3.std_errors.index
    ):
        a = float(step2.params["Tourism5A_dummy"])
        b_coef = float(step3.params["Attention"])
        sa = float(step2.std_errors["Tourism5A_dummy"])
        sb = float(step3.std_errors["Attention"])

        indirect = a * b_coef
        sobel_se = float(np.sqrt((b_coef**2) * (sa**2) + (a**2) * (sb**2)))
        if sobel_se > 0:
            z_stat = indirect / sobel_se
            p_val = 2 * norm.sf(abs(z_stat))
            print("\n=== Sobel Test ===")
            print(
                f"indirect_effect={indirect:.6f}, "
                f"sobel_se={sobel_se:.6f}, z={z_stat:.4f}, p={p_val:.6f}"
            )

    boot = bootstrap_indirect_effect(
        med_sample,
        controls=controls,
        n_boot=bootstrap_iter,
        seed=seed,
    )
    if boot is None:
        print("\n=== Bootstrap Mediation ===")
        if bootstrap_iter <= 0:
            print("skipped (set --bootstrap-iter > 0 to run)")
        else:
            print("failed or insufficient data for bootstrap")
    else:
        print("\n=== Bootstrap Mediation ===")
        print(
            f"n_valid={boot['n_valid']}, mean={boot['mean']:.6f}, std={boot['std']:.6f}, "
            f"95%CI=[{boot['ci_low']:.6f}, {boot['ci_high']:.6f}]"
        )


def run_iv(panel: pd.DataFrame, controls: list[str]) -> None:
    needed = [
        "Stkcd",
        "Accper",
        "CITYCODE",
        "year",
        DEP_VAR,
        "Tourism5A_dummy",
        "IV_school",
        *controls,
    ]
    if "IV_Rdls" in panel.columns:
        needed.append("IV_Rdls")
    
    work = panel[needed].dropna().copy()
    if work.empty:
        print("\n=== IV (FE-2SLS) ===")
        print("skipped: no valid rows after dropping missing IV variables")
        return

    work["post_2007"] = (work["year"] >= 2007).astype(float)
    work["IV_school_post"] = work["IV_school"] * work["post_2007"]
    iv_vars = ["IV_school_post"]

    if "IV_Rdls" in work.columns:
        work["IV_Rdls_post"] = work["IV_Rdls"] * work["post_2007"]
        if not np.isclose(work["IV_Rdls_post"].std(ddof=0), 0.0):
            iv_vars.append("IV_Rdls_post")

    if not iv_vars:
        print("\n=== IV (FE-2SLS) ===")
        print("skipped: no valid IVs have variation")
        return

    stage1, stage1_df = _fit_twfe(
        work,
        "Tourism5A_dummy",
        [*iv_vars, *controls],
    )
    if not any(iv in stage1.params.index for iv in iv_vars):
        print("\n=== IV (FE-2SLS) ===")
        print("skipped: IVs absorbed by fixed effects")
        return

    work_idx = work.set_index(["Stkcd", "Accper"]).sort_index()
    stage2_df = stage1_df.join(work_idx[[DEP_VAR]], how="inner")
    stage2_df["Tourism5A_hat"] = np.asarray(stage1.fitted_values).reshape(-1)

    clusters = pd.DataFrame(
        {"city_cluster": pd.Categorical(stage2_df["CITYCODE"]).codes.astype("int64")},
        index=stage2_df.index,
    )
    stage2_model = PanelOLS(
        stage2_df[DEP_VAR].astype(float),
        stage2_df[["Tourism5A_hat", *controls]].astype(float),
        entity_effects=True,
        time_effects=True,
        drop_absorbed=True,
        check_rank=False,
    )
    stage2 = stage2_model.fit(cov_type="clustered", clusters=clusters)

    _print_coef_table("IV First Stage", stage1, iv_vars)
    _print_coef_table("IV Second Stage (FE-2SLS)", stage2, ["Tourism5A_hat"])

    # Calculate approximate F-statistic for the IVs
    f_stat_sum = 0.0
    for iv in iv_vars:
        if iv in stage1.params.index and iv in stage1.std_errors.index:
            t = float(stage1.params[iv] / stage1.std_errors[iv])
            f_stat_sum += t * t
    print(f"first-stage weak-IV F approx (sum of t^2) = {f_stat_sum:.4f}")


def run_did(panel: pd.DataFrame, controls: list[str]) -> None:
    did_df = panel.copy()
    year_min = int(did_df["year"].min())
    year_max = int(did_df["year"].max())

    switch_city = did_df["first_5a_year"].between(year_min, year_max, inclusive="both")
    did_df["treated_city"] = switch_city.astype(float)
    did_df["post"] = np.where(
        switch_city,
        (did_df["year"] >= did_df["first_5a_year"]).astype(float),
        0.0,
    )
    did_df["DID"] = did_df["treated_city"] * did_df["post"]

    result_did, _ = _fit_twfe(did_df, DEP_VAR, ["DID", *controls])
    _print_coef_table("Time-varying DID", result_did, ["DID"])


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Run 5A tourism empirical regressions."
    )
    parser.add_argument(
        "--sample-frac",
        type=float,
        default=1.0,
        help="Optional random sample fraction for faster smoke runs (0,1].",
    )
    parser.add_argument(
        "--bootstrap-iter",
        type=int,
        default=0,
        help="Bootstrap iterations for mediation indirect effect (0 means skip).",
    )
    parser.add_argument("--seed", type=int, default=42, help="Random seed.")
    return parser.parse_args()


def run_regress(panel: pd.DataFrame, args: argparse.Namespace):
    controls = [
        "log_assets",
        "log_revenue",
        "log_shareholders",
        "Top10Share",
        "CurrentLiabRatio",
        "FinancialLeverage",
        "log_city_gdp",
        "log_city_pop",
    ]

    run_baseline(panel, controls)
    run_mediation(
        panel,
        controls=controls,
        bootstrap_iter=args.bootstrap_iter,
        seed=args.seed,
    )
    run_iv(panel, controls)
    run_did(panel, controls)


def main() -> None:
    args = parse_args()

    print("building panel...")
    panel = build_panel_data()
    panel = panel.dropna(subset=["Stkcd", "Accper", "CITYCODE"]).copy()

    if not (0 < args.sample_frac <= 1):
        raise ValueError("--sample-frac must be in (0, 1]")

    if args.sample_frac < 1:
        panel = panel.sample(frac=args.sample_frac, random_state=args.seed)
        print(f"using sampled panel with frac={args.sample_frac}")

    print(
        f"panel shape={panel.shape}, firms={panel['Stkcd'].nunique()}, "
        f"cities={panel['CITYCODE'].nunique()}, quarters={panel['Accper'].nunique()}"
    )

    run_regress(panel, args)

    panel_0 = panel[panel["IsCapital"] == 0].copy()
    run_regress(panel_0, args)

    panel_1 = panel[panel["IsCapital"] == 1].copy()
    run_regress(panel_1, args)


if __name__ == "__main__":
    main()
