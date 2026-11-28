#!/usr/bin/env python3
"""Merges translations into the String Catalogs and App Store metadata.

Input:  tools/i18n/translations/<lang>.json  (strings, extra.InfoPlist, extra.AppShortcuts, appstore)
Output: Gumption/Resources/Localizable.xcstrings, InfoPlist.xcstrings, AppShortcuts.xcstrings,
        docs/appstore/<lang>.json

Usage: python3 tools/i18n/merge.py [--check]   (--check only validates, writes nothing)
"""
import json, re, sys, pathlib

ROOT = pathlib.Path(__file__).resolve().parents[2]
RES = ROOT / "Gumption/Resources"
TRANSLATIONS = ROOT / "tools/i18n/translations"
LANGS = ["de", "fr", "es", "it", "pt-BR", "nl", "sv", "da", "nb", "fi", "pl", "cs", "tr", "ja", "ko",
         "zh-Hans", "zh-Hant", "ru", "uk"]
SPEC = re.compile(r"%(?:\d+\$)?(?:#@\w+@|lld|ld|d|@|%)")

def specs(text):
    """Format specifiers without positions, so reordering is allowed."""
    return sorted(re.sub(r"\d+\$", "", s) for s in SPEC.findall(text))

def unit(value):
    return {"stringUnit": {"state": "translated", "value": value}}

def main():
    check_only = "--check" in sys.argv
    catalog_path = RES / "Localizable.xcstrings"
    catalog = json.loads(catalog_path.read_text())
    problems = []
    infoplist = {"sourceLanguage": "en", "strings": {}, "version": "1.0"}
    shortcuts = {"sourceLanguage": "en", "strings": {}, "version": "1.0"}

    for lang in LANGS:
        path = TRANSLATIONS / f"{lang}.json"
        if not path.exists():
            problems.append(f"{lang}: missing {path.name}")
            continue
        data = json.loads(path.read_text())
        strings = data.get("strings", {})
        for key, entry in catalog["strings"].items():
            if entry.get("shouldTranslate") is False:
                continue
            en_loc = entry.get("localizations", {}).get("en", {})
            if key not in strings:
                problems.append(f"{lang}: missing key {key!r}")
                continue
            value = strings[key]
            locs = entry.setdefault("localizations", {})
            if isinstance(value, str):
                english = en_loc.get("stringUnit", {}).get("value", key)
                if "substitutions" not in en_loc and specs(value) != specs(english):
                    problems.append(f"{lang}: specifiers differ in {key!r}: {value!r}")
                locs[lang] = unit(value)
            elif "format" in value:
                subs = {}
                for name, en_sub in en_loc.get("substitutions", {}).items():
                    forms = value["subs"].get(name)
                    if not forms:
                        problems.append(f"{lang}: missing substitution {name} in {key!r}")
                        continue
                    subs[name] = {"argNum": en_sub["argNum"], "formatSpecifier": en_sub["formatSpecifier"],
                                  "variations": {"plural": {c: unit(t) for c, t in forms.items()}}}
                locs[lang] = {"stringUnit": {"state": "translated", "value": value["format"]}, "substitutions": subs}
            else:
                for cat, text in value.items():
                    if specs(text) != specs(key):
                        problems.append(f"{lang}: specifiers differ in plural {cat} of {key!r}: {text!r}")
                locs[lang] = {"variations": {"plural": {c: unit(t) for c, t in value.items()}}}

        for key, text in data.get("extra", {}).get("InfoPlist", {}).items():
            infoplist["strings"].setdefault(key, {"localizations": {}})["localizations"][lang] = unit(text)
        for key, text in data.get("extra", {}).get("AppShortcuts", {}).items():
            if "${applicationName}" not in text:
                problems.append(f"{lang}: shortcut without app name: {text!r}")
            shortcuts["strings"].setdefault(key, {"localizations": {}})["localizations"][lang] = unit(text)

        store = data.get("appstore", {})
        for field, limit in [("name", 30), ("subtitle", 30), ("keywords", 100), ("promotional_text", 170),
                             ("description", 4000)]:
            if len(store.get(field, "")) > limit:
                problems.append(f"{lang}: appstore {field} is {len(store[field])} > {limit}")
        if not check_only and store:
            (ROOT / f"docs/appstore/{lang}.json").write_text(json.dumps(store, ensure_ascii=False, indent=2) + "\n")

    # English sources for Info.plist and shortcuts
    en_store_source = json.loads((ROOT / "tools/i18n/source.json").read_text())["extra"] \
        if (ROOT / "tools/i18n/source.json").exists() else {"InfoPlist": {}, "AppShortcuts": {}}
    for key, text in en_store_source.get("InfoPlist", {}).items():
        infoplist["strings"].setdefault(key, {"localizations": {}})["localizations"]["en"] = unit(text)
    for key in ["CFBundleDisplayName", "CFBundleName"]:
        infoplist["strings"][key] = {"shouldTranslate": False}
    for key, text in en_store_source.get("AppShortcuts", {}).items():
        shortcuts["strings"].setdefault(key, {"localizations": {}})["localizations"]["en"] = unit(text)

    for p in problems:
        print("PROBLEM:", p)
    if check_only:
        print(f"{len(problems)} problems")
        return 1 if problems else 0
    catalog_path.write_text(json.dumps(catalog, ensure_ascii=False, indent=2, sort_keys=True) + "\n")
    (RES / "InfoPlist.xcstrings").write_text(json.dumps(infoplist, ensure_ascii=False, indent=2, sort_keys=True) + "\n")
    (RES / "AppShortcuts.xcstrings").write_text(json.dumps(shortcuts, ensure_ascii=False, indent=2, sort_keys=True) + "\n")
    print(f"merged {len(LANGS)} languages, {len(problems)} problems")
    return 0

if __name__ == "__main__":
    sys.exit(main())
