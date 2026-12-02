"""
Build a REDCap data dictionary for the CCHS 2022 public use microdata file,
from Statistics Canada's own data dictionary (CCHS_2022_DataDictionary_Freqs.pdf).

One-off helper, run once when the dictionary is (re)built:
    pdftotext -layout CCHS_2022_DataDictionary_Freqs.pdf dd.txt
    python3 tools/build_cchs_dictionary.py dd.txt data-dictionary/cchs_2022_data_dictionary.csv

What it does, for each selected variable:
  - field name: the Statistics Canada name in lower case (REDCap needs lower case)
  - label: the question text, or the concept when there is no question
  - choices: the answer categories and codes. "Valid skip" is left out, because
    in REDCap a skipped question is simply blank; "Don't know", "Refusal", and
    "Not stated" are kept as choices, as they would be on the real questionnaire
  - branching logic: translated from the variable's "universe" where possible
    (inclusion flags, age groups, province); anything it can't translate is
    recorded in the field annotation instead of being guessed
"""
import csv, re, sys

# ---- Variables to include, grouped into REDCap instruments (forms) ----------
FORMS = {
    "survey_admin":       ["adm_rno", "geogprv", "geodghr4", "dogen", "doccc", "dorhc", "dopcn", "wts_m"],
    "demographics":       ["dhhgage", "dhh_sex", "dhhdghsz", "eddvh3", "sdcdgimm", "sdcdvabt", "sdcdvfla"],
    "general_health":     ["gen_01", "gen_05", "gen_10", "gen_20", "hwtdgisw"],
    "chronic_conditions": ["ccc_05", "ccc_80", "ccc_90", "ccc_135", "cccdgskl", "cccdgcar"],
    "health_care_access": ["rhc_05", "pcn_05", "pcndgcra"],
    "income":             ["incdghh", "incdgrca", "incdgrpr"],
}

# DHHGAGE groups: 1 = 12 to 17, 2 = 18 to 34, 3 = 35 to 49, 4 = 50 to 64, 5 = 65+
AGE_LOGIC = {
    "aged 18 and older": "[dhhgage] <> '1'",
    "aged 12 to 17":     "[dhhgage] = '1'",
    "aged 35 and older": "([dhhgage] = '3' or [dhhgage] = '4' or [dhhgage] = '5')",
}
SKIP_LABELS = {"valid skip"}
NOISE = re.compile(r"^(Page \d|Totals may not|\s*CCHS 2022|\s*PUMF\s*$|\s*September 2025|\s*Answer Categories)")
CAT_LINE = re.compile(r"^\s*(.+?)\s{2,}(\d+)\s{2,}[\d,]+\s+[\d,]+\s+[\d.]+\s*$")


def parse(text):
    """Return {VARNAME: {concept, question, universe, cats: [(label, code)]}}."""
    out = {}
    for block in re.split(r"\n(?= Variable Name:)", text)[1:]:
        name = re.match(r" Variable Name:\s+(\S+)", block).group(1)
        get = lambda key: (re.search(r"\n " + key + r":[ \t]*(.*)", block) or [None, ""])[1].strip()
        cats, in_cats = [], False
        for line in block.split("\n"):
            if line.strip().startswith("Answer Categories"):
                in_cats = True
                continue
            if not in_cats or not line.strip() or NOISE.match(line):
                continue
            if re.match(r"^\s*Total\s", line):
                break
            m = CAT_LINE.match(line)
            if m:
                cats.append([m.group(1).strip(), m.group(2)])
            elif cats and not re.search(r"\d{2,}", line):
                cats[-1][0] += " " + line.strip()      # label wrapped onto the next line
        out[name] = dict(concept=get("Concept"), question=get("Question Text"),
                         universe=get("Universe"), cats=cats)
    return out


def branching(universe, available):
    """Translate a Statistics Canada universe into REDCap branching logic."""
    if not universe or universe.lower().startswith("all respondents"):
        return "", ""
    parts, untranslated = [], []
    u = universe.rstrip(".")
    for phrase, logic in AGE_LOGIC.items():
        if phrase in u:
            parts.append(logic)
            u = u.replace(phrase, "")
    for var, op, val in re.findall(r"\b([A-Z][A-Z0-9_]+)\s*(=|<)\s*(\d+)\b", u):
        if var.lower() in available:
            parts.append(f"[{var.lower()}] {op} '{val}'" if op == "=" else f"[{var.lower()}] < {val}")
        else:
            untranslated.append(f"{var} {op} {val}")
    if re.search(r"\(\d+,\s*\d+\)", u) or "documentation" in u.lower():
        untranslated.append(universe)
    note = ("Universe not fully translated: " + "; ".join(untranslated)) if untranslated else ""
    return " and ".join(parts), note


def main(src, dest):
    meta = parse(open(src, encoding="utf-8").read())
    available = {v for vs in FORMS.values() for v in vs}
    header = ["Variable / Field Name", "Form Name", "Section Header", "Field Type", "Field Label",
              "Choices, Calculations, OR Slider Labels", "Field Note",
              "Text Validation Type OR Show Slider Number", "Text Validation Min", "Text Validation Max",
              "Identifier?", "Branching Logic (Show field only if...)", "Required Field?",
              "Custom Alignment", "Question Number (surveys only)", "Matrix Group Name",
              "Matrix Ranking?", "Field Annotation"]
    rows = []
    for form, fields in FORMS.items():
        for field in fields:
            m = meta[field.upper()]
            label = m["question"] or m["concept"]
            note = m["concept"] if m["question"] else ""
            logic, logic_note = branching(m["universe"], available)
            annotation = f"CCHS 2022 variable {field.upper()}. Universe: {m['universe']}"
            if logic_note:
                annotation += f" {logic_note}"
            row = dict.fromkeys(header, "")
            row.update({"Variable / Field Name": field, "Form Name": form, "Field Label": label,
                        "Field Note": note, "Branching Logic (Show field only if...)": logic,
                        "Field Annotation": annotation})
            # Every answerable question is required (a respondent's answer, or a
            # "Don't know", "Refusal", or "Not stated" code, should be there
            # whenever the question is shown). Derived variables whose rules
            # couldn't be translated aren't, so blanks there aren't flagged.
            if field not in ("adm_rno", "wts_m") and not logic_note:
                row["Required Field?"] = "y"
            if field == "adm_rno":
                row.update({"Field Type": "text", "Field Label": "Record number (sequential)"})
            elif field == "wts_m":
                row.update({"Field Type": "text", "Text Validation Type OR Show Slider Number": "number",
                            "Field Label": "Survey weight (master)"})
            else:
                cats = [(l, c) for l, c in m["cats"] if l.strip().lower() not in SKIP_LABELS]
                row["Field Type"] = "dropdown" if len(cats) > 12 else "radio"
                row["Choices, Calculations, OR Slider Labels"] = " | ".join(f"{c}, {l}" for l, c in cats)
            rows.append(row)
    with open(dest, "w", newline="", encoding="utf-8") as fh:
        w = csv.DictWriter(fh, fieldnames=header)
        w.writeheader()
        w.writerows(rows)
    print(f"Wrote {len(rows)} fields to {dest}")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
