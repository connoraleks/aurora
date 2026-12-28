# Book award lists

Discover's Awards section (website `/shelf/discover/awards`, iPhone `AwardsView`), the "Award
winners" row and the award lines on a book's page all read `src/data/awards/lists.json`: every
winner and nominee by award, category and year, as `[title, author(s), Open Library work]`.
Nothing is in the database and nothing is asked from the awards' sites when a page opens.

The names, words and genres of the awards are in `src/domain/awards.ts`. An award or category
without a list doesn't show.

## A new year

Most prizes come between May (Pulitzer, International Booker) and November (Booker, National Book
Award). Either add the year's line to `lists.json` by hand, or make the file again:

```bash
pip install beautifulsoup4 lxml
python3 scripts/award-lists.py fetch   # Wikipedia's page of each award, slowly
python3 scripts/award-lists.py read    # prints each list's years, and anything odd
python3 scripts/award-lists.py match   # only the books without an Open Library work yet
python3 scripts/award-lists.py write
npm test -- awards                     # no empty author, no book twice in a year, …
```

- Only facts are taken from Wikipedia: titles, authors, years and results. Check the newest
  winners against the award's own announcement or a news story.
- A year is the award's own: the 2025 Pulitzer is for books of 2024, and the 2025 Nebula, given in
  2026, is for books of 2025.
- A work put in `lists.json` by hand stays when the file is made again. A wrong author on
  Wikipedia goes in `AUTHORS` in the script.
- Left out: longlists, the Retro Hugos, and the National Book Award's finalists in the years it
  split nonfiction (1964 to 1983), fiction and children's books (1980 to 1983) into many prizes.
