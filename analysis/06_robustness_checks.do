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
di as text "LaTeX tables exported to: ${OUTDIR}"
