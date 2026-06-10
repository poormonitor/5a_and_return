* 3) BMR regressions
* ============================================================
di as text ""
di as text "=================================================="
di as text "Dependent variable (lead 1): BMR"
di as text "=================================================="

* 3.1 Baseline TWFE (Dummy)
di as text ""
di as text "=== Baseline TWFE (Dummy), y=BMR_lead ==="
reghdfe BMR_lead Tourism5A_dummy log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
eststo bmr_twfe_dummy

* 3.2 Baseline TWFE (Count)
di as text "=== Baseline TWFE (Count), y=BMR_lead ==="
reghdfe BMR_lead Tourism5A_count log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
eststo bmr_twfe_count

* 3.3 Mediation step 1
di as text ""
di as text "=== Mediation Step1: Y on X (BMR_lead on Tourism5A_dummy) ==="
reghdfe BMR_lead Tourism5A_dummy log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
eststo bmr_m1_total

* 3.4 Mediation step 2
di as text "=== Mediation Step2: Attention on Tourism5A_dummy ==="
reghdfe Attention Tourism5A_dummy log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop if !missing(Attention), absorb(firm_id qtr) vce(cluster city_id)
eststo bmr_m2_attention
scalar a_BMR = _b[Tourism5A_dummy]
scalar sa_BMR = _se[Tourism5A_dummy]

* 3.5 Mediation step 3
di as text "=== Mediation Step3: BMR_lead on Tourism5A_dummy + Attention ==="
reghdfe BMR_lead Tourism5A_dummy Attention log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop if !missing(Attention), absorb(firm_id qtr) vce(cluster city_id)
eststo bmr_m3_joint
scalar b_BMR = _b[Attention]
scalar sb_BMR = _se[Attention]

* 3.6 Sobel
scalar indirect_BMR = a_BMR * b_BMR
scalar sobel_se_BMR = sqrt((b_BMR^2) * (sa_BMR^2) + (a_BMR^2) * (sb_BMR^2))
scalar z_BMR = .
scalar p_BMR = .
if sobel_se_BMR > 0 {
    scalar z_BMR = indirect_BMR / sobel_se_BMR
    scalar p_BMR = 2 * normal(-abs(z_BMR))
}
di as text "=== Sobel Test (BMR) ==="
di as result "indirect_effect=" %10.6f indirect_BMR "  sobel_se=" %10.6f sobel_se_BMR "  z=" %9.4f z_BMR "  p=" %10.6f p_BMR

* 3.7 Mediation step 2
di as text "=== Mediation Step2: AnalystAttention on Tourism5A_dummy ==="
reghdfe AnalystAttention Tourism5A_dummy log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop if !missing(AnalystAttention), absorb(firm_id qtr) vce(cluster city_id)
eststo bmr_m2_analyst
scalar a_BMR_ana = _b[Tourism5A_dummy]
scalar sa_BMR_ana_ana = _se[Tourism5A_dummy]

* 3.8 Mediation step 3
di as text "=== Mediation Step3: BMR_lead on Tourism5A_dummy + AnalystAttention ==="
reghdfe BMR_lead Tourism5A_dummy AnalystAttention log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop if !missing(AnalystAttention), absorb(firm_id qtr) vce(cluster city_id)
eststo bmr_m3_analyst
scalar b_BMR_ana = _b[AnalystAttention]
scalar sb_BMR_ana_ana = _se[AnalystAttention]

* 3.9 Sobel (Analyst)
scalar indirect_BMR_ana = a_BMR_ana * b_BMR_ana
scalar sobel_se_BMR_ana = sqrt((b_BMR_ana^2) * (sa_BMR_ana_ana^2) + (a_BMR_ana^2) * (sb_BMR_ana_ana^2))
scalar z_BMR_ana = .
scalar p_BMR_ana = .
if sobel_se_BMR_ana > 0 {
    scalar z_BMR_ana = indirect_BMR_ana / sobel_se_BMR_ana
    scalar p_BMR_ana = 2 * normal(-abs(z_BMR_ana))
}
di as text "=== Sobel Test (BMR Analyst) ==="
di as result "indirect_effect=" %10.6f indirect_BMR_ana "  sobel_se=" %10.6f sobel_se_BMR_ana "  z=" %9.4f z_BMR_ana "  p=" %10.6f p_BMR_ana

* 3.7 Heterogeneity DID: isCapital
di as text ""
di as text "=== Heterogeneity DID: isCapital, y=BMR_lead ==="
preserve
    quietly summarize year, meanonly
    scalar ymin = r(min)
    scalar ymax = r(max)
    gen byte switch_city = inrange(first_5a_year, ymin, ymax)
    gen double treated_city = switch_city
    gen double post = cond(switch_city == 1, year >= first_5a_year, 0)
    gen double DID = treated_city * post
    gen double cat_cap = isCapital
    replace cat_cap = 0 if missing(cat_cap)
    gen double DID_x_cap = DID * cat_cap
    reghdfe BMR_lead DID DID_x_cap log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo bmr_het_capital
restore

* 3.8 Heterogeneity DID: SOE
di as text "=== Heterogeneity DID: SOE, y=BMR_lead ==="
preserve
    quietly summarize year, meanonly
    scalar ymin2 = r(min)
    scalar ymax2 = r(max)
    gen byte switch_city2 = inrange(first_5a_year, ymin2, ymax2)
    gen double treated_city2 = switch_city2
    gen double post2 = cond(switch_city2 == 1, year >= first_5a_year, 0)
    gen double DID2 = treated_city2 * post2
    gen double cat_soe = SOE
    replace cat_soe = 0 if missing(cat_soe)
    gen double DID_x_soe = DID2 * cat_soe
    reghdfe BMR_lead DID2 DID_x_soe log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo bmr_het_soe
restore

* 3.9 Heterogeneity DID: isService
di as text "=== Heterogeneity DID: isService, y=BMR_lead ==="
preserve
    quietly summarize year, meanonly
    scalar ymin3 = r(min)
    scalar ymax3 = r(max)
    gen byte switch_city3 = inrange(first_5a_year, ymin3, ymax3)
    gen double treated_city3 = switch_city3
    gen double post3 = cond(switch_city3 == 1, year >= first_5a_year, 0)
    gen double DID3 = treated_city3 * post3
    gen double cat_srv = isService
    replace cat_srv = 0 if missing(cat_srv)
    gen double DID_x_srv = DID3 * cat_srv
    reghdfe BMR_lead DID3 DID_x_srv log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo bmr_het_service
restore

* 3.10 DDD: SOE x CityInName
di as text "=== DDD: SOE x CityInName, y=BMR_lead ==="
preserve
    quietly summarize year, meanonly
    scalar ymin_ddd1 = r(min)
    scalar ymax_ddd1 = r(max)
    gen byte switch_city_ddd1 = inrange(first_5a_year, ymin_ddd1, ymax_ddd1)
    gen double treated_city_ddd1 = switch_city_ddd1
    gen double post_ddd1 = cond(switch_city_ddd1 == 1, year >= first_5a_year, 0)
    gen double DID = treated_city_ddd1 * post_ddd1

    gen double city_tag = CityInName
    replace city_tag = 0 if missing(city_tag)
    gen double grp_soe = SOE
    replace grp_soe = 0 if missing(grp_soe)

    gen double DID_x_CityInName = DID * city_tag
    gen double DID_x_SOE = DID * grp_soe
    gen double DID_x_CityInName_x_SOE = DID * city_tag * grp_soe

    reghdfe BMR_lead DID DID_x_CityInName DID_x_SOE DID_x_CityInName_x_SOE ///
        log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio ///
        FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo bmr_ddd_soe
restore

* 3.11 DDD: isService x CityInName
di as text "=== DDD: isService x CityInName, y=BMR_lead ==="
preserve
    quietly summarize year, meanonly
    scalar ymin_ddd2 = r(min)
    scalar ymax_ddd2 = r(max)
    gen byte switch_city_ddd2 = inrange(first_5a_year, ymin_ddd2, ymax_ddd2)
    gen double treated_city_ddd2 = switch_city_ddd2
    gen double post_ddd2 = cond(switch_city_ddd2 == 1, year >= first_5a_year, 0)
    gen double DID = treated_city_ddd2 * post_ddd2

    gen double city_tag = CityInName
    replace city_tag = 0 if missing(city_tag)
    gen double grp_srv = isService
    replace grp_srv = 0 if missing(grp_srv)

    gen double DID_x_CityInName = DID * city_tag
    gen double DID_x_isService = DID * grp_srv
    gen double DID_x_CityInName_x_isService = DID * city_tag * grp_srv

    reghdfe BMR_lead DID DID_x_CityInName DID_x_isService DID_x_CityInName_x_isService ///
        log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio ///
        FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo bmr_ddd_service
restore

* 3.10 Subgroup: Capital
di as text ""
di as text "=== Subgroup: Capital (isCapital==1), y=BMR_lead ==="
preserve
    keep if isCapital == 1
    reghdfe BMR_lead Tourism5A_dummy log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo bmr_sub_capital_dummy
    reghdfe BMR_lead Tourism5A_count log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo bmr_sub_capital_count
restore

* 3.11 Subgroup: Non-Capital
di as text "=== Subgroup: Non-Capital (isCapital==0), y=BMR_lead ==="
preserve
    keep if isCapital == 0
    reghdfe BMR_lead Tourism5A_dummy log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo bmr_sub_noncapital_dummy
    reghdfe BMR_lead Tourism5A_count log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo bmr_sub_noncapital_count
restore

* 3.12 Subgroup: SOE
di as text "=== Subgroup: SOE (SOE==1), y=BMR_lead ==="
preserve
    keep if SOE == 1
    reghdfe BMR_lead Tourism5A_dummy log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo bmr_sub_soe_dummy
    reghdfe BMR_lead Tourism5A_count log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo bmr_sub_soe_count
restore

* 3.13 Subgroup: Non-SOE
di as text "=== Subgroup: Non-SOE (SOE==0), y=BMR_lead ==="
preserve
    keep if SOE == 0
    reghdfe BMR_lead Tourism5A_dummy log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo bmr_sub_nonsoe_dummy
    reghdfe BMR_lead Tourism5A_count log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo bmr_sub_nonsoe_count
restore

* 3.14 Subgroup: Service
di as text "=== Subgroup: Service (isService==1), y=BMR_lead ==="
preserve
    keep if isService == 1
    reghdfe BMR_lead Tourism5A_dummy log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo bmr_sub_service_dummy
    reghdfe BMR_lead Tourism5A_count log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo bmr_sub_service_count
restore

* 3.15 Subgroup: Non-Service
di as text "=== Subgroup: Non-Service (isService==0), y=BMR_lead ==="
preserve
    keep if isService == 0
    reghdfe BMR_lead Tourism5A_dummy log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo bmr_sub_nonservice_dummy
    reghdfe BMR_lead Tourism5A_count log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo bmr_sub_nonservice_count
restore

esttab bmr_twfe_dummy bmr_twfe_count bmr_m1_total bmr_m2_attention bmr_m3_joint using "${OUTDIR}/bmr_baseline_mediation.tex", replace ///
    booktabs se star(* 0.10 ** 0.05 *** 0.01) label ///
    keep(Tourism5A_dummy Tourism5A_count Attention) ///
    stats(N r2, labels("Observations" "R-squared")) ///
    mtitles("TWFE-Dummy" "TWFE-Count" "M1" "M2" "M3") ///
    title("BMR Lead: Baseline and Mediation (Attention)")

esttab bmr_m1_total bmr_m2_analyst bmr_m3_analyst using "${OUTDIR}/bmr_baseline_mediation_analyst.tex", replace ///
    booktabs se star(* 0.10 ** 0.05 *** 0.01) label ///
    keep(Tourism5A_dummy AnalystAttention) ///
    stats(N r2, labels("Observations" "R-squared")) ///
    mtitles("M1" "M2-Analyst" "M3-Analyst") ///
    title("BMR Lead: Mediation (Analyst Attention)")

esttab bmr_het_capital bmr_het_soe bmr_het_service using "${OUTDIR}/bmr_heterogeneity.tex", replace ///
    booktabs se star(* 0.10 ** 0.05 *** 0.01) label ///
    keep(DID DID_x_cap DID2 DID_x_soe DID3 DID_x_srv) ///
    stats(N r2, labels("Observations" "R-squared")) ///
    mtitles("Capital" "SOE" "Service") ///
    title("BMR Lead: Heterogeneity DID")

esttab bmr_ddd_soe bmr_ddd_service using "${OUTDIR}/bmr_ddd.tex", replace ///
    booktabs se star(* 0.10 ** 0.05 *** 0.01) label ///
    keep(DID DID_x_CityInName DID_x_SOE DID_x_CityInName_x_SOE DID_x_isService DID_x_CityInName_x_isService) ///
    stats(N r2, labels("Observations" "R-squared")) ///
    mtitles("SOE x CityInName" "Service x CityInName") ///
    title("BMR Lead: DDD")

esttab bmr_sub_capital_dummy bmr_sub_capital_count bmr_sub_noncapital_dummy bmr_sub_noncapital_count using "${OUTDIR}/bmr_subgroup.tex", replace ///
    booktabs se star(* 0.10 ** 0.05 *** 0.01) label ///
    keep(Tourism5A_dummy Tourism5A_count) ///
    stats(N r2, labels("Observations" "R-squared")) ///
    mtitles("Capital-Dummy" "Capital-Count" "NonCapital-Dummy" "NonCapital-Count") ///
    title("BMR Lead: Subgroup Regressions - Capital Category")

esttab bmr_sub_soe_dummy bmr_sub_soe_count bmr_sub_nonsoe_dummy bmr_sub_nonsoe_count using "${OUTDIR}/bmr_subgroup.tex", append ///
    booktabs se star(* 0.10 ** 0.05 *** 0.01) label ///
    keep(Tourism5A_dummy Tourism5A_count) ///
    stats(N r2, labels("Observations" "R-squared")) ///
    mtitles("SOE-Dummy" "SOE-Count" "NonSOE-Dummy" "NonSOE-Count") ///
    title("BMR Lead: Subgroup Regressions - SOE Category")

esttab bmr_sub_service_dummy bmr_sub_service_count bmr_sub_nonservice_dummy bmr_sub_nonservice_count using "${OUTDIR}/bmr_subgroup.tex", append ///
    booktabs se star(* 0.10 ** 0.05 *** 0.01) label ///
    keep(Tourism5A_dummy Tourism5A_count) ///
    stats(N r2, labels("Observations" "R-squared")) ///
    mtitles("Service-Dummy" "Service-Count" "NonService-Dummy" "NonService-Count") ///
    title("BMR Lead: Subgroup Regressions - Service Category")

