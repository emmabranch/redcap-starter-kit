# =============================================================================
# 01_prepare_cchs.R
# Turn the CCHS 2022 public use microdata file into a REDCap import file.
#
# The data dictionary (data-dictionary/cchs_2022_data_dictionary.csv) was
# built from Statistics Canada's own data dictionary; see
# tools/build_cchs_dictionary.py. This script:
#   1. Reads the dictionary's fields from the public use file.
#   2. Renames them to lower case, as REDCap needs.
#   3. Blanks "valid skip" codes (6, 96, 996, and so on). In REDCap, a
#      question that wasn't asked is simply empty. Any other code is kept as
#      it is, so the quality checks can catch anything unexpected.
#
# Input:  data/raw/cchs/pumf_cchs.csv (download it as described in the README)
# Output: data/raw/cchs_redcap_import.csv, ready to import into a REDCap
#         project built from the dictionary
# =============================================================================

source(here::here("R", "00_functions.R"))

dict   <- read_dictionary_csv(here("data-dictionary", "cchs_2022_data_dictionary.csv"))
fields <- dict$field_name

pumf <- read_csv(here("data", "raw", "cchs", "pumf_cchs.csv"),
                 col_select = all_of(toupper(fields)),
                 col_types = cols(.default = col_character())) |>
  rename_with(tolower)

valid_skip_codes <- c("6", "96", "996", "9996", "99996")

categorical <- dict |> filter(field_type %in% c("radio", "dropdown"))
for (i in seq_len(nrow(categorical))) {
  f     <- categorical$field_name[i]
  codes <- field_choices(categorical[i, ])$code
  skip  <- pumf[[f]] %in% valid_skip_codes & !pumf[[f]] %in% codes
  pumf[[f]][skip] <- NA
}

write_csv(pumf, here("data", "raw", "cchs_redcap_import.csv"), na = "")

message("Wrote ", format(nrow(pumf), big.mark = ","), " records and ",
        ncol(pumf), " fields to data/raw/cchs_redcap_import.csv")
