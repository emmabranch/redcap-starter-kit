# =============================================================================
# 05_map_data.R
# Boundaries for the map page: BC health service delivery areas (HSDAs),
# joined to the estimates from 04_analysis.R.
#
# The BC Data Catalogue publishes Community Health Service Area (CHSA)
# boundaries, which nest inside HSDAs, so the HSDAs are built by dissolving
# the CHSAs. The CCHS public use file combines the Northwest and Northeast
# HSDAs into one area (code 59951), so they are combined here too.
#
# Needs the sf and bcdata packages:
#   install.packages(c("sf", "bcdata", "leaflet"))
#
# Output: outputs/bc_hsda_no_provider.geojson (simplified, small)
# =============================================================================

source(here::here("R", "00_functions.R"))
library(sf)
library(bcdata)

an <- readRDS(here("data", "processed", "analysis.rds"))

# Community Health Service Areas, BC Data Catalogue (same record as the VCH project)
chsa <- bcdc_query_geodata("68f2f577-28a7-46b4-bca9-7e9770f2f357") |> collect()

# Find the HSDA code and name columns (names can differ between versions)
code_col <- str_subset(names(chsa), "SERVICE_DLVR_AREA_CODE|HSDA_CODE")[1]
name_col <- str_subset(names(chsa), "SERVICE_DLVR_AREA_NAME|HSDA_NAME")[1]
stopifnot("Couldn't find the HSDA columns: check names(chsa)" = !is.na(code_col) & !is.na(name_col))

hsda <- chsa |>
  mutate(hsda_code = as.character(.data[[code_col]]),
         # CCHS codes are 599 + the HSDA code; Northwest (51) and Northeast (53)
         # are combined in the public use file
         cchs_code = if_else(hsda_code %in% c("51", "53"), "59951", paste0("599", hsda_code))) |>
  group_by(cchs_code) |>
  summarise(.groups = "drop") |>
  st_make_valid() |>
  st_simplify(dTolerance = 300, preserveTopology = TRUE) |>
  left_join(select(an$by_hsda, cchs_code = code, area = group, estimate, low, high, n2),
            by = "cchs_code") |>
  st_transform(4326)

stopifnot("Some areas didn't match the estimates" = !anyNA(hsda$estimate))

st_write(hsda, here("outputs", "bc_hsda_no_provider.geojson"), delete_dsn = TRUE, quiet = TRUE)
message("Wrote ", nrow(hsda), " areas to outputs/bc_hsda_no_provider.geojson")
