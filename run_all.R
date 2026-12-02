# =============================================================================
# run_all.R
# Runs the whole pipeline from start to finish:
#   1. Prepare the REDCap import file from the CCHS public use file (skipped
#      when REDCap credentials are set and the data are pulled from the API)
#   2. Pull and clean, using the data dictionary
#   3. Quality checks
#   4. Survey analysis with bootstrap weights, and boundaries for the map
#   5. Render the report, then the website (which copies the report in) to
#      docs/ for GitHub Pages
# =============================================================================

library(here)

using_api <- nzchar(Sys.getenv("REDCAP_URI")) && nzchar(Sys.getenv("REDCAP_TOKEN"))

if (!using_api) source(here("R", "01_prepare_cchs.R"))
source(here("R", "02_pull_and_clean.R"))
source(here("R", "03_quality_checks.R"))
source(here("R", "04_analysis.R"))
source(here("R", "05_map_data.R"))

quarto::quarto_render(here("report", "cchs_report.qmd"))
quarto::quarto_render(here())

message("Done. Report saved to report/index.html, and the website to docs/")
