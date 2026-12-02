# =============================================================================
# 02_pull_and_clean.R
# Pull and clean the data
#
# 1. Gets the data from the REDCap API, or from the local REDCap-format file.
# 2. Converts each field to the right type, using the data dictionary.
# 3. Replaces codes with labels, also from the dictionary.
#
# Nothing here is specific to the CCHS: field types and labels all come from
# the data dictionary, so the same script works on other REDCap projects.
#
# Outputs (in data/processed/):
#   export_typed.rds  coded values, typed; used by the quality checks
#   respondents.rds   one row per respondent, labelled; used for analysis
#   dictionary.rds    the data dictionary in a tidy form
# =============================================================================

source(here::here("R", "00_functions.R"))

# --- 1. Get the data ---------------------------------------------------------

redcap <- get_redcap_data()
raw    <- redcap$data
dict   <- redcap$dict

# --- 2. Work out each field's type from the dictionary -----------------------

field_types <- dict |>
  transmute(
    field_name,
    form_name,
    type = case_when(
      text_validation_type_or_show_slider_number == "date_ymd"        ~ "date",
      text_validation_type_or_show_slider_number %in%
        c("integer", "number", "number_1dp")                          ~ "number",
      field_type == "calc"                                            ~ "number",
      field_type %in% c("radio", "dropdown", "yesno")                 ~ "categorical",
      TRUE                                                            ~ "text"
    )
  )

fields_of <- function(type_wanted) {
  field_types |>
    filter(type == type_wanted, field_name %in% names(raw)) |>
    pull(field_name)
}

# --- 3. Typed data -----------------------------------------------------------

export_typed <- raw |>
  mutate(
    across(all_of(fields_of("date")),   as.Date),
    across(all_of(fields_of("number")), as.numeric)
  )

# --- 4. Replace codes with labels --------------------------------------------

respondents <- export_typed
categorical <- dict |> filter(field_type %in% c("radio", "dropdown", "yesno"))

for (i in seq_len(nrow(categorical))) {
  f       <- categorical$field_name[i]
  choices <- field_choices(categorical[i, ])
  respondents[[f]] <- factor(respondents[[f]], levels = choices$code,
                             labels = choices$label)
}

# --- 5. Tidy dictionary for later scripts ------------------------------------

dictionary <- dict |>
  left_join(select(field_types, field_name, type), by = "field_name")

# --- 6. Save -----------------------------------------------------------------

dir.create(here("data", "processed"), showWarnings = FALSE)
saveRDS(export_typed, here("data", "processed", "export_typed.rds"))
saveRDS(respondents,  here("data", "processed", "respondents.rds"))
saveRDS(dictionary,   here("data", "processed", "dictionary.rds"))

message("Source: ", redcap$source, "\n",
        "Respondents: ", format(nrow(respondents), big.mark = ","), "\n",
        "Fields: ", ncol(respondents))
