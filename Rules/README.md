# How PodSkipper reads Apple's pages

`store-rules.json` tells the app which drawing style each of Apple's section types gets. The app fetches it from the `main` branch about once a day,
so a new section type can be taught without a new build. It is data only: the app ignores the whole file unless every part is something it knows
(`Services/StoreRules.swift`), and keeps its built-in table.

- `shelves`: Apple's section type → a name from `StoreShelf.Kind`, or `omit`. Only differences from the built-in table are needed.
- `items`: Apple's item type → an item type `StoreClient.readItem` already reads.
- `openers`: the text right before the page description in the web page's source.
- Raise `version` with every change. Commit it with `[skip ci]`, so no app build starts.

`Tools/StoreCheck/check.py` reads the live pages with this table and lists whatever is unknown. GitHub runs it every Monday (`.github/workflows/apple-pages.yml`).
