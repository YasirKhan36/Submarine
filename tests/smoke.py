"""Drive Submarine's command line against a throwaway sea file and check where things land."""

import json
import os
import stat
import subprocess
import sys
from calendar import isleap
from datetime import date, datetime, timedelta, timezone
from pathlib import Path
from tempfile import TemporaryDirectory


def local_due_dt(row):
    return datetime.fromisoformat(row["due"].replace("Z", "+00:00")).astimezone()


def run(executable, home, *args):
    env = dict(os.environ, SUBMARINE_HOME=str(home))
    return subprocess.run([executable, *args], capture_output=True, text=True, timeout=30, env=env)


def listing(executable, home):
    result = run(executable, home, "--list", "--json")
    assert result.returncode == 0, result.stdout + result.stderr
    return {row["title"]: row for row in json.loads(result.stdout)}


def main(executable, home):
    result = run(executable, home, "--list")
    assert result.returncode == 0 and "The sea is empty." in result.stdout, result.stdout
    print("PASS: an empty sea lists cleanly")

    # A failed sidecar write must not commit the sea; retry creates one item.
    failure_home = home / "failed-capture"
    failure_home.mkdir()
    (failure_home / "descriptions.json").mkdir()
    result = run(executable, failure_home, "--add", "X: y")
    assert result.returncode != 0, result.stdout + result.stderr
    empty = run(executable, failure_home, "--list")
    assert empty.returncode == 0 and "The sea is empty." in empty.stdout, empty.stdout + empty.stderr
    check = run(executable, failure_home, "--check")
    assert check.returncode == 0 and "0" in check.stdout, check.stdout + check.stderr
    (failure_home / "descriptions.json").rmdir()
    assert run(executable, failure_home, "--add", "X: y").returncode == 0
    retry = listing(executable, failure_home)
    assert len(retry) == 1 and retry["X"]["description"] == "y", retry
    print("PASS: failed description write leaves no task; retry saves exactly one")

    # A failed sea write after the description is written rolls the description back; retry saves one item.
    sea_failure_home = home / "failed-sea-write"
    sea_failure_home.mkdir()
    sea_path = sea_failure_home / "sea.json"
    sea_path.write_text('{"version":2,"things":[],"gone":[]}\n', encoding="utf-8")
    os.chflags(sea_path, stat.UF_IMMUTABLE)
    try:
        failed_sea = run(executable, sea_failure_home, "--add", "Y: keep me")
        assert failed_sea.returncode != 0, failed_sea.stdout + failed_sea.stderr
        assert not (sea_failure_home / "descriptions.json").exists(), "A refused sea write must roll its description back"
    finally:
        os.chflags(sea_path, 0)
    empty_after_fail = run(executable, sea_failure_home, "--list")
    assert empty_after_fail.returncode == 0 and "The sea is empty." in empty_after_fail.stdout, empty_after_fail.stdout
    assert run(executable, sea_failure_home, "--add", "Y: keep me").returncode == 0
    retry_sea = listing(executable, sea_failure_home)
    assert len(retry_sea) == 1 and retry_sea["Y"]["description"] == "keep me", retry_sea
    pruned_descriptions = json.loads((sea_failure_home / "descriptions.json").read_text(encoding="utf-8"))
    assert list(pruned_descriptions.keys()) == [retry_sea["Y"]["id"]], pruned_descriptions
    print("PASS: failed sea write rolls back its description and retry saves one item")

    parse_home = home / "capture-parse"
    parse_home.mkdir()
    for value in ("Call the bank: ask about the fee due fri", "Dentist due fri: bring insurance card", "Re: budget numbers for Q3", "Pick up Anne - Marie from school"):
        result = run(executable, parse_home, "--add", value)
        assert result.returncode == 0, result.stdout + result.stderr
    parsed = listing(executable, parse_home)
    assert parsed["Call the bank"]["description"] == "ask about the fee" and parsed["Call the bank"].get("due"), parsed
    assert parsed["Dentist"]["description"] == "bring insurance card" and parsed["Dentist"].get("due"), parsed
    assert "Re: budget numbers for Q3" in parsed and not parsed["Re: budget numbers for Q3"].get("due"), parsed
    assert "Pick up Anne - Marie from school" in parsed and not parsed["Pick up Anne - Marie from school"].get("due"), parsed
    print("PASS: capture title, description and date parsing preserves all four examples")

    assert run(executable, home, "--add", "Call mum", "--surface").returncode == 0
    assert run(executable, home, "--add", "Rent due tomorrow").returncode == 0
    assert run(executable, home, "--add", "Tax return in 6w", "--early", "7").returncode == 0
    assert run(executable, home, "--add", "Write a novel", "--idea", "--lift", "1").returncode == 0
    assert run(executable, home, "--add", "~ Tiny FM synth", "--lift", "5").returncode == 0
    rows = listing(executable, home)

    assert rows["Call mum"]["up"] and rows["Call mum"]["pinned"], rows["Call mum"]
    print("PASS: --surface holds a task in Daylight")

    assert run(executable, home, "--add", "Fix the tap: the washer is worn, buy a 1/2in one due fri").returncode == 0
    rows = listing(executable, home)
    assert rows["Fix the tap"]["description"] == "the washer is worn, buy a 1/2in one", rows["Fix the tap"]
    assert rows["Fix the tap"].get("due") and "notes" not in rows["Fix the tap"], rows["Fix the tap"]
    sea_file = json.loads((home / "sea.json").read_text())
    assert all("description" not in t for t in sea_file["things"]), "descriptions must stay out of sea.json for v1.0.0 writers"
    run(executable, home, "--drift", "Fix the tap")
    print("PASS: 'Title: description' keeps the title short; the description lives beside the sea file")

    assert rows["Rent"]["up"] and rows["Rent"]["zone"] == "Surface" and "due" in rows["Rent"], rows["Rent"]
    assert "due tomorrow" in rows["Rent"]["where"], rows["Rent"]
    assert rows["Rent"].get("raining") is True, rows["Rent"]
    assert rows["Rent"].get("hasTime") is False, rows["Rent"]
    rent_due = local_due_dt(rows["Rent"])
    today = datetime.now().astimezone().date()
    assert rent_due.date() == today + timedelta(days=1) and rent_due.hour == 17 and rent_due.minute == 0, rent_due
    print("PASS: 'due tomorrow' is parsed out of the title, stored at 17:00 local for timezone safety, rains at any hour, and always says 'due tomorrow'")

    # Optional clock time + sub-day lead time via deadlines.json sidecar (keeps sea.json clean for v1.0.0 writers)
    assert run(executable, home, "--add", "Call dentist due tomorrow 3pm", "--early", "2h").returncode == 0
    bad_early = run(executable, home, "--add", "Bad early due tomorrow", "--early", "nonsense")
    assert bad_early.returncode == 2 and "Invalid --early" in bad_early.stdout, bad_early
    for huge in ("9223372036854775807", "1317624576693539401w", "153722867280912931h", "3651"):
        too_far = run(executable, home, "--add", "Overflow due in 2h", "--early", huge)
        assert too_far.returncode == 2 and "too far ahead" in too_far.stdout, too_far
    assert "Overflow" not in listing(executable, home), "a refused --early must not save the task"
    assert run(executable, home, "--add", "Pack bags due in 2w", "--early", "2d").returncode == 0
    assert run(executable, home, "--add", "Check oven due tomorrow 4pm", "--early", "90min").returncode == 0
    rows = listing(executable, home)
    dentist = rows["Call dentist"]
    dentist_due = local_due_dt(dentist)
    assert dentist["hasTime"] is True and dentist.get("leadMinutes") == 120, dentist
    assert dentist_due.date() == today + timedelta(days=1) and dentist_due.hour == 15 and dentist_due.minute == 0, dentist_due
    assert not dentist["up"], dentist
    assert rows["Pack bags"].get("earlyDays") == 2, rows["Pack bags"]
    assert rows["Check oven"].get("leadMinutes") == 90, rows["Check oven"]
    run(executable, home, "--drift", "Pack bags")
    run(executable, home, "--drift", "Check oven")
    sea_file = json.loads((home / "sea.json").read_text())
    assert all("hasTime" not in t and "leadMinutes" not in t for t in sea_file["things"]), "deadline metadata must stay in deadlines.json"
    assert (home / "deadlines.json").exists(), "timed deadline must write deadlines.json sidecar"
    run(executable, home, "--drift", "Call dentist")
    print("PASS: timed deadline ('due tomorrow 3pm --early 2h') stores clock time and sub-day lead in deadlines.json")

    tax = rows["Tax return"]
    assert not tax["up"] and 30 <= tax["surfacesInDays"] <= 37 and tax["earlyDays"] == 7, tax
    print("PASS: a deadline 6 weeks out with 7 days' lead sinks until a week before it's due")

    novel, synth = rows["Write a novel"], rows["Tiny FM synth"]
    assert novel["kind"] == "idea" and novel["zone"] == "Still Deep" and novel["surfacesInDays"] is None and novel["still"], novel
    assert "Still Deep" in novel["where"], novel
    assert synth["kind"] == "idea" and synth["zone"] == "Shallows" and synth["surfacesInDays"] <= 2.1, synth
    print("PASS: old --lift values still map onto buoyancy (high: days; the lowest now rests in the Still Deep with no clock)")

    assert run(executable, home, "--add", "Write report").returncode == 0
    assert run(executable, home, "--add", "Plan trip", "--buoyancy", "0.42").returncode == 0
    assert run(executable, home, "--add", "Essay due in 3w").returncode == 0
    assert run(executable, home, "--add", "Spark", "--idea").returncode == 0
    rows = listing(executable, home)
    assert rows["Write report"]["up"] and rows["Write report"]["pinned"], rows["Write report"]
    print("PASS: a plain task with no deadline or buoyancy lands on the surface")
    assert 30 <= rows["Plan trip"]["surfacesInDays"] <= 34 and rows["Plan trip"]["zone"] == "Midnight", rows["Plan trip"]
    print("PASS: buoyancy is continuous: 0.42 comes back in about a month")
    essay = rows["Essay due in 3w"] if "Essay due in 3w" in rows else rows["Essay"]
    assert essay["earlyDays"] == 6 and 13 <= essay["surfacesInDays"] <= 16, essay
    print("PASS: without a chosen lead, a dated task surfaces early by its buoyancy (0.6 -> 6 days)")
    assert not rows["Spark"]["up"] and rows["Spark"]["still"] and rows["Spark"]["surfacesInDays"] is None, rows["Spark"]
    assert rows["Spark"]["kind"] == "idea", rows["Spark"]
    print("PASS: a new creature with no date rests in the Still Deep by default")
    assert run(executable, home, "--add", "Shy idea", "--creature", "--buoyancy", "0.22").returncode == 0
    shy = listing(executable, home)["Shy idea"]
    assert shy["still"] and shy["surfacesInDays"] is None and shy["where"] == "Out exploring", shy
    assert run(executable, home, "--drift", "Shy idea").returncode == 0
    print("PASS: one buoyancy step above the Still Deep, a creature is a floater, out exploring with no clock")
    assert run(executable, home, "--add", "Moth due in 3w", "--creature").returncode == 0
    moth = listing(executable, home)["Moth"]
    assert moth["kind"] == "idea" and not moth["still"] and moth["surfacesInDays"] is not None and moth["surfacesInDays"] < 21, moth
    print("PASS: a creature with a date keeps the date's timing instead of resting in the Still Deep")
    for title in ["Write report", "Plan trip", "Essay", "Spark", "Moth"]:
        run(executable, home, "--drift", title.lower())

    # The thermocline: three months is the deepest the water keeps time. Below it is the Still Deep.
    still_home = home / "still"
    still_home.mkdir()
    assert run(executable, still_home, "--add", "Someday boat", "--idea", "--buoyancy", "0.1").returncode == 0
    assert run(executable, still_home, "--add", "Edge of time", "--buoyancy", "0.26").returncode == 0
    assert run(executable, still_home, "--add", "Visa renewal due in 30w").returncode == 0
    srows = listing(executable, still_home)
    boat, edge, visa = srows["Someday boat"], srows["Edge of time"], srows["Visa renewal"]
    assert boat["still"] and boat["surfacesInDays"] is None and boat["zone"] == "Still Deep", boat
    assert not edge["still"] and 80 <= edge["surfacesInDays"] < 90 and edge["zone"] == "Midnight", edge
    assert visa["still"] and visa["zone"] == "Still Deep" and visa["surfacesInDays"] > 90, visa
    assert run(executable, still_home, "--add", "Heavier dream", "--idea", "--buoyancy", "0.02").returncode == 0
    assert run(executable, still_home, "--add", "Lighter dream", "--idea", "--buoyancy", "0.24").returncode == 0
    ordered = [row["title"] for row in json.loads(run(executable, still_home, "--list", "--json").stdout)]
    assert ordered.index("Visa renewal") < ordered.index("Lighter dream") < ordered.index("Someday boat") < ordered.index("Heavier dream"), ordered
    plain = run(executable, still_home, "--list").stdout
    assert "Still Deep" in plain, plain
    print("PASS: buoyancy 0.25 and below rests in the Still Deep with no clock; just above it comes back inside three months; far deadlines wait below the thermocline")
    print("PASS: the Still Deep lists far deadlines first, then timeless things by buoyancy, and the zone name isn't cut off")

    result = run(executable, home, "--settle", "call mum")
    assert result.returncode == 0 and "Settled: Call mum" in result.stdout, result.stdout
    result = run(executable, home, "--drift", "write a novel")
    assert result.returncode == 0, result.stdout
    rows = listing(executable, home)
    assert "Call mum" not in rows and "Write a novel" not in rows and len(rows) == 3, rows.keys()
    print("PASS: settled and drifted things are gone from the sea file")

    result = run(executable, home, "--check")
    assert result.returncode == 0 and "3 things" in result.stdout, result.stdout
    print("PASS: --check reports the sea")

    # Regression checks: calendar-day due wording, "next <weekday>", and --gone wording.
    words_home = home / "words"
    words_home.mkdir()
    weekdays = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]
    tomorrow_wd = weekdays[(today.weekday() + 1) % 7]
    today_wd = weekdays[today.weekday()]
    assert run(executable, words_home, "--add", "Standup due today").returncode == 0
    assert run(executable, words_home, "--add", "Milk due tomorrow").returncode == 0
    assert run(executable, words_home, "--add", "Dentist due in 2d").returncode == 0
    assert run(executable, words_home, "--add", f"Soon due {tomorrow_wd}").returncode == 0
    assert run(executable, words_home, "--add", f"Later due next {tomorrow_wd}").returncode == 0
    assert run(executable, words_home, "--add", f"Weekly due next {today_wd}").returncode == 0
    wrows = listing(executable, words_home)
    assert "due today" in wrows["Standup"]["where"] and wrows["Standup"].get("raining") is True, wrows["Standup"]
    assert "due tomorrow" in wrows["Milk"]["where"] and wrows["Milk"].get("raining") is True, wrows["Milk"]
    assert "due in 2 days" in wrows["Dentist"]["where"] and wrows["Dentist"].get("raining") is False, wrows["Dentist"]
    assert local_due_dt(wrows["Soon"]).date() == today + timedelta(days=1), wrows["Soon"]
    assert local_due_dt(wrows["Later"]).date() == today + timedelta(days=8), wrows["Later"]
    assert local_due_dt(wrows["Weekly"]).date() == today + timedelta(days=7), wrows["Weekly"]
    print("PASS: calendar-day due wording ('due today', 'due tomorrow', 'due in 2 days') and 'next <weekday>' work at any hour")

    gone_now = run(executable, home, "--gone")
    assert gone_now.returncode == 0, gone_now.stdout + gone_now.stderr
    assert "Settled just now: Call mum" in gone_now.stdout, gone_now.stdout
    assert "now ago" not in gone_now.stdout and "tomorrow ago" not in gone_now.stdout, gone_now.stdout

    gone_hist = home / "gone-history"
    gone_hist.mkdir()
    local_now = datetime.now().astimezone()
    yesterday_iso = (local_now - timedelta(days=1)).replace(hour=12, minute=0, second=0, microsecond=0).astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    three_days_iso = (local_now - timedelta(days=3)).replace(hour=12, minute=0, second=0, microsecond=0).astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    (gone_hist / "sea.json").write_text(json.dumps({
        "version": 2,
        "things": [{
            "id": "6F1B1C1E-0000-4000-8000-000000000009", "kind": "task", "title": "Overdue bill",
            "notes": "", "buoyancy": 0.6, "due": yesterday_iso, "pinned": False,
            "sunkAt": three_days_iso, "created": three_days_iso, "updated": three_days_iso,
        }],
        "gone": [
            {"how": "settled", "at": yesterday_iso, "thing": {
                "id": "6F1B1C1E-0000-4000-8000-000000000010", "kind": "task", "title": "Yesterday task",
                "notes": "", "buoyancy": 0.6, "pinned": False, "sunkAt": yesterday_iso, "created": yesterday_iso, "updated": yesterday_iso}},
            {"how": "drifted", "at": three_days_iso, "thing": {
                "id": "6F1B1C1E-0000-4000-8000-000000000011", "kind": "idea", "title": "Old drift",
                "notes": "", "buoyancy": 0.5, "pinned": False, "sunkAt": three_days_iso, "created": three_days_iso, "updated": three_days_iso}},
        ]
    }), encoding="utf-8")
    hist_rows = listing(executable, gone_hist)
    assert "overdue" in hist_rows["Overdue bill"]["where"], hist_rows["Overdue bill"]
    gone_old = run(executable, gone_hist, "--gone")
    assert gone_old.returncode == 0, gone_old.stdout + gone_old.stderr
    assert "Settled yesterday: Yesterday task" in gone_old.stdout, gone_old.stdout
    assert "Drifted 3 days ago: Old drift" in gone_old.stdout, gone_old.stdout
    assert "now ago" not in gone_old.stdout and "tomorrow ago" not in gone_old.stdout, gone_old.stdout
    print("PASS: --gone uses Say.ago ('just now', 'yesterday', '3 days ago') and never prints 'now ago' or 'tomorrow ago'")

    legacy = home / "legacy"
    legacy.mkdir()
    (legacy / "sea.json").write_text(json.dumps({"version": 1, "things": [{
        "id": "6F1B1C1E-0000-4000-8000-000000000001", "kind": "task", "title": "Old lift thing", "notes": "",
        "lift": 5, "earlyDays": 3, "pinned": False, "sunkAt": "2026-01-01T00:00:00Z", "created": "2026-01-01T00:00:00Z"}]}), encoding="utf-8")
    old = listing(executable, legacy)["Old lift thing"]
    assert old["buoyancy"] == 0.88, old
    print("PASS: a sea file from before buoyancy still loads (lift 5 -> buoyancy 0.88)")

    # Ordinal custom date parsing ("dec 4th", "jan 1st", "feb 22nd", "3rd mar") and rejection of invalid dates.
    ord_home = home / "ordinals"
    ord_home.mkdir()
    assert run(executable, ord_home, "--add", "Passport photo due dec 4th").returncode == 0
    assert run(executable, ord_home, "--add", "New year note due jan 1st").returncode == 0
    assert run(executable, ord_home, "--add", "Studio rent due 3rd mar").returncode == 0
    assert run(executable, ord_home, "--add", "Bad date due dec 44").returncode == 0
    orows = listing(executable, ord_home)
    assert "Passport photo" in orows and local_due_dt(orows["Passport photo"]).month == 12 and local_due_dt(orows["Passport photo"]).day == 4, orows
    assert "New year note" in orows and local_due_dt(orows["New year note"]).month == 1 and local_due_dt(orows["New year note"]).day == 1, orows
    assert "Studio rent" in orows and local_due_dt(orows["Studio rent"]).month == 3 and local_due_dt(orows["Studio rent"]).day == 3, orows
    assert "Bad date due dec 44" in orows and "due" not in orows["Bad date due dec 44"], orows
    print("PASS: ordinal custom dates ('dec 4th', 'jan 1st', '3rd mar') parse cleanly and invalid dates ('dec 44') are rejected")

    invalid_dates = ["12/4/26", "12/18/2", "dec 4, 26", "26-12-04", "2026/12/04", "2027-02-29"]
    for index, phrase in enumerate(invalid_dates):
        title = f"Invalid {index} due {phrase}"
        assert run(executable, ord_home, "--add", title).returncode == 0
        row = listing(executable, ord_home)[title]
        assert "due" not in row, row
    for index, phrase in enumerate(["2028-02-29", "2/29/2028", "feb 29, 2028"]):
        title = f"Explicit {index}"
        assert run(executable, ord_home, "--add", f"{title} due {phrase}").returncode == 0
        row = listing(executable, ord_home)[title]
        assert local_due_dt(row).date() == date(2028, 2, 29), row
    print("PASS: explicit dates require a four-digit year and use the correct separators")

    leap_year = next(year for year in range(today.year, today.year + 9) if isleap(year) and date(year, 2, 29) >= today)
    for index, phrase in enumerate(["feb 29", "feb 29th", "29th feb", "2/29"]):
        title = f"Leap day {index}"
        assert run(executable, ord_home, "--add", f"{title} due {phrase}").returncode == 0
        row = listing(executable, ord_home)[title]
        assert local_due_dt(row).date() == date(leap_year, 2, 29), row
    print("PASS: yearless February 29 resolves to the next leap day")

    (home / "sea.json").write_text("{", encoding="utf-8")
    result = run(executable, home, "--list")
    assert result.returncode == 1 and "couldn't read" in result.stdout, result.stdout
    print("PASS: a corrupt sea file is reported, not overwritten")


if __name__ == "__main__":
    with TemporaryDirectory(prefix="submarine-test-") as directory:
        main(str(Path(sys.argv[1]).resolve()), Path(directory))
