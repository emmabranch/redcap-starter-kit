# =============================================================================
# 04_analysis.R
# No regular health care provider in BC: who and where
#
# Survey estimates from the CCHS 2022 public use file, following Statistics
# Canada's guidance in the 2022 user guide:
#   - estimates use the final weight (FWGT)
#   - variances use the 1,000 bootstrap weights:
#       Var = mean over the bootstrap weights of (bootstrap estimate - estimate)^2
#   - every proportion gets a release category (Table 10.1 of the user guide):
#       A: n2 >= 100 and effective sample size >= 60 (released; the 95% CI is
#          the quality indicator)
#       F: n2 < 50, or effective sample size < 30, or n1 < 10, or a confidence
#          limit outside 0 to 100% (suppressed)
#       E: anything else (released with a quality warning)
#     where n1 and n2 are the unweighted numerator and denominator, and the
#     effective sample size is p(1 - p) / Var(p).
#
# Inputs:  data/processed/export_typed.rds, data/processed/dictionary.rds,
#          data/raw/cchs/cchs_escc_bsw.csv (bootstrap weights)
# Outputs: outputs/analysis_*.csv and data/processed/analysis.rds
#          (summary tables only: no microdata)
# =============================================================================

source(here::here("R", "00_functions.R"))

d    <- readRDS(here("data", "processed", "export_typed.rds"))
dict <- readRDS(here("data", "processed", "dictionary.rds"))

message("Reading the bootstrap weights (about 1 GB, takes a minute)")
bsw <- read_csv(here("data", "raw", "cchs", "cchs_escc_bsw.csv"),
                col_types = cols(ADM_RNO = col_character(), .default = col_double()))
d   <- inner_join(d, bsw, by = c("adm_rno" = "ADM_RNO"))
rm(bsw)

W <- d$FWGT
B <- as.matrix(select(d, starts_with("BSW")))
d <- select(d, -starts_with("BSW"))   # keep only one copy in memory

# Labels for a field's codes, from the dictionary
labels_for <- function(field) {
  field_choices(filter(dict, field_name == field))
}

# --- Weighted proportion with bootstrap variance and release category --------
estimate_prop <- function(in_denominator, in_numerator) {
  m  <- which(in_denominator)
  y  <- as.numeric(in_numerator[m])
  p  <- sum(W[m] * y) / sum(W[m])
  pb <- colSums(B[m, , drop = FALSE] * y) / colSums(B[m, , drop = FALSE])
  v  <- mean((pb - p)^2)
  se <- sqrt(v)
  n2 <- length(m)
  n1 <- sum(y)
  eff <- if (v > 0) p * (1 - p) / v else Inf
  low <- p - 1.96 * se
  high <- p + 1.96 * se
  category <- case_when(
    n2 < 50 | eff < 30 | n1 < 10 | low < 0 | high > 1 | p %in% c(0, 1) ~ "F",
    n2 >= 100 & eff >= 60 ~ "A",
    TRUE ~ "E"
  )
  tibble(estimate = 100 * p, low = 100 * low, high = 100 * high,
         n1 = n1, n2 = n2, effective_n = eff, category = category) |>
    mutate(across(c(estimate, low, high), \(x) if_else(category == "F", NA_real_, x)))
}

# Estimates for every category of a grouping field
by_group <- function(base, outcome, group_field, keep_codes = NULL) {
  lab <- labels_for(group_field)
  if (!is.null(keep_codes)) lab <- filter(lab, code %in% keep_codes)
  map(seq_len(nrow(lab)), \(i) {
    estimate_prop(base & d[[group_field]] %in% lab$code[i], outcome) |>
      mutate(group = lab$label[i], code = lab$code[i], .before = 1)
  }) |> list_rbind()
}

# --- Outcomes ----------------------------------------------------------------
# rhc_05: 1 family doctor, 2 specialist, 3 nurse practitioner, 4 other,
#         5 no regular provider, 9 not stated (excluded from the denominator)
answered_rhc <- d$rhc_05 %in% c("1", "2", "3", "4", "5")
no_provider  <- d$rhc_05 == "5"
np_provider  <- d$rhc_05 == "3"
in_bc        <- d$geogprv == "59"
provinces    <- d$geogprv != "60"    # the 10 provinces (60 = territories, grouped)

# pcndgcra: 1 cost-related non-adherence, 2 none, 9 not stated
answered_crna <- d$pcndgcra %in% c("1", "2")
crna          <- d$pcndgcra == "1"

# --- 1. Provinces and Canada -------------------------------------------------
by_province <- bind_rows(
  by_group(answered_rhc, no_provider, "geogprv"),
  estimate_prop(answered_rhc & provinces, no_provider) |>
    mutate(group = "Canada (10 provinces)", code = "CAN", .before = 1)
)

# --- 2. BC health service delivery areas -------------------------------------
bc_codes <- labels_for("geodghr4") |> filter(str_starts(code, "59")) |> pull(code)
by_hsda <- by_group(answered_rhc & in_bc, no_provider, "geodghr4", bc_codes) |>
  mutate(group = str_remove(group, " HSDA$"))

# --- 3. Who in BC ------------------------------------------------------------
who_fields <- c(Age = "dhhgage", Sex = "dhh_sex", `Household income` = "incdghh",
                `Immigrant status` = "sdcdgimm", `Indigenous identity` = "sdcdvabt",
                `Lives alone` = "dhhdghsz", `Household education` = "eddvh3")
by_who <- imap(who_fields, \(field, name) {
  by_group(answered_rhc & in_bc, no_provider, field) |>
    filter(!group %in% c("Not stated", "Don't know", "Don’t know", "Refusal")) |>
    mutate(characteristic = name, .before = 1)
}) |> list_rbind()

# --- 4. Nurse practitioners and cost-related non-adherence -------------------
other_measures <- bind_rows(
  estimate_prop(answered_rhc & in_bc, np_provider) |>
    mutate(measure = "Nurse practitioner as regular provider", area = "BC"),
  estimate_prop(answered_rhc & provinces, np_provider) |>
    mutate(measure = "Nurse practitioner as regular provider", area = "Canada (10 provinces)"),
  estimate_prop(answered_crna & in_bc, crna) |>
    mutate(measure = "Didn't take medication as prescribed because of cost", area = "BC"),
  estimate_prop(answered_crna & provinces, crna) |>
    mutate(measure = "Didn't take medication as prescribed because of cost", area = "Canada (10 provinces)")
) |> relocate(measure, area)

# --- 5. Adjusted model for BC --------------------------------------------------
# Logistic regression of having no regular provider on age, sex, household
# income, and immigrant status, weighted with FWGT. Confidence intervals come
# from refitting the model with each of the 1,000 bootstrap weights.
model_rows <- which(answered_rhc & in_bc &
                    d$dhh_sex %in% c("1", "2") &
                    d$incdghh %in% as.character(1:5) &
                    d$sdcdgimm %in% c("1", "2"))
md <- d[model_rows, ] |>
  transmute(no_provider = as.numeric(rhc_05 == "5"),
            age = relevel(factor(dhhgage), ref = "5"),
            sex = factor(dhh_sex),
            income = relevel(factor(incdghh), ref = "5"),
            immigrant = factor(sdcdgimm))
fit_with <- function(w) {
  coef(suppressWarnings(glm(no_provider ~ age + sex + income + immigrant,
                            data = md, weights = w / mean(w), family = binomial)))
}
coef_main <- fit_with(W[model_rows])
message("Fitting the model with each bootstrap weight (about a minute)")
coef_boot <- apply(B[model_rows, ], 2, fit_with)
se_boot   <- sqrt(rowMeans((coef_boot - coef_main)^2))

term_labels <- c(
  age1 = "Age 12 to 17 (vs 65 and older)", age2 = "Age 18 to 34", age3 = "Age 35 to 49",
  age4 = "Age 50 to 64", sex2 = "Female (vs male)",
  income1 = "Household income under $20,000 (vs $80,000 or more)",
  income2 = "$20,000 to $39,999", income3 = "$40,000 to $59,999", income4 = "$60,000 to $79,999",
  immigrant2 = "Immigrant or non-permanent resident (vs non-immigrant)")
model_or <- tibble(term = names(coef_main), log_or = coef_main, se = se_boot) |>
  filter(term != "(Intercept)") |>
  transmute(term = term_labels[term],
            odds_ratio = exp(log_or),
            low = exp(log_or - 1.96 * se),
            high = exp(log_or + 1.96 * se))
model_n <- nrow(md)

# --- Save --------------------------------------------------------------------
dir.create(here("outputs"), showWarnings = FALSE)
write_csv(by_province,    here("outputs", "analysis_by_province.csv"))
write_csv(by_hsda,        here("outputs", "analysis_by_hsda.csv"))
write_csv(by_who,         here("outputs", "analysis_by_characteristic.csv"))
write_csv(other_measures, here("outputs", "analysis_other_measures.csv"))
write_csv(model_or,       here("outputs", "analysis_model.csv"))
saveRDS(list(by_province = by_province, by_hsda = by_hsda, by_who = by_who,
             other_measures = other_measures, model_or = model_or, model_n = model_n),
        here("data", "processed", "analysis.rds"))

# --- Checks (paste this output) ----------------------------------------------
print(filter(by_province, code %in% c("59", "35", "48", "24", "CAN")))
print(by_hsda, n = 20)
print(other_measures)
print(model_or)
cat("Model n =", model_n, "\n")
print(count(bind_rows(by_province, by_hsda, by_who), category))
