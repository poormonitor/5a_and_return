* ============================================================
* 2.1 Descriptive statistics (moved from Python)
* ============================================================
estpost summarize BMR Turnover BMR_lead Turnover_lead Tourism5A_dummy Tourism5A_count ///
    Attention AnalystAttention log_assets log_revenue log_shareholders ///
    Top10Share CurrentLiabRatio FinancialLeverage log_city_gdp log_city_pop ///
    isCapital SOE isService CityInName

esttab . using "${OUTDIR}/describe.tex", replace ///
    cells("count(fmt(0)) mean(fmt(4)) sd(fmt(4)) min(fmt(4)) max(fmt(4))") ///
    noobs nonumber nomtitle booktabs ///
    title("Descriptive Statistics")

