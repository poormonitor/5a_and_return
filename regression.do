cd "C:\Users\Johnson\Documents\Code\5a_and_return"
clear all
set more off

* ============================================================
* 0) Install dependencies
* ============================================================
cap which reghdfe
if _rc {
    ssc install reghdfe, replace
}

cap which ftools
if _rc {
    ssc install ftools, replace
}

cap which esttab
if _rc {
    ssc install estout, replace
}

cap which winsor2
if _rc {
    ssc install winsor2, replace
}

* ============================================================
* 1) Load panel data exported from Python
* ============================================================
import delimited using "data/panel_for_stata.csv", clear varnames(1) case(preserve)

capture confirm string variable Accper
if !_rc {
    gen double accper_d = daily(substr(Accper, 1, 10), "YMD")
}
else {
    gen double accper_d = .
    capture confirm numeric variable Accper
    if !_rc {
        replace accper_d = dofc(Accper) if Accper > 1e11
        replace accper_d = Accper if missing(accper_d)
    }
}
format accper_d %td

gen int year_calc = yofd(accper_d)
capture confirm numeric variable year
if _rc {
    gen int year = year_calc
}
else {
    replace year = year_calc if missing(year)
}
drop year_calc

gen int qtr = qofd(accper_d)
format qtr %tq

capture tostring Stkcd, replace format(%06.0f) force
replace Stkcd = trim(Stkcd)

capture tostring CITYCODE, replace format(%04.0f) force
replace CITYCODE = trim(CITYCODE)

capture confirm variable CityInName
if _rc {
    di as error "CityInName variable not found in panel_for_stata.csv."
    di as error "Please regenerate panel data from Python (build_panel_data/export.py) and rerun."
    exit 198
}

capture quietly destring year BMR Turnover Tourism5A_dummy Tourism5A_count Attention AnalystAttention ///
    first_5a_year log_assets log_revenue log_shareholders Top10Share ///
    CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop isCapital SOE isService CityInName, replace force

drop if missing(Stkcd)
drop if missing(CITYCODE)
drop if missing(qtr)
drop if year < 2000

egen long firm_id = group(Stkcd)
egen long city_id = group(CITYCODE)

sort firm_id qtr

* ============================================================
* Output settings for LaTeX tables
* ============================================================
cap mkdir "output"
cap mkdir "output/tex"
local outdir "output/tex"

* clear any stored estimates from previous runs
eststo clear

* ============================================================
* 2) Lead dependent variables (equivalent to groupby shift(-1))
* ============================================================
by firm_id: gen double BMR_lead = BMR[_n+1]
by firm_id: gen double Turnover_lead = Turnover[_n+1]

* ============================================================
* 2.1 Descriptive statistics (moved from Python)
* ============================================================
estpost summarize BMR Turnover BMR_lead Turnover_lead Tourism5A_dummy Tourism5A_count ///
    Attention AnalystAttention log_assets log_revenue log_shareholders ///
    Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop ///
    isCapital SOE isService CityInName

esttab . using "`outdir'/describe.tex", replace ///
    cells("count(fmt(0)) mean(fmt(4)) sd(fmt(4)) min(fmt(4)) max(fmt(4))") ///
    noobs nonumber nomtitle booktabs ///
    title("Descriptive Statistics")

* ============================================================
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

esttab bmr_twfe_dummy bmr_twfe_count bmr_m1_total bmr_m2_attention bmr_m3_joint using "`outdir'/bmr_baseline_mediation.tex", replace ///
    booktabs se star(* 0.10 ** 0.05 *** 0.01) label ///
    keep(Tourism5A_dummy Tourism5A_count Attention) ///
    stats(N r2, labels("Observations" "R-squared")) ///
    mtitles("TWFE-Dummy" "TWFE-Count" "M1" "M2" "M3") ///
    title("BMR Lead: Baseline and Mediation (Attention)")

esttab bmr_m1_total bmr_m2_analyst bmr_m3_analyst using "`outdir'/bmr_baseline_mediation_analyst.tex", replace ///
    booktabs se star(* 0.10 ** 0.05 *** 0.01) label ///
    keep(Tourism5A_dummy AnalystAttention) ///
    stats(N r2, labels("Observations" "R-squared")) ///
    mtitles("M1" "M2-Analyst" "M3-Analyst") ///
    title("BMR Lead: Mediation (Analyst Attention)")

esttab bmr_het_capital bmr_het_soe bmr_het_service using "`outdir'/bmr_heterogeneity.tex", replace ///
    booktabs se star(* 0.10 ** 0.05 *** 0.01) label ///
    keep(DID DID_x_cap DID2 DID_x_soe DID3 DID_x_srv) ///
    stats(N r2, labels("Observations" "R-squared")) ///
    mtitles("Capital" "SOE" "Service") ///
    title("BMR Lead: Heterogeneity DID")

esttab bmr_ddd_soe bmr_ddd_service using "`outdir'/bmr_ddd.tex", replace ///
    booktabs se star(* 0.10 ** 0.05 *** 0.01) label ///
    keep(DID DID_x_CityInName DID_x_SOE DID_x_CityInName_x_SOE DID_x_isService DID_x_CityInName_x_isService) ///
    stats(N r2, labels("Observations" "R-squared")) ///
    mtitles("SOE x CityInName" "Service x CityInName") ///
    title("BMR Lead: DDD")

esttab bmr_sub_capital_dummy bmr_sub_capital_count bmr_sub_noncapital_dummy bmr_sub_noncapital_count using "`outdir'/bmr_subgroup.tex", replace ///
    booktabs se star(* 0.10 ** 0.05 *** 0.01) label ///
    keep(Tourism5A_dummy Tourism5A_count) ///
    stats(N r2, labels("Observations" "R-squared")) ///
    mtitles("Capital-Dummy" "Capital-Count" "NonCapital-Dummy" "NonCapital-Count") ///
    title("BMR Lead: Subgroup Regressions - Capital Category")

esttab bmr_sub_soe_dummy bmr_sub_soe_count bmr_sub_nonsoe_dummy bmr_sub_nonsoe_count using "`outdir'/bmr_subgroup.tex", append ///
    booktabs se star(* 0.10 ** 0.05 *** 0.01) label ///
    keep(Tourism5A_dummy Tourism5A_count) ///
    stats(N r2, labels("Observations" "R-squared")) ///
    mtitles("SOE-Dummy" "SOE-Count" "NonSOE-Dummy" "NonSOE-Count") ///
    title("BMR Lead: Subgroup Regressions - SOE Category")

esttab bmr_sub_service_dummy bmr_sub_service_count bmr_sub_nonservice_dummy bmr_sub_nonservice_count using "`outdir'/bmr_subgroup.tex", append ///
    booktabs se star(* 0.10 ** 0.05 *** 0.01) label ///
    keep(Tourism5A_dummy Tourism5A_count) ///
    stats(N r2, labels("Observations" "R-squared")) ///
    mtitles("Service-Dummy" "Service-Count" "NonService-Dummy" "NonService-Count") ///
    title("BMR Lead: Subgroup Regressions - Service Category")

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

esttab tov_twfe_dummy tov_twfe_count tov_m1_total tov_m2_attention tov_m3_joint using "`outdir'/turnover_baseline_mediation.tex", replace ///
    booktabs se star(* 0.10 ** 0.05 *** 0.01) label ///
    keep(Tourism5A_dummy Tourism5A_count Attention) ///
    stats(N r2, labels("Observations" "R-squared")) ///
    mtitles("TWFE-Dummy" "TWFE-Count" "M1" "M2" "M3") ///
    title("Turnover Lead: Baseline and Mediation (Attention)")

esttab tov_m1_total tov_m2_analyst tov_m3_analyst using "`outdir'/turnover_baseline_mediation_analyst.tex", replace ///
    booktabs se star(* 0.10 ** 0.05 *** 0.01) label ///
    keep(Tourism5A_dummy AnalystAttention) ///
    stats(N r2, labels("Observations" "R-squared")) ///
    mtitles("M1" "M2-Analyst" "M3-Analyst") ///
    title("Turnover Lead: Mediation (Analyst Attention)")

esttab tov_het_capital tov_het_soe tov_het_service using "`outdir'/turnover_heterogeneity.tex", replace ///
    booktabs se star(* 0.10 ** 0.05 *** 0.01) label ///
    keep(DID4 DID_x_cap4 DID5 DID_x_soe5 DID6 DID_x_srv6) ///
    stats(N r2, labels("Observations" "R-squared")) ///
    mtitles("Capital" "SOE" "Service") ///
    title("Turnover Lead: Heterogeneity DID")

esttab tov_ddd_soe tov_ddd_service using "`outdir'/turnover_ddd.tex", replace ///
    booktabs se star(* 0.10 ** 0.05 *** 0.01) label ///
    keep(DID DID_x_CityInName DID_x_SOE DID_x_CityInName_x_SOE DID_x_isService DID_x_CityInName_x_isService) ///
    stats(N r2, labels("Observations" "R-squared")) ///
    mtitles("SOE x CityInName" "Service x CityInName") ///
    title("Turnover Lead: DDD")

esttab tov_sub_capital_dummy tov_sub_capital_count tov_sub_noncapital_dummy tov_sub_noncapital_count using "`outdir'/turnover_subgroup.tex", replace ///
    booktabs se star(* 0.10 ** 0.05 *** 0.01) label ///
    keep(Tourism5A_dummy Tourism5A_count) ///
    stats(N r2, labels("Observations" "R-squared")) ///
    mtitles("Capital-Dummy" "Capital-Count" "NonCapital-Dummy" "NonCapital-Count") ///
    title("Turnover Lead: Subgroup Regressions - Capital Category")

esttab tov_sub_soe_dummy tov_sub_soe_count tov_sub_nonsoe_dummy tov_sub_nonsoe_count using "`outdir'/turnover_subgroup.tex", append ///
    booktabs se star(* 0.10 ** 0.05 *** 0.01) label ///
    keep(Tourism5A_dummy Tourism5A_count) ///
    stats(N r2, labels("Observations" "R-squared")) ///
    mtitles("SOE-Dummy" "SOE-Count" "NonSOE-Dummy" "NonSOE-Count") ///
    title("Turnover Lead: Subgroup Regressions - SOE Category")

esttab tov_sub_service_dummy tov_sub_service_count tov_sub_nonservice_dummy tov_sub_nonservice_count using "`outdir'/turnover_subgroup.tex", append ///
    booktabs se star(* 0.10 ** 0.05 *** 0.01) label ///
    keep(Tourism5A_dummy Tourism5A_count) ///
    stats(N r2, labels("Observations" "R-squared")) ///
    mtitles("Service-Dummy" "Service-Count" "NonService-Dummy" "NonService-Count") ///
    title("Turnover Lead: Subgroup Regressions - Service Category")

tempname fh_sobel
file open `fh_sobel' using "`outdir'/sobel_tests.tex", write replace text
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

* ============================================================
* 5) Chain mediation (Y=BMR, X=Tourism5A_dummy, M1=Attention, M2=Turnover)
* ============================================================
di as text ""
di as text "=================================================="
di as text "Chain Mediation: BMR on Tourism5A_dummy with Attention and Turnover"
di as text "=================================================="

preserve
    drop if missing(BMR, Tourism5A_dummy, Attention, Turnover)

    di as text "=== Chain Step1: Total Effect (BMR on Tourism5A_dummy) ==="
    reghdfe BMR Tourism5A_dummy log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo chain_step1

    di as text "=== Chain Step2: Attention on Tourism5A_dummy ==="
    reghdfe Attention Tourism5A_dummy log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo chain_step2
    scalar a1 = _b[Tourism5A_dummy]
    scalar sa1 = _se[Tourism5A_dummy]

    di as text "=== Chain Step3: Turnover on Tourism5A_dummy + Attention ==="
    reghdfe Turnover Tourism5A_dummy Attention log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo chain_step3
    scalar a2 = _b[Tourism5A_dummy]
    scalar sa2 = _se[Tourism5A_dummy]
    scalar d21 = _b[Attention]
    scalar sd21 = _se[Attention]

    di as text "=== Chain Step4: BMR on Tourism5A_dummy + Attention + Turnover ==="
    reghdfe BMR Tourism5A_dummy Attention Turnover log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo chain_step4
    scalar b1 = _b[Attention]
    scalar sb1 = _se[Attention]
    scalar b2 = _b[Turnover]
    scalar sb2 = _se[Turnover]

    scalar ind1 = a1 * b1
    scalar se1 = sqrt((b1^2) * (sa1^2) + (a1^2) * (sb1^2))

    scalar ind2 = a2 * b2
    scalar se2 = sqrt((b2^2) * (sa2^2) + (a2^2) * (sb2^2))

    scalar ind3 = a1 * d21 * b2
    scalar se3 = sqrt(((d21 * b2)^2) * (sa1^2) + ((a1 * b2)^2) * (sd21^2) + ((a1 * d21)^2) * (sb2^2))

    scalar z1 = .
    scalar p1 = .
    if se1 > 0 {
        scalar z1 = ind1 / se1
        scalar p1 = 2 * normal(-abs(z1))
    }

    scalar z2 = .
    scalar p2 = .
    if se2 > 0 {
        scalar z2 = ind2 / se2
        scalar p2 = 2 * normal(-abs(z2))
    }

    scalar z3 = .
    scalar p3 = .
    if se3 > 0 {
        scalar z3 = ind3 / se3
        scalar p3 = 2 * normal(-abs(z3))
    }

    scalar total_ind = ind1 + ind2 + ind3

    esttab chain_step1 chain_step2 chain_step3 chain_step4 using "`outdir'/chain_mediation_models.tex", replace ///
        booktabs se star(* 0.10 ** 0.05 *** 0.01) label ///
        keep(Tourism5A_dummy Attention Turnover) ///
        stats(N r2, labels("Observations" "R-squared")) ///
        mtitles("Step1" "Step2" "Step3" "Step4") ///
        title("Chain Mediation Regression Steps")

    tempname fh_chain
    file open `fh_chain' using "`outdir'/chain_mediation_effects.tex", write replace text
    file write `fh_chain' "\begin{table}[htbp]" _n
    file write `fh_chain' "\centering" _n
    file write `fh_chain' "\caption{Chain Mediation Indirect Effects (Sobel Approx.)}" _n
    file write `fh_chain' "\begin{tabular}{lcccc}" _n
    file write `fh_chain' "\toprule" _n
    file write `fh_chain' "Path & Indirect effect & SE & z-stat & p-value \\" _n
    file write `fh_chain' "\midrule" _n

    local ind1_s = string(ind1, "%9.6f")
    local se1_s = string(se1, "%9.6f")
    local z1_s = string(z1, "%9.4f")
    local p1_s = string(p1, "%9.6f")

    local ind2_s = string(ind2, "%9.6f")
    local se2_s = string(se2, "%9.6f")
    local z2_s = string(z2, "%9.4f")
    local p2_s = string(p2, "%9.6f")

    local ind3_s = string(ind3, "%9.6f")
    local se3_s = string(se3, "%9.6f")
    local z3_s = string(z3, "%9.4f")
    local p3_s = string(p3, "%9.6f")

    local total_s = string(total_ind, "%9.6f")

    file write `fh_chain' "X->M1->Y & `ind1_s' & `se1_s' & `z1_s' & `p1_s' \\" _n
    file write `fh_chain' "X->M2->Y & `ind2_s' & `se2_s' & `z2_s' & `p2_s' \\" _n
    file write `fh_chain' "X->M1->M2->Y & `ind3_s' & `se3_s' & `z3_s' & `p3_s' \\" _n
    file write `fh_chain' "\midrule" _n
    file write `fh_chain' "Total indirect & `total_s' &  &  &  \\" _n
    file write `fh_chain' "\bottomrule" _n
    file write `fh_chain' "\end{tabular}" _n
    file write `fh_chain' "\end{table}" _n
    file close `fh_chain'

    di as text "=== Chain Mediation Indirect Effects (Sobel Approx.) ==="
    di as result "X->M1->Y:                  indirect=" %10.6f ind1 "  se=" %10.6f se1 "  z=" %9.4f z1 "  p=" %10.6f p1
    di as result "X->M2->Y:                  indirect=" %10.6f ind2 "  se=" %10.6f se2 "  z=" %9.4f z2 "  p=" %10.6f p2
    di as result "X->M1->M2->Y:              indirect=" %10.6f ind3 "  se=" %10.6f se3 "  z=" %9.4f z3 "  p=" %10.6f p3
    di as result "Total indirect effect:      " %10.6f total_ind
restore

* 6) Chain mediation (Y=BMR, X=Tourism5A_dummy, M1=AnalystAttention, M2=Turnover)
* ============================================================
di as text ""
di as text "=================================================="
di as text "Chain Mediation: BMR on Tourism5A_dummy with AnalystAttention and Turnover"
di as text "=================================================="

preserve
    drop if missing(BMR, Tourism5A_dummy, AnalystAttention, Turnover)

    di as text "=== Chain Step1: Total Effect (BMR on Tourism5A_dummy) ==="
    reghdfe BMR Tourism5A_dummy log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo chain_ana_step1

    di as text "=== Chain Step2: AnalystAttention on Tourism5A_dummy ==="
    reghdfe AnalystAttention Tourism5A_dummy log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo chain_ana_step2
    scalar a1 = _b[Tourism5A_dummy]
    scalar sa1 = _se[Tourism5A_dummy]

    di as text "=== Chain Step3: Turnover on Tourism5A_dummy + AnalystAttention ==="
    reghdfe Turnover Tourism5A_dummy AnalystAttention log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo chain_ana_step3
    scalar a2 = _b[Tourism5A_dummy]
    scalar sa2 = _se[Tourism5A_dummy]
    scalar d21 = _b[AnalystAttention]
    scalar sd21 = _se[AnalystAttention]

    di as text "=== Chain Step4: BMR on Tourism5A_dummy + AnalystAttention + Turnover ==="
    reghdfe BMR Tourism5A_dummy AnalystAttention Turnover log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo chain_ana_step4
    scalar b1 = _b[AnalystAttention]
    scalar sb1 = _se[AnalystAttention]
    scalar b2 = _b[Turnover]
    scalar sb2 = _se[Turnover]

    scalar ind1 = a1 * b1
    scalar se1 = sqrt((b1^2) * (sa1^2) + (a1^2) * (sb1^2))

    scalar ind2 = a2 * b2
    scalar se2 = sqrt((b2^2) * (sa2^2) + (a2^2) * (sb2^2))

    scalar ind3 = a1 * d21 * b2
    scalar se3 = sqrt(((d21 * b2)^2) * (sa1^2) + ((a1 * b2)^2) * (sd21^2) + ((a1 * d21)^2) * (sb2^2))

    scalar z1 = .
    scalar p1 = .
    if se1 > 0 {
        scalar z1 = ind1 / se1
        scalar p1 = 2 * normal(-abs(z1))
    }

    scalar z2 = .
    scalar p2 = .
    if se2 > 0 {
        scalar z2 = ind2 / se2
        scalar p2 = 2 * normal(-abs(z2))
    }

    scalar z3 = .
    scalar p3 = .
    if se3 > 0 {
        scalar z3 = ind3 / se3
        scalar p3 = 2 * normal(-abs(z3))
    }

    scalar total_ind = ind1 + ind2 + ind3

    esttab chain_ana_step1 chain_ana_step2 chain_ana_step3 chain_ana_step4 using "`outdir'/chain_mediation_models_analyst.tex", replace ///
        booktabs se star(* 0.10 ** 0.05 *** 0.01) label ///
        keep(Tourism5A_dummy AnalystAttention Turnover) ///
        stats(N r2, labels("Observations" "R-squared")) ///
        mtitles("Step1" "Step2" "Step3" "Step4") ///
        title("Chain Mediation Regression Steps")

    tempname fh_chain
    file open `fh_chain' using "`outdir'/chain_mediation_effects_analyst.tex", write replace text
    file write `fh_chain' "\begin{table}[htbp]" _n
    file write `fh_chain' "\centering" _n
    file write `fh_chain' "\caption{Chain Mediation Indirect Effects Analyst (Sobel Approx.)}" _n
    file write `fh_chain' "\begin{tabular}{lcccc}" _n
    file write `fh_chain' "\toprule" _n
    file write `fh_chain' "Path & Indirect effect & SE & z-stat & p-value \\" _n
    file write `fh_chain' "\midrule" _n

    local ind1_s = string(ind1, "%9.6f")
    local se1_s = string(se1, "%9.6f")
    local z1_s = string(z1, "%9.4f")
    local p1_s = string(p1, "%9.6f")

    local ind2_s = string(ind2, "%9.6f")
    local se2_s = string(se2, "%9.6f")
    local z2_s = string(z2, "%9.4f")
    local p2_s = string(p2, "%9.6f")

    local ind3_s = string(ind3, "%9.6f")
    local se3_s = string(se3, "%9.6f")
    local z3_s = string(z3, "%9.4f")
    local p3_s = string(p3, "%9.6f")

    local total_s = string(total_ind, "%9.6f")

    file write `fh_chain' "X->M1->Y & `ind1_s' & `se1_s' & `z1_s' & `p1_s' \\" _n
    file write `fh_chain' "X->M2->Y & `ind2_s' & `se2_s' & `z2_s' & `p2_s' \\" _n
    file write `fh_chain' "X->M1->M2->Y & `ind3_s' & `se3_s' & `z3_s' & `p3_s' \\" _n
    file write `fh_chain' "\midrule" _n
    file write `fh_chain' "Total indirect & `total_s' &  &  &  \\" _n
    file write `fh_chain' "\bottomrule" _n
    file write `fh_chain' "\end{tabular}" _n
    file write `fh_chain' "\end{table}" _n
    file close `fh_chain'

    di as text "=== Chain Mediation Indirect Effects Analyst (Sobel Approx.) ==="
    di as result "X->M1->Y:                  indirect=" %10.6f ind1 "  se=" %10.6f se1 "  z=" %9.4f z1 "  p=" %10.6f p1
    di as result "X->M2->Y:                  indirect=" %10.6f ind2 "  se=" %10.6f se2 "  z=" %9.4f z2 "  p=" %10.6f p2
    di as result "X->M1->M2->Y:              indirect=" %10.6f ind3 "  se=" %10.6f se3 "  z=" %9.4f z3 "  p=" %10.6f p3
    di as result "Total indirect effect:      " %10.6f total_ind
restore


* ============================================================
* 7) Robustness Checks
* ============================================================

di as text ""
di as text "=================================================="
di as text "Robustness Checks"
di as text "=================================================="

* 7.0 Lagged IV (t-1)
di as text "=== Robustness: Lagged IV (t-1) ==="
by firm_id: gen double Tourism5A_dummy_lag1 = Tourism5A_dummy[_n-1]
by firm_id: gen double Tourism5A_count_lag1 = Tourism5A_count[_n-1]
preserve
    reghdfe BMR Tourism5A_dummy_lag1 log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo bmr_rob_lag
    reghdfe Turnover Tourism5A_dummy_lag1 log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo to_rob_lag
restore

* 7.1 Exclude Municipalities (直辖市: 北京11, 天津12, 上海31, 重庆50)
di as text "=== Robustness: Exclude Municipalities ==="
preserve
    gen prov = substr(CITYCODE, 1, 2)
    drop if prov == "11" | prov == "12" | prov == "31" | prov == "50"
    reghdfe BMR_lead Tourism5A_dummy log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo bmr_rob_muni
    reghdfe Turnover_lead Tourism5A_dummy log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo to_rob_muni
    
    reghdfe BMR_lead Tourism5A_count log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo bmr_count_rob_muni
    reghdfe Turnover_lead Tourism5A_count log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo to_count_rob_muni
restore

* 7.2 Winsorize 1% & 99%
di as text "=== Robustness: Winsorize 1% ==="
preserve
    winsor2 BMR_lead Turnover_lead Tourism5A_count log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, replace cuts(1 99)
    reghdfe BMR_lead Tourism5A_dummy log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo bmr_rob_win
    reghdfe Turnover_lead Tourism5A_dummy log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo to_rob_win
    
    reghdfe BMR_lead Tourism5A_count log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo bmr_count_rob_win
    reghdfe Turnover_lead Tourism5A_count log_assets log_revenue log_shareholders Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop, absorb(firm_id qtr) vce(cluster city_id)
    eststo to_count_rob_win
restore

* 7.4 Reporting
label var Tourism5A_dummy_lag1 "Tourism5A (t-1)"

esttab bmr_rob_lag to_rob_lag bmr_rob_muni to_rob_muni bmr_rob_win to_rob_win ///
    using "output/tex/robustness_results.tex", replace ///
    b(3) t(3) star(* 0.1 ** 0.05 *** 0.01) label booktabs se ///
    keep(Tourism5A_dummy Tourism5A_dummy_lag1) ///
    stats(N r2, labels("N" "R-squared")) ///
    mtitle("BMR (Lag1)" "TO (Lag1)" "BMR (NoMuni)" "TO (NoMuni)" "BMR (Win1)" "TO (Win1)")


di as text ""
di as text "LaTeX tables exported to: `outdir'"
