# REDCap starter kit

[![Monthly build check](https://github.com/emmabranch/redcap-starter-kit/actions/workflows/monthly-check.yml/badge.svg)](https://github.com/emmabranch/redcap-starter-kit/actions/workflows/monthly-check.yml)

A reusable REDCap pipeline, shown from start to finish on real survey data: build the REDCap project from the survey's documentation, pull and clean the data using the data dictionary, run quality checks, analyze it with proper survey methods, and produce a report.

**Live site:** https://emmabranch.github.io/redcap-starter-kit/ · **More projects:** [github.com/emmabranch](https://github.com/emmabranch)

![Preview of the report](images/report-preview.png)

The example uses the **Canadian Community Health Survey (CCHS) 2022** public use microdata file from Statistics Canada, and asks: **who in BC has no regular health care provider, and where?**

## What it does

1. **Builds a REDCap data dictionary from Statistics Canada's codebook** (`tools/build_cchs_dictionary.py`): 32 fields in six instruments, with the survey's question wording, answer codes, missing-value codes, and branching logic translated from each question's "universe".
2. **Converts the survey file into a REDCap import file** (`R/01_prepare_cchs.R`), blanking "valid skip" codes.
3. **Pulls the data** from the REDCap API with [REDCapR](https://ouhscbbmc.github.io/REDCapR/), or from the local file when no credentials are set (`R/02_pull_and_clean.R`).
4. **Cleans it using the data dictionary**: field types and labels come from the dictionary, so the same code works on other REDCap projects.
5. **Runs four dictionary-driven quality checks** (invalid codes, out of range, missing required fields, branching logic violations) and summarizes item non-response (`R/03_quality_checks.R`).
6. **Analyzes it with survey methods** (`R/04_analysis.R`): estimates weighted with the final weight, 95% confidence intervals from the 1,000 bootstrap weights, Statistics Canada's release rules for the 2022 CCHS (Table 10.1 of the user guide), and a weighted logistic regression for BC with bootstrap confidence intervals.
7. **Renders a Quarto report** (`report/cchs_report.qmd`) and a plain-language summary page with an interactive map of BC's health service delivery areas (`summary.qmd`).

## Results in brief

- In 2022, about 17% of British Columbians aged 12 and older had no regular health care provider, compared with 14% across the 10 provinces. The Canada estimate is consistent with Statistics Canada's published figure.
- Within BC, the share was highest in South Vancouver Island (about 31%).
- After adjusting for the other factors, adults aged 18 to 34, men, and lower-income households were more likely to have no regular provider. Immigrant status showed no clear difference.
- The quality checks found 32 adults with no BMI category although the documentation says the variable applies to all adults. This has been raised with Statistics Canada.

The report has the full results, with confidence intervals.

## Data and licences

- **Data:** Statistics Canada, Canadian Community Health Survey, 2022, Public Use Microdata File (82M0013X), with the bootstrap weights file. Used under the [Statistics Canada Open Licence](https://www.statcan.gc.ca/en/reference/licence). Adapted from Statistics Canada. This does not constitute an endorsement by Statistics Canada of this product.
- The survey files are large and aren't stored in this repository; see How to reproduce. Only summary tables are published.
- **Boundaries:** BC Ministry of Health, Community Health Service Area boundaries, BC Data Catalogue (Open Government Licence – British Columbia), combined into health service delivery areas.
- **Code:** MIT licence (see [`LICENSE`](LICENSE)).

## Repository structure

```
redcap-starter-kit/
├── tools/
│   └── build_cchs_dictionary.py  Builds the REDCap data dictionary from the CCHS codebook
├── data-dictionary/              The REDCap data dictionary
├── data/raw/cchs/                The CCHS files (not committed; download them)
├── R/
│   ├── 00_functions.R            Shared helpers (dictionary parsing, branching logic, data access)
│   ├── 01_prepare_cchs.R         Converts the survey file into a REDCap import file
│   ├── 02_pull_and_clean.R       Pulls and cleans the data
│   ├── 03_quality_checks.R       Runs the quality checks
│   ├── 04_analysis.R             Survey analysis with bootstrap weights
│   └── 05_map_data.R             BC health service delivery area boundaries for the map
├── report/                       Quarto report (renders on its own to report/index.html)
├── outputs/                      Quality check results and analysis tables (CSV)
├── docs/                         Published website for GitHub Pages
├── index.qmd, summary.qmd, how-it-works.qmd, about.qmd   Website pages
└── run_all.R                     Runs everything in order
```

## How to reproduce

You need R (4.3 or later), [Quarto](https://quarto.org/), and these packages:

```r
install.packages(c("tidyverse", "REDCapR", "here", "gt", "glue", "scales", "quarto",
                   "sf", "bcdata", "leaflet"))
```

1. Download the **CCHS 2022 public use microdata file** (CSV) from Statistics Canada (catalogue number 82M0013X), and unzip the data files (`pumf_cchs.csv` and `cchs_escc_bsw.csv`) and the `Documentation` folder into `data/raw/cchs/`.
2. Open `redcap-starter-kit.Rproj` in RStudio and run `source("run_all.R")`.

To rebuild the data dictionary (for example, for another survey year), convert the codebook to text and run the helper:

```bash
pdftotext -layout data/raw/cchs/Documentation/CCHS_2022_DataDictionary_Freqs.pdf dd.txt
python3 tools/build_cchs_dictionary.py dd.txt data-dictionary/cchs_2022_data_dictionary.csv
```

### Using it with your own REDCap project

1. Ask your REDCap administrator for API access to the project, and generate a token.
2. Create a file called `.Renviron` in the project folder (it's already excluded from Git) containing:

   ```
   REDCAP_URI=https://your-institution.ca/redcap/api/
   REDCAP_TOKEN=your-token-here
   ```

3. Restart R and run `source("run_all.R")`. The preparation step is skipped and the data are pulled live.

The cleaning and quality checks work on any project. The analysis and report are specific to this question.

**Never commit an API token, and never publish a report built from identifiable participant data.**

## Limitations

- The CCHS is self-reported and cross-sectional, and these are 2022 data.
- The survey doesn't cover people living on reserves, so the results don't describe First Nations communities on reserve.
- The branching logic translator handles `=`, `<>`, `<`, `>`, `and`, `or`, and brackets, for fields in a single event. Checkbox fields, repeating instruments, and longitudinal projects aren't covered by this example.

## About me

I'm Emma Branch, an epidemiologist and data analyst in British Columbia, and a PhD candidate in Population and Public Health at the University of British Columbia. I've spent about 10 years working with health research data, including registry analytics, REDCap database design, data governance, and performance measurement. I mostly work in R, SAS, and SQL, and build reports and tools with Quarto, Shiny, leaflet, and Power BI. Lately I've been applying the same habits to environmental and ocean data, mostly because I like maps and fish.

[More projects](https://github.com/emmabranch) · [LinkedIn](https://www.linkedin.com/in/embranch/) · emma.branch@gmail.com
