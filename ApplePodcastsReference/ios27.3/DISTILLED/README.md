# Apple Podcasts, iOS/iPadOS 27.3 release — distilled reference

**This is the reference from Pass 89** (it supersedes `../ios27.3b1/` and the 27.3 beta 2 copy on his Desktop). Podcasts
3.9, build 4027.300.28.1, minimum iOS 27.3 (iOS/iPadOS 27.3, 24C69). Shashank extracted it on 14 Dec 2026 from his
iPhone 16 Pro (iPhone17,1) and iPad Pro M4 to the SSD — `Podcasts_extract_iPhone17,1_27.3_24C69_iOS/` and
`Podcasts_extract_iPad_Pro_M4_27.3_24C69_iPadOS/` (`.ipa` and `.app` each; not in the repo). Both copies have the same main
binary, SHA-256 `549fe7d1f67eb671a323c4b5796358ff0157adaf095914f162c8cafbe1decbdf`, and the same strings: one app for
iPhone and iPad.

| File | What it is |
|---|---|
| `en-strings.tsv` | Every English string in the app's `Localizable.loctable` files (key, text; plural rules as JSON). 2,186 rows. |
| `Info.plist.json` | The app's Info.plist (iPhone copy). |

Extracted with `build/p58/parity/distill.py` (git-ignored lab copy; read-only `plistlib` + `strings`).

## What changed since 27.3 beta 1

Strings only added, none removed or reworded: **Podcasts on TV** (account row), **Sync with Apple TV app** (toggle, caption,
"Stop Syncing Apple Podcasts with the Apple TV App?" alert), and two welcome-screen variants ("Watch Podcasts on Apple TV",
"Video Included in Subscriptions"). PodSkipper has no Apple TV app sync or subscriptions, so nothing in it changes.

Reproduce Apple's behaviour in PodSkipper's own code. Never copy Apple's code or assets.
