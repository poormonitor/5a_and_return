import argparse

import numpy as np
import pandas as pd
from linearmodels.panel import PanelOLS
from scipy.stats import norm

from construct import build_panel_data

DEP_VAR = "BMR"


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
