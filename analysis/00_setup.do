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

cap which bacondecomp
if _rc {
    ssc install bacondecomp, replace
}

cap which did_imputation
if _rc {
    ssc install did_imputation, replace
}

cap which event_plot
if _rc {
    ssc install did_imputation, replace
}

cap which avar
if _rc {
    ssc install avar, replace
}

cap which eventstudyinteract
if _rc {
    ssc install eventstudyinteract, replace
}

* ============================================================
* 1) Load panel data exported from Python
* ============================================================
quietly import delimited using "data/panel_for_stata.csv", clear varnames(1) case(preserve)

capture confirm string variable Accper
if !_rc {
    quietly gen double accper_d = daily(substr(Accper, 1, 10), "YMD")
}
else {
    quietly gen double accper_d = .
    capture confirm numeric variable Accper
    if !_rc {
        quietly replace accper_d = dofc(Accper) if Accper > 1e11
        quietly replace accper_d = Accper if missing(accper_d)
    }
}
format accper_d %td

quietly gen int year_calc = yofd(accper_d)
capture confirm numeric variable year
if _rc {
    quietly gen int year = year_calc
}
else {
    quietly replace year = year_calc if missing(year)
}
quietly drop year_calc

quietly gen int qtr = qofd(accper_d)
format qtr %tq

capture tostring Stkcd, replace format(%06.0f) force
quietly replace Stkcd = trim(Stkcd)

capture tostring CITYCODE, replace format(%04.0f) force
quietly replace CITYCODE = trim(CITYCODE)

capture confirm variable CityInName
if _rc {
    di as error "CityInName variable not found in panel_for_stata.csv."
    di as error "Please regenerate panel data from Python (build_panel_data/export.py) and rerun."
    exit 198
}

capture quietly destring year BMR Turnover Tourism5A_dummy Tourism5A_count Attention AnalystAttention ///
    first_5a_year log_assets log_revenue log_shareholders Top10Share ///
    CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop isCapital SOE isService CityInName, replace force

quietly drop if missing(Stkcd)
quietly drop if missing(CITYCODE)
quietly drop if missing(qtr)
quietly drop if year < 2000

quietly egen long firm_id = group(Stkcd)
quietly egen long city_id = group(CITYCODE)

quietly sort firm_id qtr
quietly xtset firm_id qtr

* ============================================================
* Output settings for LaTeX tables
* ============================================================
cap mkdir "output"
cap mkdir "output/tex"
global OUTDIR "output/tex"

* clear any stored estimates from previous runs
eststo clear

* ============================================================
* 2) Lead dependent variables (equivalent to groupby shift(-1))
* ============================================================
quietly by firm_id: gen double BMR_lead = BMR[_n+1]
quietly by firm_id: gen double Turnover_lead = Turnover[_n+1]

