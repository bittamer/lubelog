# Let Django choose the records again for every export

A device may hold only part of a garage. It may also have records the server has not seen, or has refused. A file built from its screen would look complete without being so. Django therefore makes each spreadsheet and the printable page from the garage's own records. The app sends the filters, never a list of records. The sheet says how many changes are still on the device, and nothing is saved without a match or a connection.

This needs the rules of History and Costs twice. `apps/analytics/history.py` mirrors `history_filter.dart`, and `apps/analytics/costs.py` mirrors `SpendReport` in `spend.dart`. Change each pair together, starting with `fixtures/calculations/export_selection.json`, which both test suites read. Search also finds the names of categories in the app's language, so `export_words.py` repeats those names and a test compares them with the arb files. The other tabs use the reports their endpoints already had.

## The file

Each file is one table, so a spreadsheet can sort and add it up. The selection is in the file name, not in lines above the headings. **Records** keep every value as entered, with its own unit and currency in a column beside it. A missing value is blank and never zero. A column may hold several currencies, so there is no total row. **Results** hold one value in each row with its measure, unit and dates, in the units the owner reads. A result nobody can know has no row.

Dates are ISO days on the owner's calendar, with the time zone beside them. An unknown time zone is refused, because UTC would move entries to another day unnoticed.

Numbers have no grouping. In Indonesian they have a decimal comma and semicolons separate the cells, because that is what a spreadsheet set to Indonesian reads. It takes the point in `325000.500` for a separator of thousands. A byte order mark tells Excel that the text is UTF-8.

Text that begins like a formula, also behind blanks or in full-width characters, gets an apostrophe in front. Numbers never need one. This changes a note such as "- check tires" by one character, which is the smaller harm. It cannot protect a file that is opened with the wrong separator, where a program may split text into new cells.

## The printable page

Browsers print pages, not the canvas Flutter draws on, so Django serves the history at `/print/`. It takes the same filters, opens in its own tab and works without the app. The service worker leaves it alone and nothing stores it. It follows the theme on a screen and is black on white on paper.

## Access

Whoever may see a garage may export it, viewers included. Everybody else gets the same 404 as for a garage that does not exist. Files are listed by name only. Neither a spreadsheet nor the page links to one or tells its ID, because they are meant to be passed on.
