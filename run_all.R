# =============================================================================
# run_all.R
# Runs the pipeline from start to finish:
#   prepare the REDCap import file from the CCHS public use file (only when
#   no REDCap credentials are set), pull and clean, and quality checks.
#   The analysis, report, and website steps are added in the next stage.
# =============================================================================

library(here)

using_api <- nzchar(Sys.getenv("REDCAP_URI")) && nzchar(Sys.getenv("REDCAP_TOKEN"))

if (!using_api) source(here("R", "01_prepare_cchs.R"))
source(here("R", "02_pull_and_clean.R"))
source(here("R", "03_quality_checks.R"))
