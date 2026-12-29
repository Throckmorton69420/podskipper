# PodSkipper — one phone pass (Passes 93 to 97, for the IPA of commit `a4abed7`)

Install the unsigned IPA with your own signing over the app you have. Your library stays.
This list has only what Passes 93 to 95 changed or what needs the real iPhone and iPad. Mark ✗ with a word or a screenshot where it differs.
The older list (Passes 70–90: speakers, calls, CarPlay, the T9, the model labs) is in git at `claude/PHONE-CHECKLIST.md` before this commit; what
is still open from it is at the end.

## 0. First: your listening history (Pass 97)

Until the iPad has this version: don't open EMSSuitController there, and don't delete PodSkipper on either device.
1. Install `iCloud Drive/PodSkipper/PodSkipper Pass 97.ipa` on the **iPhone** over the app you have and open it for a minute on Wi-Fi.
2. Library › **Statistics** › **Listening History** › ⋯ › **Restore History** › **Restore From a File** › iCloud Drive › PodSkipper › `PodSkipper Listening History Restore.json`. **Expect:** newly marked plus already marked come to about 3,450 episodes, and
   Listening History lists them by day back to June 2017. *(X97-01)*
3. Then install on the **iPad** and open it. **Expect:** the same played episodes within a few minutes.
4. The next day, look at Restore History again. **Expect:** a copy under On This iPhone, and one under In Your Cloudflare Storage. *(X97-02)*
5. Export diagnostics and send them.

## 1. Right after installing (10 min)

1. Turn **Background App Refresh** off for PodSkipper, open it. **Expect:** Home says it is off, with Open Settings and a close button. Turn it back on: the notice goes. *(X93, A6)*
2. **Larger ad reader** (the old B16): Settings › Ad Skipping › **Ad Finder** › **Add Larger Ad Reader…** › iCloud Drive › PodSkipper › `ReaderT400.aar` (733 MB). Keep the app open while it gets ready (a few minutes the first time). **Expect:** "Larger ad reader on · Neural Engine". *(X93-02)*
   **Optional, a second reader:** once the larger reader is on, the same page offers **Add Second Ad Reader…** › iCloud Drive › PodSkipper › `ReaderT400B.aar` (734 MB). **Best left out for now:** over 941 test episodes it tied with
   the larger reader alone, on 11 episodes of your shows it did slightly worse (too few to be sure), and it roughly doubles the larger reader's time per episode. If you try it anyway, **expect** "Second ad reader on · Neural Engine", and an episode that still finishes Find Ads with the app in the background. **Remove Second Ad Reader** puts things back. *(X95-03)*
3. **Update Learned Reader.** **Expect:** it says how each reader did and decides; it no longer says it has nothing to check against. *(A2)*
4. Look through Home, Library, a show, Up Next, the player and Settings. **Expect:** nothing cut off, no jumping, titles level on the iPad. *(C1)*
   Then play a **video episode** and switch Video off and on, and play an episode that isn't downloaded. **Expect:** picture and sound in step, as before. *(X93-30: the video players now start only when needed)*
   Then close PodSkipper from the app switcher and tap an episode in its **Home Screen widget**. **Expect:** that episode opens, not the one you had last. *(X93-33)*
   Then follow any show you don't need, play an episode of it, and unfollow it while it plays. **Expect:** it stops and the mini player empties; nothing closes. *(X93-34)*
   Then, **on the iPad**, open a show, tap ⋯ and tap the middle of **Select Episodes**; tick two episodes by tapping their titles, then use the bar's ⋯ menu. **Expect:** every tap works the first time; the bar's buttons are one height. *(X93-37)*
   Then open the Activity card while something is being processed. **Expect:** its text and buttons keep clear of the card's edges. *(X93-36)*
   Then turn the **iPhone on its side** with the player open (audio, not video). **Expect:** the cover on the left, and play, pause and skip on the right without scrolling. *(X93-38)*
   Then open **Search**, turn the iPhone on its side and back upright. **Expect:** two whole columns of tiles, nothing cut off. *(X93-41)*
   Then tap **Top Charts** near its right edge, go back, and tap **Replay '26**. **Expect:** the charts, then Apple's Replay page in the browser. *(X93-42)*
   Then open a show, scroll down to **You Might Also Like** and tap a cover. **Expect:** that show opens. *(X93-39)*
   Then play a downloaded episode, choose it in Library › Downloaded (its ⋯ › **Select**), and use the bar's ⋯ › **Remove Download**. **Expect:** "Download Kept" says it is in use. *(X93-14)*

   Then open **Settings › Ad Skipping**. **Expect:** about a screen and a half, ending in "Ad Finder" with the finder you use. Behind it: Find Ads With, the larger reader, Learned on This iPhone and **Models and Tests**; behind that: Compare Models, The PodSkipper Test, the three model libraries and External Drive. Your settings are as you left them. *(X94-01)*
   Then open a show. **Expect:** "more" and "3 New" under its cover are white and easy to read. *(X94-02)*
   Then, **on the iPad**, play an episode that has a transcript and tap the transcript button. **Expect:** the words run down to the controls, with no empty band under them. *(X94-04)*
   Then, in Ad Finder, tap **Add Larger Ad Reader…** (or **Remove Larger Ad Reader**) a little above or below its words. **Expect:** it answers. *(X94-05)*
   If you use VoiceOver: in **Settings › Playback & Audio** with **Lock Screen Shortcut** on, swipe to the card's picture. **Expect:** one stop that reads “Preview of the card”, then the episode and show. *(X94-06)*
   Then, with the larger ad reader installed, make a backup in **Settings › Backup & Restore**. **Expect:** the file is about 730 MB smaller than one made before this version. If you
   ever restore one, **expect** the larger reader to still be on in Ad Finder afterwards. *(X94-08)*

4b. **Apple's pages (Pass 96).** On **Home**, scroll past Up Next. **Expect:** Popular Shows, Now with Video, New Shows for You and Essential Listens, as in Apple Podcasts signed out.
   In **Search**, open **Podcasts in Spanish**. **Expect:** Spanish shows, not New. Open **Comedy**, tap **Top Shows**, then **Top Shows: Comedy**. **Expect:** a numbered list to 100.
   In **Search › Top Charts**, scroll to **Top Subscriber Channels** and open one. **Expect:** its logo on its own colour, its shows and episodes, About, and Website. *(X96-01)*
   A few days later, compare **New** with Apple Podcasts. **Expect:** the same sections, without you having refreshed anything.

## 2. iPhone and iPad together (10 min)

5. Add three episodes to **Up Next** on the iPhone, in an order you'll recognise. Open the iPad and wait a minute. **Expect:** the same three in the same order, after or among what the iPad already had. *(X93-20, new)*
6. On the iPad, remove one and move another to the top. Back on the iPhone after a minute. **Expect:** the same change there, and nothing else gone.
7. Play to a time you'll remember on one, pause, open the other. **Expect:** the same place.

## 3. A night and a day of ordinary use

8. Leave 3 or more long episodes waiting for Find Ads, put the iPhone on the charger and lock it overnight. **Expect:** in the morning most are done. Settings › Diagnostics › Background says what each window did, or why it did nothing. *(A1, A3)*
9. Use it normally for a day, with AirPods and with a speaker, and one phone call during an episode. Once, put the AirPods in **while an episode is playing** and scroll at that moment. **Expect:** no closing, no freezing longer than a moment, no heat in ordinary listening. If something happens, note the time. *(A4, A5, B1–B6)*

## 4. Then one file

10. Settings › Diagnostics › **Share Diagnostics…**, everything, all dates → save it to iCloud Drive › Downloads. That one file answers the rest: closings, hangs and where, CPU, writes, memory, what each background window did, and whether sync repeated itself. Do it on the iPad as well.

## Still open from the older list (only if you have time)

CarPlay and the widgets in your signed copy; Picture in Picture on AirPods; the T9 over USB-C; the model labs; publishing.
