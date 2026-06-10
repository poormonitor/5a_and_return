cd "C:\Users\Johnson\Documents\Code\5a_and_return"

* ============================================================
* Master entry file
* Run analysis modules in sequence after splitting the original
* monolithic script into files under analysis/
* ============================================================

do "analysis/00_setup.do"
do "analysis/01_descriptive.do"
do "analysis/02_bmr_regressions.do"
do "analysis/03_turnover_regressions.do"
do "analysis/04_chain_mediation_attention.do"
do "analysis/05_chain_mediation_analyst.do"
do "analysis/06_robustness_checks.do"
do "analysis/07_event_study.do"
