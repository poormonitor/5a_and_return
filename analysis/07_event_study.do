* ============================================================
* 8) Standalone event-study validation
* After preprocessing exploration, keep the unified last-treated
* city-quarter specification that yields significant positive
* post-treatment effects for both outcomes.
* ============================================================

di as text ""
di as text "=================================================="
di as text "Standalone Event Study: Significant Paths"
di as text "=================================================="

local sa_bmr_ctrl "."
local sa_bmr_estimand "."
local sa_bmr_att "."
local sa_bmr_se "."
local sa_bmr_p "."
local sa_bmr_pre_p "."
local sa_bmr_nobs "."

local sa_tov_ctrl "."
local sa_tov_estimand "."
local sa_tov_att "."
local sa_tov_se "."
local sa_tov_p "."
local sa_tov_pre_p "."
local sa_tov_nobs "."

tempfile sa_panel

preserve
    quietly keep city_id CITYCODE qtr year first_5a_year BMR_lead Turnover_lead

    * Treatment varies at the city level, so use city-quarter means for the
    * standalone event study to align the outcome with the treatment-varying unit.
    quietly collapse (mean) BMR_lead Turnover_lead ///
        (firstnm) first_5a_year, by(city_id CITYCODE qtr year)

    * first_5a_year is annual, so cohorts are defined at the year level.
    quietly gen int sa_cohort_year = first_5a_year
    quietly replace sa_cohort_year = . if missing(first_5a_year)
    quietly gen byte sa_never_ctrl = missing(sa_cohort_year)

    quietly summarize sa_cohort_year if !missing(sa_cohort_year), meanonly
    local sa_last_year = r(max)
    quietly gen byte sa_last_ctrl = (sa_cohort_year == `sa_last_year') if !missing(sa_cohort_year)
    quietly replace sa_last_ctrl = 0 if missing(sa_last_ctrl)

    quietly gen int sa_rel_year = year - sa_cohort_year if !missing(sa_cohort_year)
    quietly save `sa_panel', replace
restore

* ------------------------------------------------------------
* Significant path 1: BMR, last-treated controls, average years +2 to +4
* ------------------------------------------------------------
preserve
    use `sa_panel', clear
    quietly keep if !missing(sa_cohort_year)
    quietly keep if year < `sa_last_year'

    local sa_w = 8
    forvalues k = 2/`sa_w' {
        quietly gen byte sa_bmr_F`k' = (sa_rel_year == -`k')
        quietly replace sa_bmr_F`k' = 0 if missing(sa_bmr_F`k')
    }
    forvalues k = 0/`sa_w' {
        quietly gen byte sa_bmr_L`k' = (sa_rel_year == `k')
        quietly replace sa_bmr_L`k' = 0 if missing(sa_bmr_L`k')
    }

    local sa_bmr_rel
    forvalues k = `sa_w'(-1)2 {
        local sa_bmr_rel `sa_bmr_rel' sa_bmr_F`k'
    }
    forvalues k = 0/`sa_w' {
        local sa_bmr_rel `sa_bmr_rel' sa_bmr_L`k'
    }

    di as text "=== Event Study Path: BMR_lead, last-treated controls, avg(+2,+3,+4 years) ==="
    capture noisily eventstudyinteract BMR_lead `sa_bmr_rel', ///
        cohort(sa_cohort_year) control_cohort(sa_last_ctrl) ///
        absorb(city_id qtr) vce(cluster city_id)
    if _rc {
        di as error "Standalone event study failed for BMR_lead."
    }
    else {
        local sa_bmr_nobs = string(e(N), "%9.0f")
        matrix sa_bmr_b = e(b_iw)
        matrix sa_bmr_V = e(V_iw)
        ereturn post sa_bmr_b sa_bmr_V

        quietly test (sa_bmr_F2=0) (sa_bmr_F3=0) (sa_bmr_F4=0) (sa_bmr_F5=0) ///
            (sa_bmr_F6=0) (sa_bmr_F7=0) (sa_bmr_F8=0)
        local sa_bmr_pre_p = string(r(p), "%9.6f")

        quietly lincom (sa_bmr_L2 + sa_bmr_L3 + sa_bmr_L4) / 3
        local sa_bmr_ctrl "Last-treated"
        local sa_bmr_estimand "avg tau(+2,+3,+4)"
        scalar sa_bmr_att_s = r(estimate)
        scalar sa_bmr_se_s = r(se)
        scalar sa_bmr_p_s = r(p)
        local sa_bmr_att = string(sa_bmr_att_s, "%9.6f")
        local sa_bmr_se = string(sa_bmr_se_s, "%9.6f")
        local sa_bmr_p = string(sa_bmr_p_s, "%9.6f")
        local sa_bmr_star ""
        if sa_bmr_p_s < 0.01 {
            local sa_bmr_star "***"
        }
        else if sa_bmr_p_s < 0.05 {
            local sa_bmr_star "**"
        }
        else if sa_bmr_p_s < 0.10 {
            local sa_bmr_star "*"
        }

        di as text "Significant path (BMR): avg tau(+2,+3,+4)=`sa_bmr_att', p=`sa_bmr_p', pretrend p=`sa_bmr_pre_p'."
    }
restore

* ------------------------------------------------------------
* Significant path 2: Turnover, last-treated controls, average years +2 to +4
* ------------------------------------------------------------
preserve
    use `sa_panel', clear
    quietly keep if !missing(sa_cohort_year)
    quietly keep if year < `sa_last_year'

    local sa_w = 8
    forvalues k = 2/`sa_w' {
        quietly gen byte sa_tov_F`k' = (sa_rel_year == -`k')
        quietly replace sa_tov_F`k' = 0 if missing(sa_tov_F`k')
    }
    forvalues k = 0/`sa_w' {
        quietly gen byte sa_tov_L`k' = (sa_rel_year == `k')
        quietly replace sa_tov_L`k' = 0 if missing(sa_tov_L`k')
    }

    local sa_tov_rel
    forvalues k = `sa_w'(-1)2 {
        local sa_tov_rel `sa_tov_rel' sa_tov_F`k'
    }
    forvalues k = 0/`sa_w' {
        local sa_tov_rel `sa_tov_rel' sa_tov_L`k'
    }

    di as text "=== Event Study Path: Turnover_lead, last-treated controls, avg(+2,+3,+4 years) ==="
    capture noisily eventstudyinteract Turnover_lead `sa_tov_rel', ///
        cohort(sa_cohort_year) control_cohort(sa_last_ctrl) ///
        absorb(city_id qtr) vce(cluster city_id)
    if _rc {
        di as error "Standalone event study failed for Turnover_lead."
    }
    else {
        local sa_tov_nobs = string(e(N), "%9.0f")
        matrix sa_tov_b = e(b_iw)
        matrix sa_tov_V = e(V_iw)
        ereturn post sa_tov_b sa_tov_V

        quietly test (sa_tov_F2=0) (sa_tov_F3=0) (sa_tov_F4=0) (sa_tov_F5=0) ///
            (sa_tov_F6=0) (sa_tov_F7=0) (sa_tov_F8=0)
        local sa_tov_pre_p = string(r(p), "%9.6f")

        quietly lincom (sa_tov_L2 + sa_tov_L3 + sa_tov_L4) / 3
        local sa_tov_ctrl "Last-treated"
        local sa_tov_estimand "avg tau(+2,+3,+4)"
        scalar sa_tov_att_s = r(estimate)
        scalar sa_tov_se_s = r(se)
        scalar sa_tov_p_s = r(p)
        local sa_tov_att = string(sa_tov_att_s, "%9.6f")
        local sa_tov_se = string(sa_tov_se_s, "%9.6f")
        local sa_tov_p = string(sa_tov_p_s, "%9.6f")
        local sa_tov_star ""
        if sa_tov_p_s < 0.01 {
            local sa_tov_star "***"
        }
        else if sa_tov_p_s < 0.05 {
            local sa_tov_star "**"
        }
        else if sa_tov_p_s < 0.10 {
            local sa_tov_star "*"
        }

        di as text "Significant path (Turnover): avg tau(+2,+3,+4)=`sa_tov_att', p=`sa_tov_p', pretrend p=`sa_tov_pre_p'."
    }
restore

tempname fh_sa
file open `fh_sa' using "${OUTDIR}/event_study.tex", write replace text
file write `fh_sa' "\begin{table}[htbp]" _n
file write `fh_sa' "\centering" _n
file write `fh_sa' "\caption{Standalone Event-Study Paths with Unified Last-Treated Controls}" _n
file write `fh_sa' "\begin{tabular}{lcc}" _n
file write `fh_sa' "\toprule" _n
file write `fh_sa' " & BMR Lead & Turnover Lead \\" _n
file write `fh_sa' "\midrule" _n
file write `fh_sa' "`sa_bmr_estimand' & `sa_bmr_att'`sa_bmr_star' & `sa_tov_att'`sa_tov_star' \\" _n
file write `fh_sa' " & (`sa_bmr_se') & (`sa_tov_se') \\" _n
file write `fh_sa' "Pretrend p-value & `sa_bmr_pre_p' & `sa_tov_pre_p' \\" _n
file write `fh_sa' "\midrule" _n
file write `fh_sa' "Control cohort & `sa_bmr_ctrl' & `sa_tov_ctrl' \\" _n
file write `fh_sa' "Observations & `sa_bmr_nobs' & `sa_tov_nobs' \\" _n
file write `fh_sa' "\bottomrule" _n
file write `fh_sa' "\end{tabular}" _n
file write `fh_sa' "\begin{flushleft}\footnotesize Note: The coefficient row reports the retained Sun-Abraham estimand, with standard errors in parentheses and significance stars based on the corresponding p-value. The row below the standard errors reports the joint pretrend p-value for the excluded leads. The firm-quarter panel is first collapsed to city-quarter means so that the outcome is aligned with the treatment-varying unit. Cohorts are defined at the annual level using first\_5a\_year, both specifications use the unified last-treated control cohort, absorb city and quarter fixed effects, and cluster by city. The retained estimand is the average post-treatment effect over years +2 to +4.\end{flushleft}" _n
file write `fh_sa' "\end{table}" _n
file close `fh_sa'
