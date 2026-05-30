import numpy as np
import pandas as pd
from linearmodels.panel import PanelOLS
from scipy.stats import norm

from construct import build_panel_data

DEP_VAR = ["BMR", "Turnover"]
START_YEAR = 2000


def _print_coef_table(title: str, result: PanelOLS, focus: list[str]) -> None:
    rows: list[dict[str, float | str]] = []
    for var in focus:
        if var not in result.params.index:
            continue
        rows.append(
            {
                "variable": var,
                "coef": round(result.params[var], 6),
                "std_err": round(result.std_errors[var], 6),
                "p_value": round(result.pvalues[var], 6),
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


def _fit_twfe(
    panel: pd.DataFrame,
    dep_var: str,
    exog_vars: list[str],
    entity_col: str = "Stkcd",
    cluster_col: str = "CITYCODE",
    entity_effects: bool = True,
    time_effects: bool = True,
) -> tuple[PanelOLS, pd.DataFrame]:
    needed = list(
        dict.fromkeys([dep_var, *exog_vars, entity_col, "Accper", cluster_col])
    )
    model_df = panel[needed].dropna().copy()
    if model_df.empty:
        raise ValueError(f"no valid rows for {dep_var} with exog {exog_vars}")

    model_df = model_df.set_index([entity_col, "Accper"]).sort_index()
    y = model_df[dep_var].astype(float)
    x = model_df[exog_vars].astype(float)

    if cluster_col in model_df.columns:
        cluster_source = model_df[cluster_col]
    elif cluster_col in model_df.index.names:
        cluster_source = pd.Series(
            model_df.index.get_level_values(cluster_col),
            index=model_df.index,
        )
    else:
        raise KeyError(f"cluster column '{cluster_col}' not found in data")

    clusters = pd.DataFrame(
        {"city_cluster": pd.Categorical(cluster_source).codes.astype("int64")},
        index=model_df.index,
    )

    model = PanelOLS(
        y,
        x,
        entity_effects=entity_effects,
        time_effects=time_effects,
        drop_absorbed=True,
        check_rank=False,
    )
    result = model.fit(cov_type="clustered", clusters=clusters)
    return result, model_df


def run_baseline(panel: pd.DataFrame, dep_var: str, controls: list[str]) -> None:
    result_dummy, _ = _fit_twfe(panel, dep_var, ["Tourism5A_dummy", *controls])
    _print_coef_table(
        "Baseline TWFE (Dummy)", result_dummy, ["Tourism5A_dummy", *controls]
    )

    result_count, _ = _fit_twfe(panel, dep_var, ["Tourism5A_count", *controls])
    _print_coef_table(
        "Baseline TWFE (Count)", result_count, ["Tourism5A_count", *controls]
    )


def run_mediation(
    panel: pd.DataFrame, dep_var: str, indep_var: str, med_var: str, controls: list[str]
) -> None:
    step1, _ = _fit_twfe(panel, dep_var, [indep_var, *controls])
    _print_coef_table("Mediation Step1: Value on 5A", step1, [indep_var])

    med_sample = panel.dropna(subset=[med_var]).copy()
    step2, _ = _fit_twfe(med_sample, med_var, [indep_var, *controls])
    _print_coef_table(f"Mediation Step2: {med_var} on 5A", step2, [indep_var])

    step3, _ = _fit_twfe(
        med_sample,
        dep_var,
        [indep_var, med_var, *controls],
    )
    _print_coef_table(
        f"Mediation Step3: Value on 5A + {med_var}",
        step3,
        [indep_var, med_var],
    )

    if (
        indep_var in step2.params.index
        and med_var in step3.params.index
        and indep_var in step2.std_errors.index
        and med_var in step3.std_errors.index
    ):
        a = float(step2.params[indep_var])
        b_coef = float(step3.params[med_var])
        sa = float(step2.std_errors[indep_var])
        sb = float(step3.std_errors[med_var])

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


def run_chain_mediation(
    panel: pd.DataFrame,
    dep_var: str,
    indep_var: str,
    med1_var: str,
    med2_var: str,
    controls: list[str],
) -> None:
    chain_sample = panel.dropna(subset=[dep_var, indep_var, med1_var, med2_var]).copy()

    step1, _ = _fit_twfe(chain_sample, dep_var, [indep_var, *controls])
    _print_coef_table("Chain Step1: Total Effect (Y on X)", step1, [indep_var])

    step2, _ = _fit_twfe(chain_sample, med1_var, [indep_var, *controls])
    _print_coef_table(f"Chain Step2: {med1_var} on X", step2, [indep_var])

    step3, _ = _fit_twfe(chain_sample, med2_var, [indep_var, med1_var, *controls])
    _print_coef_table(
        f"Chain Step3: {med2_var} on X + {med1_var}",
        step3,
        [indep_var, med1_var],
    )

    step4, _ = _fit_twfe(
        chain_sample, dep_var, [indep_var, med1_var, med2_var, *controls]
    )
    _print_coef_table(
        f"Chain Step4: {dep_var} on X + {med1_var} + {med2_var}",
        step4,
        [indep_var, med1_var, med2_var],
    )

    has_params = all(var in step2.params.index for var in [indep_var])
    has_params = has_params and all(
        var in step3.params.index for var in [indep_var, med1_var]
    )
    has_params = has_params and all(
        var in step4.params.index for var in [med1_var, med2_var]
    )
    has_ses = all(var in step2.std_errors.index for var in [indep_var])
    has_ses = has_ses and all(
        var in step3.std_errors.index for var in [indep_var, med1_var]
    )
    has_ses = has_ses and all(
        var in step4.std_errors.index for var in [med1_var, med2_var]
    )

    if has_params and has_ses:
        a1 = float(step2.params[indep_var])
        sa1 = float(step2.std_errors[indep_var])

        a2 = float(step3.params[indep_var])
        sa2 = float(step3.std_errors[indep_var])

        d21 = float(step3.params[med1_var])
        sd21 = float(step3.std_errors[med1_var])

        b1 = float(step4.params[med1_var])
        sb1 = float(step4.std_errors[med1_var])

        b2 = float(step4.params[med2_var])
        sb2 = float(step4.std_errors[med2_var])

        def _sobel_two_prod(
            x: float, sx: float, y: float, sy: float
        ) -> tuple[float, float]:
            effect = x * y
            se = float(np.sqrt((y**2) * (sx**2) + (x**2) * (sy**2)))
            return effect, se

        def _sobel_three_prod(
            x: float,
            sx: float,
            y: float,
            sy: float,
            z: float,
            sz: float,
        ) -> tuple[float, float]:
            effect = x * y * z
            se = float(
                np.sqrt(
                    ((y * z) ** 2) * (sx**2)
                    + ((x * z) ** 2) * (sy**2)
                    + ((x * y) ** 2) * (sz**2)
                )
            )
            return effect, se

        ind_x_m1_y, se_x_m1_y = _sobel_two_prod(a1, sa1, b1, sb1)
        ind_x_m2_y, se_x_m2_y = _sobel_two_prod(a2, sa2, b2, sb2)
        ind_x_m1_m2_y, se_x_m1_m2_y = _sobel_three_prod(a1, sa1, d21, sd21, b2, sb2)
        total_ind = ind_x_m1_y + ind_x_m2_y + ind_x_m1_m2_y

        print("\n=== Chain Mediation Indirect Effects (Sobel Approx.) ===")

        effects = [
            (f"{indep_var} -> {med1_var} -> {dep_var}", ind_x_m1_y, se_x_m1_y),
            (f"{indep_var} -> {med2_var} -> {dep_var}", ind_x_m2_y, se_x_m2_y),
            (
                f"{indep_var} -> {med1_var} -> {med2_var} -> {dep_var}",
                ind_x_m1_m2_y,
                se_x_m1_m2_y,
            ),
        ]

        rows = []
        for path, eff, se in effects:
            z_val = np.nan
            p_val = np.nan
            if se > 0:
                z_val = eff / se
                p_val = 2 * norm.sf(abs(z_val))
            rows.append(
                {
                    "path": path,
                    "indirect": round(eff, 6),
                    "sobel_se": round(se, 6),
                    "z": round(float(z_val), 4) if not np.isnan(z_val) else np.nan,
                    "p": round(float(p_val), 6) if not np.isnan(p_val) else np.nan,
                }
            )

        print(pd.DataFrame(rows).to_string(index=False))
        print(f"total_indirect={total_ind:.6f}")


def run_did_heterogeneity(
    panel: pd.DataFrame, dep_var: str, controls: list[str], category: str
) -> None:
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

    did_df[category] = pd.to_numeric(did_df.get(category), errors="coerce").fillna(0.0)
    did_df[f"DID_x_{category}"] = did_df["DID"] * did_df[category]

    exog = ["DID", f"DID_x_{category}", *controls]
    result_did_het, _ = _fit_twfe(did_df, dep_var, exog)
    _print_coef_table(
        f"Heterogeneity DID: {category}",
        result_did_het,
        ["DID", f"DID_x_{category}"],
    )


def run_ddd(
    panel: pd.DataFrame,
    dep_var: str,
    controls: list[str],
    group_var: str,
    name_var: str = "CityInName",
) -> None:
    ddf = panel.copy()
    year_min = int(ddf["year"].min())
    year_max = int(ddf["year"].max())

    switch_city = ddf["first_5a_year"].between(year_min, year_max, inclusive="both")
    ddf["treated_city"] = switch_city.astype(float)
    ddf["post"] = np.where(
        switch_city,
        (ddf["year"] >= ddf["first_5a_year"]).astype(float),
        0.0,
    )
    ddf["DID"] = ddf["treated_city"] * ddf["post"]

    ddf[name_var] = pd.to_numeric(ddf.get(name_var), errors="coerce").fillna(0.0)
    ddf[group_var] = pd.to_numeric(ddf.get(group_var), errors="coerce").fillna(0.0)

    did_name = f"DID_x_{name_var}"
    did_group = f"DID_x_{group_var}"
    dddd = f"DID_x_{name_var}_x_{group_var}"

    ddf[did_name] = ddf["DID"] * ddf[name_var]
    ddf[did_group] = ddf["DID"] * ddf[group_var]
    ddf[dddd] = ddf["DID"] * ddf[name_var] * ddf[group_var]

    exog = ["DID", did_name, did_group, dddd, *controls]
    result, _ = _fit_twfe(ddf, dep_var, exog)
    _print_coef_table(
        f"DDD ({group_var} x {name_var})",
        result,
        ["DID", did_name, did_group, dddd],
    )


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


def run_regress(panel: pd.DataFrame, dep_var: str) -> None:
    # dep 滞后一期
    panel = panel.sort_values(["Stkcd", "Accper"]).copy()
    panel[dep_var] = panel.groupby("Stkcd")[dep_var].shift(-1)

    # 打印描述统计
    panel.describe().to_excel("./output/describe.xlsx")

    run_baseline(panel, dep_var, controls)
    run_mediation(panel, dep_var, "Tourism5A_dummy", "Attention", controls=controls)
    run_mediation(panel, dep_var, "Tourism5A_dummy", "AnalystAttention", controls=controls)

    print("\n=== Heterogeneity Analysis: Capital ===")
    run_did_heterogeneity(panel, dep_var, controls, "isCapital")
    print("\n=== Heterogeneity Analysis: SOE ===")
    run_did_heterogeneity(panel, dep_var, controls, "SOE")
    print("\n=== Heterogeneity Analysis: Service Industry ===")
    run_did_heterogeneity(panel, dep_var, controls, "isService")

    print("\n=== DDD: SOE x CityInName ===")
    run_ddd(panel, dep_var, controls, group_var="SOE", name_var="CityInName")
    print("\n=== DDD: Service x CityInName ===")
    run_ddd(panel, dep_var, controls, group_var="isService", name_var="CityInName")

    print("\n=== Subgroup Analysis: Capital vs Non-Capital ===")
    print("- Subgroup: Capital -")
    panel_cap = panel[panel["isCapital"] == 1].copy()
    run_baseline(panel_cap, dep_var, controls)

    print("- Subgroup: Non-Capital -")
    panel_non_cap = panel[panel["isCapital"] == 0].copy()
    run_baseline(panel_non_cap, dep_var, controls)

    print("\n=== Subgroup Analysis: SOE vs Non-SOE ===")
    print("- Subgroup: SOE -")
    panel_soe = panel[panel["SOE"] == 1].copy()
    run_baseline(panel_soe, dep_var, controls)

    print("- Subgroup: Non-SOE -")
    panel_non_soe = panel[panel["SOE"] == 0].copy()
    run_baseline(panel_non_soe, dep_var, controls)

    print("\n=== Subgroup Analysis: Service vs Non-Service ===")
    print("- Subgroup: Service -")
    panel_service = panel[panel["isService"] == 1].copy()
    run_baseline(panel_service, dep_var, controls)

    print("- Subgroup: Non-Service -")
    panel_non_service = panel[panel["isService"] == 0].copy()
    run_baseline(panel_non_service, dep_var, controls)


def main() -> None:
    print("Building panel...")
    panel = build_panel_data()
    panel = panel[panel["year"] >= START_YEAR].copy()
    panel = panel.dropna(subset=["Stkcd", "Accper", "CITYCODE"]).copy()

    print(
        f"panel shape={panel.shape}, firms={panel['Stkcd'].nunique()}, "
        f"cities={panel['CITYCODE'].nunique()}, quarters={panel['Accper'].nunique()}"
    )

    for dep in DEP_VAR:
        print(f"\n\n=== Running regressions for dependent variable: {dep} ===")
        run_regress(panel, dep)

    run_chain_mediation(
        panel,
        dep_var="BMR",
        indep_var="Tourism5A_dummy",
        med1_var="Attention",
        med2_var="Turnover",
        controls=controls,
    )

    run_chain_mediation(
        panel,
        dep_var="BMR",
        indep_var="Tourism5A_dummy",
        med1_var="AnalystAttention",
        med2_var="Turnover",
        controls=controls,
    )


if __name__ == "__main__":
    main()
