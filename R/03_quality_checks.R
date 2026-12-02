# =============================================================================
# 03_quality_checks.R
# Data quality checks, driven entirely by the data dictionary, so they work
# on any REDCap project:
#   1. Invalid codes: a value that isn't one of the field's choices
#   2. Out of range: numbers or dates outside the dictionary's min and max
#   3. Missing required fields: blank where the question should be shown
#   4. Branching logic violations: a value where the question should be hidden
#
# It also summarises item non-response ("Don't know", "Refusal", and "Not
# stated") for each question, which isn't an error but is worth knowing.
#
# Outputs (in outputs/):
#   qc_issues.csv        every issue found, one row each
#   qc_summary.csv       counts by check
#   qc_nonresponse.csv   item non-response by question
# =============================================================================

source(here::here("R", "00_functions.R"))

export_typed <- readRDS(here("data", "processed", "export_typed.rds"))
dictionary   <- readRDS(here("data", "processed", "dictionary.rds"))
record_field <- dictionary$field_name[1]   # REDCap's first field is the record ID

issue <- function(df, field, check, detail, value) {
  if (nrow(df) == 0) return(NULL)
  tibble(record_id = df[[record_field]], field = field,
         value = as.character(value), check = check, detail = detail)
}

# Is each row's branching logic met? Fields without logic are always shown.
is_shown <- function(df, logic) {
  if (is.na(logic) || logic == "") return(rep(TRUE, nrow(df)))
  expr  <- rlang::parse_expr(redcap_logic_to_r(logic))
  shown <- rlang::eval_tidy(expr, data = mutate(df, across(everything(), as.character)))
  coalesce(shown, FALSE)
}

issues <- list()

# --- 1. Invalid codes --------------------------------------------------------

categorical <- dictionary |> filter(field_type %in% c("radio", "dropdown", "yesno"))
for (i in seq_len(nrow(categorical))) {
  f     <- categorical$field_name[i]
  codes <- field_choices(categorical[i, ])$code
  bad   <- export_typed |> filter(!is.na(.data[[f]]), !.data[[f]] %in% codes)
  issues[[length(issues) + 1]] <- issue(bad, f, "Invalid code",
                                        "Value is not one of the field's choices", bad[[f]])
}

# --- 2. Out of range ---------------------------------------------------------

range_fields <- dictionary |>
  filter(!is.na(text_validation_min) | !is.na(text_validation_max),
         type %in% c("number", "date"))
for (i in seq_len(nrow(range_fields))) {
  f   <- range_fields$field_name[i]
  typ <- range_fields$type[i]
  to_value <- function(x) {
    if (is.na(x)) return(NA)
    if (x == "today") return(Sys.Date())
    if (typ == "date") as.Date(x) else as.numeric(x)
  }
  mn  <- to_value(range_fields$text_validation_min[i])
  mx  <- to_value(range_fields$text_validation_max[i])
  bad <- export_typed |> filter(!is.na(.data[[f]]) &
                                ((!is.na(mn) & .data[[f]] < mn) | (!is.na(mx) & .data[[f]] > mx)))
  issues[[length(issues) + 1]] <- issue(
    bad, f, "Out of range",
    glue::glue("Allowed range {range_fields$text_validation_min[i]} to {range_fields$text_validation_max[i]}"),
    bad[[f]])
}

# --- 3. Missing required fields ----------------------------------------------

required <- dictionary |> filter(required_field == "y", field_type != "calc")
for (i in seq_len(nrow(required))) {
  f   <- required$field_name[i]
  df  <- export_typed[is_shown(export_typed, required$branching_logic[i]), ]
  bad <- df |> filter(is.na(.data[[f]]))
  issues[[length(issues) + 1]] <- issue(bad, f, "Missing required field",
                                        "Blank, but the question should have been shown", NA)
}

# --- 4. Branching logic violations -------------------------------------------

branching <- dictionary |> filter(!is.na(branching_logic))
for (i in seq_len(nrow(branching))) {
  f     <- branching$field_name[i]
  logic <- branching$branching_logic[i]
  bad   <- export_typed[!is_shown(export_typed, logic) & !is.na(export_typed[[f]]), ]
  issues[[length(issues) + 1]] <- issue(
    bad, f, "Branching logic violation",
    glue::glue("Has a value but should be hidden (shown only if {logic})"), bad[[f]])
}

# --- Item non-response -------------------------------------------------------

nonresponse_labels <- c("Don't know", "Don’t know", "Refusal", "Not stated")
qc_nonresponse <- categorical |>
  select(field_name, field_label, form_name) |>
  mutate(
    answered = map_int(field_name, \(f) sum(!is.na(export_typed[[f]]))),
    nonresponse = map_int(seq_along(field_name), \(i) {
      ch <- field_choices(categorical[i, ])
      sum(export_typed[[field_name[i]]] %in% ch$code[ch$label %in% nonresponse_labels])
    }),
    pct_nonresponse = round(100 * nonresponse / pmax(answered, 1), 1)
  ) |>
  arrange(desc(pct_nonresponse))

# --- Combine and save --------------------------------------------------------

check_order <- c("Invalid code", "Out of range", "Missing required field",
                 "Branching logic violation")

qc_issues <- bind_rows(issues)
if (nrow(qc_issues) == 0) {
  qc_issues <- tibble(record_id = character(), field = character(), value = character(),
                      check = character(), detail = character())
}
qc_issues <- qc_issues |>
  left_join(select(dictionary, field_name, field_label), by = c("field" = "field_name")) |>
  relocate(field_label, .after = field) |>
  arrange(check, field, as.integer(record_id))

qc_summary <- qc_issues |>
  count(check, name = "issues") |>
  right_join(tibble(check = check_order), by = "check") |>
  mutate(issues = coalesce(issues, 0L)) |>
  arrange(match(check, check_order))

dir.create(here("outputs"), showWarnings = FALSE)
write_csv(qc_issues,      here("outputs", "qc_issues.csv"), na = "")
write_csv(qc_summary,     here("outputs", "qc_summary.csv"))
write_csv(qc_nonresponse, here("outputs", "qc_nonresponse.csv"))
saveRDS(qc_issues, here("data", "processed", "qc_issues.rds"))

message("Total issues flagged: ", nrow(qc_issues))
print(qc_summary)
print(count(qc_issues, check, field, sort = TRUE))
