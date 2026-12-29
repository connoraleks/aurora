#!/usr/bin/env python3
"""Makes src/data/awards/lists.json: who won and who was up for each book award, by year.

Facts only (title, author, year, result), read from Wikipedia's page of each award, then matched
to the book's work at Open Library. docs/award-lists.md says when and how to run it.

  python3 scripts/award-lists.py fetch   # saves the pages, slowly (10 to 20 minutes)
  python3 scripts/award-lists.py read    # reads them and prints what to look at
  python3 scripts/award-lists.py match   # finds the works not matched yet
  python3 scripts/award-lists.py write   # writes the file

Needs beautifulsoup4 and lxml. Work files go to AWARDS_DIR (default /tmp/award-lists).
"""
import json
import os
import re
import sys
import time
import unicodedata
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

WORK = Path(os.environ.get("AWARDS_DIR", "/tmp/award-lists"))
OUT = Path(__file__).resolve().parent.parent / "src/data/awards/lists.json"
AGENT = "BookAwardsList/1.0 (generic client)"

# award, category, Wikipedia page, how its table is read (see READERS)
PAGES = [
    ("pulitzer", "fiction", "Pulitzer Prize for Fiction", "plain"),
    ("pulitzer", "nonfiction", "Pulitzer Prize for General Nonfiction", "plain"),
    ("pulitzer", "history", "Pulitzer Prize for History", "plain"),
    ("pulitzer", "biography", "Pulitzer Prize for Biography", "plain"),
    ("pulitzer", "memoir", "Pulitzer Prize for Memoir or Autobiography", "plain"),
    ("pulitzer", "poetry", "Pulitzer Prize for Poetry", "plain"),
    ("national-book-award", "fiction", "National Book Award for Fiction", "nba"),
    ("national-book-award", "nonfiction", "National Book Award for Nonfiction", "nba"),
    ("national-book-award", "young-people", "National Book Award for Young People's Literature", "nba"),
    ("booker", "fiction", "List of winners and nominated authors of the Booker Prize", "booker"),
    ("international-booker", "fiction", "International Booker Prize", "yearly"),
    ("womens-prize", "fiction", "List of Women's Prize for Fiction winners", "plain"),
    ("hugo", "novel", "Hugo Award for Best Novel", "plain"),
    ("nebula", "novel", "Nebula Award for Best Novel", "plain"),
    ("world-fantasy", "novel", "World Fantasy Award—Novel", "plain"),
    ("bram-stoker", "novel", "Bram Stoker Award for Novel", "plain"),
    ("edgar", "novel", "Edgar Allan Poe Award for Best Novel", "plain"),
    ("newbery", "medal", "Newbery Medal", "plain"),
    ("printz", "award", "Michael L. Printz Award", "plain"),
    ("eisner", "graphic-novel", "Eisner Award for Best Graphic Album — New", "plain"),
    ("eisner", "graphic-novel", "Eisner Award for Best Graphic Album", "plain"),  # 1988 and 1989
]

# In these years the National Book Award split a kind of book into several prizes, each with its
# own finalists (up to 60 books a year). Only the winners are kept.
SPLIT = {"fiction": range(1980, 1984), "nonfiction": range(1964, 1984), "young-people": range(1980, 1984)}

# What the pages get wrong, or say in a way that nobody would look for: title and authors on the
# page -> title and authors.
FIXES = {
    ("Huey Long", "T. Harry William"): ("Huey Long", ["T. Harry Williams"]),
    ('" The Ballad of the Harp-Weaver ," "A Few Figs from Thistles," and "Eight Sonnets"', "Edna St. Vincent Millay"): (
        "The Ballad of the Harp-Weaver",
        ["Edna St. Vincent Millay"],
    ),
    ("Solitary", "Leslie George"): ("Solitary", ["Albert Woodfox", "Leslie George"]),
    # Serials that came out as books under another name, the one people know.
    ("Here Gather the Stars", "Clifford D. Simak"): ("Way Station", ["Clifford D. Simak"]),
    ("The Fisherman", "Clifford D. Simak"): ("Time Is the Simplest Thing", ["Clifford D. Simak"]),
    ("...And Call Me Conrad", "Roger Zelazny"): ("This Immortal", ["Roger Zelazny"]),
    ("We Have Fed Our Sea", "Poul Anderson"): ("The Enemy Stars", ["Poul Anderson"]),
    ("Time Killer", "Robert Sheckley"): ("Immortality, Inc.", ["Robert Sheckley"]),
    ("Call Him Dead", "Eric Frank Russell"): ("Three to Conquer", ["Eric Frank Russell"]),
    ("Coptown", "Karin Slaughter"): ("Cop Town", ["Karin Slaughter"]),
    ("Wilmbledon Green", "Seth"): ("Wimbledon Green", ["Seth"]),
    ("Ivy", "Sarah Olekysk"): ("Ivy", ["Sarah Oleksyk"]),
    ("Sylva", "Jean Bruller"): ("Sylva", ["Vercors"]),
    ("A Dangerous Road", "Kristine Kathryn Rusch"): ("A Dangerous Road", ["Kris Nelscott"]),
    ("Evan's Gate", "Janet Quin-Harkin"): ("Evan's Gate", ["Rhys Bowen"]),
    ("9/11 Commission Report", "9/11 Commission"): ("The 9/11 Commission Report", ["National Commission on Terrorist Attacks"]),
}


def saved(page: str) -> Path:
    return WORK / (re.sub(r"\W+", "-", page).strip("-").lower() + ".json")


def ask(url: str) -> tuple[bytes | None, float]:
    """The answer, or None and how long the server asks to be left alone."""
    try:
        with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": AGENT}), timeout=60) as r:
            return r.read(), 0
    except urllib.error.HTTPError as e:
        return None, float(e.headers.get("Retry-After") or 30)
    except OSError:
        return None, 10


def fetch() -> None:
    WORK.mkdir(parents=True, exist_ok=True)
    for page in dict.fromkeys(p[2] for p in PAGES):
        q = {"action": "parse", "page": page, "prop": "text", "format": "json", "redirects": 1, "formatversion": 2}
        for _ in range(40):
            body, wait = ask("https://en.wikipedia.org/w/api.php?" + urllib.parse.urlencode(q))
            if body:
                saved(page).write_bytes(body)
                print(page, len(body), flush=True)
                break
            time.sleep(wait + 6)
        else:
            sys.exit(f"Wikipedia didn't give {page}. Run fetch again later.")
        time.sleep(12)


# --- Reading the tables --------------------------------------------------------------------------

NONE = re.compile(r"not awarded|no award|no prize|none|no winner", re.I)
WINNER_COLOR = re.compile(r"fff7c9|lemonchiffon|light ?ye|ffffe0|fae?b86|yellow|gold", re.I)


def tables(page: str):
    from bs4 import BeautifulSoup

    soup = BeautifulSoup(json.loads(saved(page).read_text())["parse"]["text"], "lxml")
    for x in soup.select('style,sup.reference,sup.noprint,.navbox,.sidebar,.shortdescription,[style*="display:none"]'):
        x.decompose()
    return soup.select("table.wikitable")


def clean(t: str) -> str:
    t = re.sub(r"\[[^\]]{1,3}\]|[†‡*§]|\u200b|\ufeff", "", t.replace("\xa0", " "))
    return re.sub(r"\s+", " ", t).strip(" ,;")


def text(cell) -> str:
    return clean(cell.get_text(" "))


def grid(table) -> list:
    """Each row with (cell, starts here) for every column, cells that span rows filled in."""
    rows, held = [], {}
    for row in table.select("tr"):
        line, col = [], 0

        def fill():
            nonlocal col
            while col in held:
                cell, left = held.pop(col)
                line.append((cell, False))
                if left > 1:
                    held[col] = (cell, left - 1)
                col += 1

        for cell in row.find_all(["td", "th"], recursive=False):
            fill()
            down, across = (int(re.sub(r"\D", "", cell.get(k) or "1") or 1) for k in ("rowspan", "colspan"))
            for _ in range(across):
                line.append((cell, True))
                if down > 1:
                    held[col] = (cell, down - 1)
                col += 1
        fill()
        rows.append((row, line))
    return rows


def heads(rows) -> list[str]:
    return [text(c).lower() for c, _ in rows[0][1]]


def column(names: list[str], *starts: str):
    return next((i for s in starts for i, n in enumerate(names) if n.startswith(s)), None)


def title_of(cell) -> str:
    """The first run of italics: what follows is a note or the title in its own language."""
    runs = [i for i in cell.select("i") if i.get_text(strip=True) and not i.find_parent("small")]
    if not runs:
        return clean(re.sub(r"\(.*?\)$", "", text(cell)))
    t, after = runs[0].get_text(" " if runs[0].br else ""), runs[0].next_sibling
    while getattr(after, "name", None) in ("i", "b"):
        t, after = t + after.get_text(), after.next_sibling
    return clean(t)


def authors_of(cell) -> list[str]:
    t = re.sub(r"[^,;&]*\((?:writing )?as ([^)]+)\)", r"\1", text(cell))  # "Ursula Vernon (as T. Kingfisher)"
    t = re.sub(r"\((?:editors?|eds?\.?|authors?|writer|posthumous\w*)[^)]*\)|\(\w+(?:\s+[^()\s]+){2,}\s*\)", "", t, flags=re.I)
    t = re.sub(r",\s*(Jr|Sr|M\.D|Ph\.D|III|II|IV)\b", r" \1", t.replace(" ,", ","))
    names = [clean(re.sub(r"^(and|with|by)\s+", "", clean(n))) for n in re.split(r"\s*(?:,|;|&| and | with | / )\s*", t)]
    names = [n for n in names if len(n) > 1 and not re.search(r"trans|illus|\(colou?r|^written|^assisted|photog|\(ed", n, re.I)]
    names = [n for n in (clean(re.sub(r"\([^)]*\)?", "", n)) for n in names) if len(n) > 1]
    for i in range(len(names) - 1):  # "Vera and Bill Cleaver"
        if " " not in names[i] and " " in names[i + 1]:
            names[i] += " " + names[i + 1].split()[-1]
    return names


def add(years: dict, year: int, won: bool, title: str, authors: list[str]) -> None:
    day = years.setdefault(str(year), {"won": [], "up": []})
    line = list(FIXES.get((title, "; ".join(authors)), (title, authors)))
    if title and line not in day["won"] + day["up"]:
        day["won" if won else "up"].append(line)


def read_table(table, years: dict) -> None:
    """A year, an author and a title, with a result column or winners in color. One without either is all winners."""
    rows = grid(table)
    names = heads(rows)
    year, author, title = column(names, "year"), column(names, "author", "poet", "writer", "creator", "recipient", "winner"), column(names, "title", "book", "work", "novel")
    if None in (year, author, title) or "year awarded" in names:
        return
    result = column(names, "result", "status", "award")
    color = lambda row, line: bool(WINNER_COLOR.search((row.get("style") or "") + (line[title][0].get("style") or "")))
    colored = any(len(line) > title and color(row, line) for row, line in rows)
    for row, line in rows[1:]:
        found = re.search(r"(?:18|19|20)\d\d(?!s)", line[year][0].get_text()) if len(line) > max(year, author, title) else None
        if not found:
            continue
        day = years.setdefault(found.group(0), {"won": [], "up": []})
        if line[author][0] is line[title][0] or NONE.fullmatch(text(line[author][0]).rstrip(".")):
            continue
        if not line[title][1]:  # A row that only adds an author, or a second publisher, to the one above.
            last = (day["up"] or day["won"])[-1]
            last[1] = last[1] + [a for a in authors_of(line[author][0]) if line[author][1] and a not in last[1]]
            continue
        if result is not None:
            won = bool(re.match(r"win|won|medal", text(line[result][0]), re.I))
        else:
            won = not colored or color(row, line)
        add(years, int(found.group(0)), won, title_of(line[title][0]), authors_of(line[author][0]))


def read_plain(page: str, _category: str) -> dict:
    years: dict = {}
    for t in tables(page):
        read_table(t, years)
    return years


def read_nba(page: str, category: str) -> dict:
    years = {y: d for y, d in read_plain(page, category).items() if int(y) >= 1950}
    for y, day in years.items():
        if int(y) in SPLIT[category]:
            day["up"] = []
    return years


def read_booker(page: str, _category: str) -> dict:
    """One long table with the longlist too, which is left out."""
    years: dict = {}
    for t in tables(page):
        rows = grid(t)
        if heads(rows)[:4] != ["year", "award", "author", "title"]:
            continue
        for _, line in rows[1:]:
            kind, year = text(line[1][0]).lower(), re.search(r"\d{4}", text(line[0][0]))
            if year and kind.startswith(("winner", "short")) and line[3][1]:
                add(years, int(year.group(0)), kind.startswith("winner"), title_of(line[3][0]), authors_of(line[2][0]))
    return years


def read_yearly(page: str, _category: str) -> dict:
    """A table for each year, under a heading with the year."""
    years: dict = {}
    for t in tables(page):
        rows = grid(t)
        names = heads(rows)
        if names[0] != "award":
            continue
        year = int(re.search(r"\d{4}", t.find_previous(["h3", "h4"]).get_text()).group(0))
        for _, line in rows[1:]:
            kind = text(line[0][0]).lower()
            if kind.startswith(("winner", "short")):
                add(years, year, kind.startswith("winner"), title_of(line[column(names, "title")][0]), authors_of(line[column(names, "author")][0]))
    return years


READERS = {"plain": read_plain, "nba": read_nba, "booker": read_booker, "yearly": read_yearly}


def read() -> None:
    lists: dict = {}
    for award, category, page, how in PAGES:
        years = READERS[how](page, category) | lists.get(award, {}).get(category, {})
        lists.setdefault(award, {})[category] = years
        nums = sorted(map(int, years))
        won = {y: len(years[str(y)]["won"]) for y in nums}
        print(f"{award}/{category}: {nums[0]} to {nums[-1]}, {sum(won.values())} winners, {sum(len(d['up']) for d in years.values())} others")
        print("   years left out:", [y for y in range(nums[0], nums[-1]) if y not in won], "no winner:", [y for y in nums if not won[y]])
        print("   several winners:", {y: n for y, n in won.items() if n > 1}, "newest:", years[str(nums[-1])]["won"])
        for y, day in years.items():
            for title, authors in day["won"] + day["up"]:
                if not authors or re.search(r"[\[\]]", title) or any(re.search(r"[\[\]()]", a) or len(a) > 45 for a in authors):
                    print("   LOOK AT", y, title, authors)
    (WORK / "lists.json").write_text(json.dumps(lists, ensure_ascii=False))


# --- Finding each book at Open Library -----------------------------------------------------------

ODD = re.compile(r"study guide|summary|sparknotes|cliffs|teacher|box(ed)? set|analysis|workbook|reader s guide|sampler|abridged|special sale", re.I)


def norm(s: str) -> str:
    s = "".join(c for c in unicodedata.normalize("NFKD", s) if not unicodedata.combining(c)).lower().replace("&", " and ")
    return re.sub(r"\s+", " ", re.sub(r"[^\w\s]", " ", re.sub(r"['’‘`]", "", s))).strip()


def main_title(t: str) -> str:
    return re.split(r"\s*[:;(]|\s+[-–—]\s+|, or,? ", t)[0].strip()


def bare(t: str) -> str:
    return re.sub(r"^(the|a|an) ", "", norm(t))


def surname(a: str) -> str:
    words = [w for w in a.split() if norm(w) not in ("jr", "sr", "ii", "iii", "iv")]
    return words[-1] if words else ""


def words(t: str) -> set[str]:
    return {w for w in norm(main_title(t)).split() if not re.search(r"\d", w) and w not in ("vol", "volume", "volumes", "and", "the", "a", "of", "or")}


def search(q: str, limit: int) -> list[dict]:
    fields = "key,title,subtitle,author_name,author_alternative_name,edition_count,first_publish_year,readinglog_count,editions,editions.title"
    for _ in range(4):
        body, wait = ask("https://openlibrary.org/search.json?" + urllib.parse.urlencode({"q": q, "limit": limit, "fields": fields}))
        if body:
            return json.loads(body)["docs"]
        time.sleep(wait)
    print("Open Library didn't answer:", q[:80], flush=True)
    return []


def best(title: str, authors: list[str], year: int, docs: list[dict], loose: bool = False) -> str | None:
    """The same title by the same author; the one people shelve most when there are several."""
    names, found = [(norm(surname(a)).split()[-1], {w[0] for w in norm(a).split()}) for a in authors if norm(surname(a))], []
    for d in docs:
        theirs = d.get("title", "")
        full = f"{theirs}: {d['subtitle']}" if d.get("subtitle") else theirs
        who = {w for n in (d.get("author_name") or []) + (d.get("author_alternative_name") or []) for w in norm(n).split()}
        # The surname and a first letter: another Parker wrote "The Promised Land".
        starts = [w[0] for w in who]
        ours = any(last in who and (len(letters) == 1 or sum(x in starts for x in letters) > 1) for last, letters in names)
        if not ours or (ODD.search(norm(full)) and not ODD.search(norm(title))):
            continue
        # A translated book is under its first language's title, with the English one on an edition.
        called = [full, theirs] + [e.get("title", "") for e in d.get("editions", {}).get("docs", [])]
        if bare(title) in map(bare, called):
            score = 3.0
        elif bare(main_title(title)) in [bare(main_title(c)) for c in called]:
            score = 2.0
        elif loose and words(title) and len(words(title) & words(theirs)) / len(words(title) | words(theirs)) >= 0.75:
            score = 1.0
        else:
            continue
        if (d.get("first_publish_year") or 0) > year + 2:
            score -= 1.5
        found.append((score >= 2, (d.get("readinglog_count") or 0) + 3 * (d.get("edition_count") or 0), d["key"].split("/")[-1]))
    return max(found)[2] if found else None


def each(lists: dict):
    for award, categories in lists.items():
        for category, years in categories.items():
            for year, day in years.items():
                for title, authors, *_ in day["won"] + day["up"]:
                    yield award, category, int(year), title, authors if isinstance(authors, list) else [authors]


def key(title: str, authors: list[str]) -> str:
    return "|".join([title, *authors])


def known_works() -> dict[str, str]:
    """Works found before: in this run, and in the file as it is (so a hand-made fix there stays)."""
    works = json.loads((WORK / "works.json").read_text()) if (WORK / "works.json").exists() else {}
    for categories in json.loads(OUT.read_text()).values() if OUT.exists() else []:
        for years in categories.values():
            for day in years.values():
                for title, authors, work in day["won"] + day["up"]:
                    if work:
                        works[key(title, authors if isinstance(authors, list) else [authors])] = work
    return works


def match() -> None:
    works = known_works()
    todo = list({key(t, a): (t, a, y) for _, _, y, t, a in each(json.loads((WORK / "lists.json").read_text())) if a and not works.get(key(t, a))}.items())
    quoted = lambda s: re.sub(r'["\\]', " ", s)
    print(len(todo), "to find", flush=True)
    for i in range(0, len(todo), 8):  # Eight at a time first, then the rest one by one.
        some = todo[i : i + 8]
        docs = search(" OR ".join(f'(title:"{quoted(main_title(t))}" AND author:"{quoted(surname(a[0]))}")' for _, (t, a, _) in some), 200)
        for k, (t, a, y) in some:
            works[k] = best(t, a, y, docs)
        (WORK / "works.json").write_text(json.dumps(works, ensure_ascii=False))
        time.sleep(1)
    left = [(k, x) for k, x in todo if not works[k]]
    print(len(left), "to look for one by one", flush=True)
    for k, (t, a, y) in left:
        for q in (f"{norm(main_title(t))} {norm(surname(a[0]))}", norm(main_title(t))):  # The title alone finds pen names.
            works[k] = works[k] or best(t, a, y, search(q, 10), loose=True)
        (WORK / "works.json").write_text(json.dumps(works, ensure_ascii=False))
        if not works[k]:
            print("   not found:", y, k, flush=True)
        time.sleep(1)


def write() -> None:
    """A line for each year, so a new year is one line in a diff."""
    lists, works = json.loads((WORK / "lists.json").read_text()), known_works()
    out = []
    for award, categories in lists.items():
        blocks = []
        for category, years in categories.items():
            lines = []
            for year in sorted(years, key=int, reverse=True):
                used: set = set()
                day: dict = {}
                for side in ("won", "up"):
                    day[side] = []
                    for title, authors in years[year][side]:
                        work = works.get(key(title, authors))
                        day[side].append([title, authors[0] if len(authors) == 1 else authors, None if work in used else work])
                        used.add(work)
                lines.append(f'      "{year}": ' + json.dumps(day, ensure_ascii=False))
            blocks.append(f"    {json.dumps(category)}: {{\n" + ",\n".join(lines) + "\n    }")
        out.append(f"  {json.dumps(award)}: {{\n" + ",\n".join(blocks) + "\n  }")
    OUT.write_text("{\n" + ",\n".join(out) + "\n}\n")
    every = list(each(lists))
    print(len(every), "books,", sum(1 for *_, t, a in every if works.get(key(t, a))), "found at Open Library")


if __name__ == "__main__":
    steps = {"fetch": fetch, "read": read, "match": match, "write": write}
    if len(sys.argv) != 2 or sys.argv[1] not in steps:
        sys.exit(__doc__)
    steps[sys.argv[1]]()
