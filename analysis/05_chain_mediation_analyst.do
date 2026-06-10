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

    esttab chain_ana_step1 chain_ana_step2 chain_ana_step3 chain_ana_step4 using "${OUTDIR}/chain_mediation_models_analyst.tex", replace ///
        booktabs se star(* 0.10 ** 0.05 *** 0.01) label ///
        keep(Tourism5A_dummy AnalystAttention Turnover) ///
        stats(N r2, labels("Observations" "R-squared")) ///
        mtitles("Step1" "Step2" "Step3" "Step4") ///
        title("Chain Mediation Regression Steps")

    tempname fh_chain
    file open `fh_chain' using "${OUTDIR}/chain_mediation_effects_analyst.tex", write replace text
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


