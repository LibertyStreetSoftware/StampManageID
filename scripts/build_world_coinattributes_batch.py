#!/usr/bin/env python3
import argparse
import glob
import json
import os
import random
import re
import sqlite3
import unicodedata
import uuid

COUNTRIES = {
    "Andorra": (700, "andorra"),
    "Angola": (800, "angola"),
    "Anjouan": (502, "anjouan"),
    "Antigua & Barbuda": (501, "antigua_barbuda"),
    "Argentina": (900, "argentina"),
    "Armenia": (10, "armenia"),
    "Aruba": (11, "aruba"),
    "Ascension Island": (504, "ascension"),
    "Austria": (13, "austria"),
    "Austria-Hungary": (1220, "austria_hungary"),
}

CUSTOM_MATCHES = {
    "Andorra": {"denier": "1 diner"},
    "Angola": {"10 centimos": "10 centavos"},
    "Austria": {"0.5 schilling": "50 groschen"},
}

FRACTIONAL_UNITS = {
    "cent", "cents", "centime", "centimes", "centimo", "centimos",
    "centavo", "centavos", "centim", "centims", "euro cent", "euro cents",
    "groschen", "groschens", "heller", "fillér", "filler", "kreuzer",
    "krajczar", "krajczár", "luma",
}


def normalized(value):
    value = value.replace("2½", "2.5").replace("½", "0.5").replace("¼", "0.25")
    value = value.replace("&", " and ")
    value = "".join(c for c in unicodedata.normalize("NFKD", value) if not unicodedata.combining(c))
    value = value.lower().replace("’", "'")
    value = re.sub(r"[^a-z0-9.]+", " ", value)
    value = re.sub(r"\b(\d+)\.(\d*?[1-9])0+\b", r"\1.\2", value)
    value = re.sub(r"\b(\d+)\.0+\b", r"\1", value)
    return re.sub(r"\s+", " ", value).strip()


def load_cards(root, slug):
    cards = []
    for path in sorted(glob.glob(os.path.join(root, f"{slug}_[0-9][0-9].json"))):
        with open(path, "r", encoding="utf-8") as handle:
            cards.extend(json.load(handle))
    return cards


def extract_years(date_line):
    parenthetical = re.findall(r"\((\d{4}(?:-\d{4})?)\)", date_line)
    if parenthetical:
        return parenthetical[-1]
    direct = re.search(r"(\d{4}(?:-\d{4})?)", date_line)
    return direct.group(1) if direct else date_line.replace("ND", "").strip() or "Unknown"


def denomination_value(name):
    first = name.split()[0]
    if first == "½":
        number = 0.5
    elif first == "¼":
        number = 0.25
    elif first == "2½":
        number = 2.5
    else:
        try:
            number = float(first)
        except ValueError:
            return 0, 0.0
    unit = normalized(" ".join(name.split()[1:]))
    is_fractional = unit in {normalized(x) for x in FRACTIONAL_UNITS}
    face_value = number / 100 if is_fractional else number
    return int(round(face_value * 1000)), face_value


def type_name(card, title_line, years):
    if " - " in title_line:
        result = title_line.split(" - ", 1)[1].strip()
    else:
        groups = re.findall(r"\(([^()]*)\)", title_line)
        result = groups[-1].strip() if groups else ""
    if result:
        return result
    if card["category"].startswith("Coins › Circulating commemorative"):
        for line in card["details"].splitlines():
            if line.startswith("Coins ›") and ":" in line:
                return line.split(":", 1)[1].strip()
        return f"Commemorative issue - {years}"
    return f"Standard issue - {years}"


def build_candidates(connection, research_root):
    all_candidates = []
    report = {}
    for country, (country_id, slug) in COUNTRIES.items():
        denom_rows = connection.execute(
            "SELECT DenominationName, COALESCE(Aliases, '') FROM Denominations WHERE CountryID=?",
            (country_id,),
        ).fetchall()
        variants = []
        for denomination, aliases in denom_rows:
            for variant in [denomination] + [a.strip() for a in aliases.split(",") if a.strip()]:
                base = normalized(variant)
                forms = {base}
                words = base.split()
                if words:
                    if words[-1].endswith("s"):
                        forms.add(" ".join(words[:-1] + [words[-1][:-1]]))
                    else:
                        forms.add(" ".join(words[:-1] + [words[-1] + "s"]))
                for form in forms:
                    variants.append((len(form), form, denomination))
        variants.sort(reverse=True)
        cards = load_cards(research_root, slug)
        unmatched = []
        country_candidates = []
        custom_matches = CUSTOM_MATCHES.get(country, {})
        for card in cards:
            lines = [line.strip() for line in card.get("title", "").splitlines() if line.strip()]
            if not lines:
                continue
            title_line = lines[0]
            title_normalized = normalized(title_line)
            match = None
            for prefix, denomination in custom_matches.items():
                if title_normalized == prefix or title_normalized.startswith(prefix + " "):
                    match = denomination
                    break
            for _, variant, denomination in variants:
                if match is not None:
                    break
                if title_normalized == variant or title_normalized.startswith(variant + " "):
                    match = denomination
                    break
            if match is None:
                unmatched.append(title_line)
                continue
            years = extract_years(lines[1] if len(lines) > 1 else "")
            coin_type = type_name(card, title_line, years)
            denom_weight, face_value = denomination_value(match)
            country_candidates.append({
                "country": country,
                "country_id": country_id,
                "denomination": match,
                "type": coin_type,
                "years": years,
                "denom_weight": denom_weight,
                "face_value": face_value,
                "source": card.get("href"),
            })
        exact = {}
        for candidate in country_candidates:
            key = (candidate["denomination"].casefold(), candidate["type"].casefold(), candidate["years"])
            exact.setdefault(key, candidate)
        country_candidates = list(exact.values())
        repeated = {}
        for candidate in country_candidates:
            key = (candidate["denomination"].casefold(), candidate["type"].casefold())
            repeated.setdefault(key, set()).add(candidate["years"])
        for candidate in country_candidates:
            key = (candidate["denomination"].casefold(), candidate["type"].casefold())
            if len(repeated[key]) > 1:
                candidate["type"] = f'{candidate["type"]} - {candidate["years"]}'
        report[country] = {
            "catalogue_entries": len(cards),
            "matched_candidates": len(country_candidates),
            "unmatched_titles": sorted(set(unmatched)),
        }
        all_candidates.extend(country_candidates)
    return all_candidates, report


def insert_candidates(connection, candidates):
    inserted = {country: 0 for country in COUNTRIES}
    skipped_existing = {country: 0 for country in COUNTRIES}
    existing_ids = {row[0] for row in connection.execute("SELECT TypeID FROM COINATTRIBUTES")}
    for candidate in candidates:
        exists = connection.execute(
            """SELECT 1 FROM COINATTRIBUTES
               WHERE CountryID=?
                 AND lower(trim(Denomination))=lower(trim(?))
                 AND lower(trim(Type))=lower(trim(?)) LIMIT 1""",
            (candidate["country_id"], candidate["denomination"], candidate["type"]),
        ).fetchone()
        if exists:
            skipped_existing[candidate["country"]] += 1
            continue
        type_id = random.randint(1, 2_000_000_000)
        while type_id in existing_ids:
            type_id = random.randint(1, 2_000_000_000)
        existing_ids.add(type_id)
        order_match = re.search(r"\d{4}", candidate["years"])
        order_value = int(order_match.group()) if order_match else 0
        connection.execute(
            """INSERT INTO COINATTRIBUTES
               (TypeID,AddedByUser,Country,Denomination,Type,TypeYears,
                DenomWeight,"Order",Created,LastModified,FaceValue,CountryID,guidID)
               VALUES (?,1,?,?,?,?,?,?,strftime('%Y-%m-%d %H:%M:%S','now'),
                       strftime('%Y-%m-%d %H:%M:%S','now'),?,?,?)""",
            (
                type_id, candidate["country"], candidate["denomination"], candidate["type"],
                candidate["years"], candidate["denom_weight"], order_value,
                candidate["face_value"], candidate["country_id"], str(uuid.uuid4()),
            ),
        )
        inserted[candidate["country"]] += 1
    return inserted, skipped_existing


def main():
    global COUNTRIES, CUSTOM_MATCHES
    parser = argparse.ArgumentParser()
    parser.add_argument("--db", required=True)
    parser.add_argument("--research-root", required=True)
    parser.add_argument("--report", required=True)
    parser.add_argument("--config")
    args = parser.parse_args()
    if args.config:
        with open(args.config, "r", encoding="utf-8") as handle:
            config = json.load(handle)
        COUNTRIES = {
            name: (values["country_id"], values["slug"])
            for name, values in config["countries"].items()
        }
        CUSTOM_MATCHES = config.get("custom_matches", {})
    connection = sqlite3.connect(args.db)
    try:
        candidates, report = build_candidates(connection, args.research_root)
        connection.execute("BEGIN IMMEDIATE")
        inserted, skipped_existing = insert_candidates(connection, candidates)
        connection.commit()
        report["summary"] = {
            "candidate_count": len(candidates),
            "inserted": inserted,
            "skipped_existing": skipped_existing,
        }
        with open(args.report, "w", encoding="utf-8") as handle:
            json.dump(report, handle, ensure_ascii=False, indent=2)
    except Exception:
        connection.rollback()
        raise
    finally:
        connection.close()


if __name__ == "__main__":
    main()
