* ============================================================
* 4) Turnover regressions
* ============================================================
di as text ""
di as text "=================================================="
di as text "Dependent variable (lead 1): Turnover"
di as text "=================================================="

* 4.1 Baseline TWFE (Dummy)
di as text ""
di as text "=== Baseline TWFE (Dummy), y=Turnover_lead ==="
reghdfe Turnover_lead Tourism5A_dummy log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
eststo tov_twfe_dummy

* 4.2 Baseline TWFE (Count)
di as text "=== Baseline TWFE (Count), y=Turnover_lead ==="
reghdfe Turnover_lead Tourism5A_count log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
eststo tov_twfe_count

* 4.3 Mediation step 1
di as text ""
di as text "=== Mediation Step1: Y on X (Turnover_lead on Tourism5A_dummy) ==="
reghdfe Turnover_lead Tourism5A_dummy log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
eststo tov_m1_total

* 4.4 Mediation step 2
di as text "=== Mediation Step2: Attention on Tourism5A_dummy ==="
reghdfe Attention Tourism5A_dummy log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop if !missing(Attention), absorb(firm_id qtr) vce(cluster city_id)
eststo tov_m2_attention
scalar a_TOV = _b[Tourism5A_dummy]
scalar sa_TOV = _se[Tourism5A_dummy]

* 4.5 Mediation step 3
di as text "=== Mediation Step3: Turnover_lead on Tourism5A_dummy + Attention ==="
reghdfe Turnover_lead Tourism5A_dummy Attention log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop if !missing(Attention), absorb(firm_id qtr) vce(cluster city_id)
eststo tov_m3_joint
scalar b_TOV = _b[Attention]
scalar sb_TOV = _se[Attention]

* 4.6 Sobel
scalar indirect_TOV = a_TOV * b_TOV
scalar sobel_se_TOV = sqrt((b_TOV^2) * (sa_TOV^2) + (a_TOV^2) * (sb_TOV^2))
scalar z_TOV = .
scalar p_TOV = .
if sobel_se_TOV > 0 {
    scalar z_TOV = indirect_TOV / sobel_se_TOV
    scalar p_TOV = 2 * normal(-abs(z_TOV))
}
di as text "=== Sobel Test (Turnover) ==="
di as result "indirect_effect=" %10.6f indirect_TOV "  sobel_se=" %10.6f sobel_se_TOV "  z=" %9.4f z_TOV "  p=" %10.6f p_TOV


* 4.7 Mediation step 2
di as text "=== Mediation Step2: AnalystAttention on Tourism5A_dummy ==="
reghdfe AnalystAttention Tourism5A_dummy log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop if !missing(AnalystAttention), absorb(firm_id qtr) vce(cluster city_id)
eststo tov_m2_analyst
scalar a_TOV_ana = _b[Tourism5A_dummy]
scalar sa_TOV_ana_ana = _se[Tourism5A_dummy]

* 4.8 Mediation step 3
di as text "=== Mediation Step3: Turnover_lead on Tourism5A_dummy + AnalystAttention ==="
reghdfe Turnover_lead Tourism5A_dummy AnalystAttention log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop if !missing(AnalystAttention), absorb(firm_id qtr) vce(cluster city_id)
eststo tov_m3_analyst
scalar b_TOV_ana = _b[AnalystAttention]
scalar sb_TOV_ana_ana = _se[AnalystAttention]

* 4.9 Sobel (Analyst)
scalar indirect_TOV_ana = a_TOV_ana * b_TOV_ana
scalar sobel_se_TOV_ana = sqrt((b_TOV_ana^2) * (sa_TOV_ana_ana^2) + (a_TOV_ana^2) * (sb_TOV_ana_ana^2))
scalar z_TOV_ana = .
scalar p_TOV_ana = .
if sobel_se_TOV_ana > 0 {
    scalar z_TOV_ana = indirect_TOV_ana / sobel_se_TOV_ana
    scalar p_TOV_ana = 2 * normal(-abs(z_TOV_ana))
}
di as text "=== Sobel Test (Turnover Analyst) ==="
di as result "indirect_effect=" %10.6f indirect_TOV_ana "  sobel_se=" %10.6f sobel_se_TOV_ana "  z=" %9.4f z_TOV_ana "  p=" %10.6f p_TOV_ana


* 4.7 Heterogeneity DID: isCapital
di as text ""
di as text "=== Heterogeneity DID: isCapital, y=Turnover_lead ==="
preserve
    quietly summarize year, meanonly
    scalar ymin4 = r(min)
    scalar ymax4 = r(max)
    gen byte switch_city4 = inrange(first_5a_year, ymin4, ymax4)
    gen double treated_city4 = switch_city4
    gen double post4 = cond(switch_city4 == 1, year >= first_5a_year, 0)
    gen double DID4 = treated_city4 * post4
    gen double cat_cap4 = isCapital
    replace cat_cap4 = 0 if missing(cat_cap4)
    gen double DID_x_cap4 = DID4 * cat_cap4
    reghdfe Turnover_lead DID4 DID_x_cap4 log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo tov_het_capital
restore

* 4.8 Heterogeneity DID: SOE
di as text "=== Heterogeneity DID: SOE, y=Turnover_lead ==="
preserve
    quietly summarize year, meanonly
    scalar ymin5 = r(min)
    scalar ymax5 = r(max)
    gen byte switch_city5 = inrange(first_5a_year, ymin5, ymax5)
    gen double treated_city5 = switch_city5
    gen double post5 = cond(switch_city5 == 1, year >= first_5a_year, 0)
    gen double DID5 = treated_city5 * post5
    gen double cat_soe5 = SOE
    replace cat_soe5 = 0 if missing(cat_soe5)
    gen double DID_x_soe5 = DID5 * cat_soe5
    reghdfe Turnover_lead DID5 DID_x_soe5 log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo tov_het_soe
restore

* 4.9 Heterogeneity DID: isService
di as text "=== Heterogeneity DID: isService, y=Turnover_lead ==="
preserve
    quietly summarize year, meanonly
    scalar ymin6 = r(min)
    scalar ymax6 = r(max)
    gen byte switch_city6 = inrange(first_5a_year, ymin6, ymax6)
    gen double treated_city6 = switch_city6
    gen double post6 = cond(switch_city6 == 1, year >= first_5a_year, 0)
    gen double DID6 = treated_city6 * post6
    gen double cat_srv6 = isService
    replace cat_srv6 = 0 if missing(cat_srv6)
    gen double DID_x_srv6 = DID6 * cat_srv6
    reghdfe Turnover_lead DID6 DID_x_srv6 log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo tov_het_service
restore

* 4.10 DDD: SOE x CityInName
di as text "=== DDD: SOE x CityInName, y=Turnover_lead ==="
preserve
    quietly summarize year, meanonly
    scalar ymin_ddd3 = r(min)
    scalar ymax_ddd3 = r(max)
    gen byte switch_city_ddd3 = inrange(first_5a_year, ymin_ddd3, ymax_ddd3)
    gen double treated_city_ddd3 = switch_city_ddd3
    gen double post_ddd3 = cond(switch_city_ddd3 == 1, year >= first_5a_year, 0)
    gen double DID = treated_city_ddd3 * post_ddd3

    gen double city_tag = CityInName
    replace city_tag = 0 if missing(city_tag)
    gen double grp_soe = SOE
    replace grp_soe = 0 if missing(grp_soe)

    gen double DID_x_CityInName = DID * city_tag
    gen double DID_x_SOE = DID * grp_soe
    gen double DID_x_CityInName_x_SOE = DID * city_tag * grp_soe

    reghdfe Turnover_lead DID DID_x_CityInName DID_x_SOE DID_x_CityInName_x_SOE ///
        log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio ///
        FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo tov_ddd_soe
restore

* 4.11 DDD: isService x CityInName
di as text "=== DDD: isService x CityInName, y=Turnover_lead ==="
preserve
    quietly summarize year, meanonly
    scalar ymin_ddd4 = r(min)
    scalar ymax_ddd4 = r(max)
    gen byte switch_city_ddd4 = inrange(first_5a_year, ymin_ddd4, ymax_ddd4)
    gen double treated_city_ddd4 = switch_city_ddd4
    gen double post_ddd4 = cond(switch_city_ddd4 == 1, year >= first_5a_year, 0)
    gen double DID = treated_city_ddd4 * post_ddd4

    gen double city_tag = CityInName
    replace city_tag = 0 if missing(city_tag)
    gen double grp_srv = isService
    replace grp_srv = 0 if missing(grp_srv)

    gen double DID_x_CityInName = DID * city_tag
    gen double DID_x_isService = DID * grp_srv
    gen double DID_x_CityInName_x_isService = DID * city_tag * grp_srv

    reghdfe Turnover_lead DID DID_x_CityInName DID_x_isService DID_x_CityInName_x_isService ///
        log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio ///
        FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo tov_ddd_service
restore

* 4.10 Subgroup: Capital
di as text ""
di as text "=== Subgroup: Capital (isCapital==1), y=Turnover_lead ==="
preserve
    keep if isCapital == 1
    reghdfe Turnover_lead Tourism5A_dummy log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo tov_sub_capital_dummy
    reghdfe Turnover_lead Tourism5A_count log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo tov_sub_capital_count
restore

* 4.11 Subgroup: Non-Capital
di as text "=== Subgroup: Non-Capital (isCapital==0), y=Turnover_lead ==="
preserve
    keep if isCapital == 0
    reghdfe Turnover_lead Tourism5A_dummy log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo tov_sub_noncapital_dummy
    reghdfe Turnover_lead Tourism5A_count log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo tov_sub_noncapital_count
restore

* 4.12 Subgroup: SOE
di as text "=== Subgroup: SOE (SOE==1), y=Turnover_lead ==="
preserve
    keep if SOE == 1
    reghdfe Turnover_lead Tourism5A_dummy log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo tov_sub_soe_dummy
    reghdfe Turnover_lead Tourism5A_count log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo tov_sub_soe_count
restore

* 4.13 Subgroup: Non-SOE
di as text "=== Subgroup: Non-SOE (SOE==0), y=Turnover_lead ==="
preserve
    keep if SOE == 0
    reghdfe Turnover_lead Tourism5A_dummy log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo tov_sub_nonsoe_dummy
    reghdfe Turnover_lead Tourism5A_count log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo tov_sub_nonsoe_count
restore

* 4.14 Subgroup: Service
di as text "=== Subgroup: Service (isService==1), y=Turnover_lead ==="
preserve
    keep if isService == 1
    reghdfe Turnover_lead Tourism5A_dummy log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo tov_sub_service_dummy
    reghdfe Turnover_lead Tourism5A_count log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo tov_sub_service_count
restore

* 4.15 Subgroup: Non-Service
di as text "=== Subgroup: Non-Service (isService==0), y=Turnover_lead ==="
preserve
    keep if isService == 0
    reghdfe Turnover_lead Tourism5A_dummy log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo tov_sub_nonservice_dummy
    reghdfe Turnover_lead Tourism5A_count log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo tov_sub_nonservice_count
restore

esttab tov_twfe_dummy tov_twfe_count tov_m1_total tov_m2_attention tov_m3_joint using "${OUTDIR}/turnover_baseline_mediation.tex", replace ///
    booktabs se star(* 0.10 ** 0.05 *** 0.01) label ///
    keep(Tourism5A_dummy Tourism5A_count Attention) ///
    stats(N r2, labels("Observations" "R-squared")) ///
    mtitles("TWFE-Dummy" "TWFE-Count" "M1" "M2" "M3") ///
    title("Turnover Lead: Baseline and Mediation (Attention)")

esttab tov_m1_total tov_m2_analyst tov_m3_analyst using "${OUTDIR}/turnover_baseline_mediation_analyst.tex", replace ///
    booktabs se star(* 0.10 ** 0.05 *** 0.01) label ///
    keep(Tourism5A_dummy AnalystAttention) ///
    stats(N r2, labels("Observations" "R-squared")) ///
    mtitles("M1" "M2-Analyst" "M3-Analyst") ///
    title("Turnover Lead: Mediation (Analyst Attention)")

esttab tov_het_capital tov_het_soe tov_het_service using "${OUTDIR}/turnover_heterogeneity.tex", replace ///
    booktabs se star(* 0.10 ** 0.05 *** 0.01) label ///
    keep(DID4 DID_x_cap4 DID5 DID_x_soe5 DID6 DID_x_srv6) ///
    stats(N r2, labels("Observations" "R-squared")) ///
    mtitles("Capital" "SOE" "Service") ///
    title("Turnover Lead: Heterogeneity DID")

esttab tov_ddd_soe tov_ddd_service using "${OUTDIR}/turnover_ddd.tex", replace ///
    booktabs se star(* 0.10 ** 0.05 *** 0.01) label ///
    keep(DID DID_x_CityInName DID_x_SOE DID_x_CityInName_x_SOE DID_x_isService DID_x_CityInName_x_isService) ///
    stats(N r2, labels("Observations" "R-squared")) ///
    mtitles("SOE x CityInName" "Service x CityInName") ///
    title("Turnover Lead: DDD")

esttab tov_sub_capital_dummy tov_sub_capital_count tov_sub_noncapital_dummy tov_sub_noncapital_count using "${OUTDIR}/turnover_subgroup.tex", replace ///
    booktabs se star(* 0.10 ** 0.05 *** 0.01) label ///
    keep(Tourism5A_dummy Tourism5A_count) ///
    stats(N r2, labels("Observations" "R-squared")) ///
    mtitles("Capital-Dummy" "Capital-Count" "NonCapital-Dummy" "NonCapital-Count") ///
    title("Turnover Lead: Subgroup Regressions - Capital Category")

esttab tov_sub_soe_dummy tov_sub_soe_count tov_sub_nonsoe_dummy tov_sub_nonsoe_count using "${OUTDIR}/turnover_subgroup.tex", append ///
    booktabs se star(* 0.10 ** 0.05 *** 0.01) label ///
    keep(Tourism5A_dummy Tourism5A_count) ///
    stats(N r2, labels("Observations" "R-squared")) ///
    mtitles("SOE-Dummy" "SOE-Count" "NonSOE-Dummy" "NonSOE-Count") ///
    title("Turnover Lead: Subgroup Regressions - SOE Category")

esttab tov_sub_service_dummy tov_sub_service_count tov_sub_nonservice_dummy tov_sub_nonservice_count using "${OUTDIR}/turnover_subgroup.tex", append ///
    booktabs se star(* 0.10 ** 0.05 *** 0.01) label ///
    keep(Tourism5A_dummy Tourism5A_count) ///
    stats(N r2, labels("Observations" "R-squared")) ///
    mtitles("Service-Dummy" "Service-Count" "NonService-Dummy" "NonService-Count") ///
    title("Turnover Lead: Subgroup Regressions - Service Category")

tempname fh_sobel
file open `fh_sobel' using "${OUTDIR}/sobel_tests.tex", write replace text
file write `fh_sobel' "\begin{table}[htbp]" _n
file write `fh_sobel' "\centering" _n
file write `fh_sobel' "\caption{Sobel Test Results}" _n
file write `fh_sobel' "\begin{tabular}{lcccc}" _n
file write `fh_sobel' "\toprule" _n
file write `fh_sobel' "Outcome & Indirect effect & Sobel SE & z-stat & p-value \\" _n
file write `fh_sobel' "\midrule" _n

local ind_bmr = string(indirect_BMR, "%9.6f")
local se_bmr = string(sobel_se_BMR, "%9.6f")
local z_bmr = string(z_BMR, "%9.4f")
local p_bmr = string(p_BMR, "%9.6f")

local ind_bmr_ana = string(indirect_BMR_ana, "%9.6f")
local se_bmr_ana = string(sobel_se_BMR_ana, "%9.6f")
local z_bmr_ana = string(z_BMR_ana, "%9.4f")
local p_bmr_ana = string(p_BMR_ana, "%9.6f")

local ind_tov = string(indirect_TOV, "%9.6f")
local se_tov = string(sobel_se_TOV, "%9.6f")
local z_tov = string(z_TOV, "%9.4f")
local p_tov = string(p_TOV, "%9.6f")

local ind_tov_ana = string(indirect_TOV_ana, "%9.6f")
local se_tov_ana = string(sobel_se_TOV_ana, "%9.6f")
local z_tov_ana = string(z_TOV_ana, "%9.4f")
local p_tov_ana = string(p_TOV_ana, "%9.6f")

file write `fh_sobel' "BMR (Attention) & `ind_bmr' & `se_bmr' & `z_bmr' & `p_bmr' \\" _n
file write `fh_sobel' "BMR (Analyst) & `ind_bmr_ana' & `se_bmr_ana' & `z_bmr_ana' & `p_bmr_ana' \\" _n
file write `fh_sobel' "Turnover (Attention) & `ind_tov' & `se_tov' & `z_tov' & `p_tov' \\" _n
file write `fh_sobel' "Turnover (Analyst) & `ind_tov_ana' & `se_tov_ana' & `z_tov_ana' & `p_tov_ana' \\" _n
file write `fh_sobel' "\bottomrule" _n
file write `fh_sobel' "\end{tabular}" _n
file write `fh_sobel' "\end{table}" _n
file close `fh_sobel'

