# Agy Assignment 03 — Idle-Plaza arcade launch detection fix

Context: Kiro directed (Nov 28, 2026, playtest day, ~09:09 CST) that this fix goes to the Gemini dev seat. The finding came from Kiro's phone the same morning: in the Idle-Plaza arcade, tapping "Play OmniBrawler" shows the "OmniBrawler isn't installed" dialog even though the Brawler IS installed on the phone. The dialog and its "Open tester page" button ARE the launch wiring — the wiring landed. What is broken is the installed-app detection: it cannot see the installed Brawler. This is a post-playtest fix, not playtest-blocking — the Brawler runs standalone today.

Repo folder on the laptop: C:\Users\kiidh\Documents\GitHub\Idle-Plaza (same Documents\GitHub parent as the Plaza-Brawler folder; if it is not there, confirm the folder with Kiro before starting).

1. Find the launch-detection code: what it checks to decide the Brawler is installed (package name, intent, URL scheme, or whatever it uses). Report what it checks and why it misses an installed Brawler.
2. Fix the detection so an installed Brawler launches from the arcade Play button. Keep the "isn't installed" dialog and the tester-page fallback for when the Brawler is genuinely absent.
3. Run `flutter analyze` and `flutter test`; report the exact counts and any failures verbatim.
4. Push the branch and open the PR against Idle-Plaza main (branch name starting `fix/arcade-launch-detection`). If pushing is not possible from the seat, report the branch name and stop.
5. Summarize in under 15 lines: what was wrong, what changed, PR link, analyze/test results.

Constraints: Idle-Plaza ONLY. Do not touch Plaza-Brawler, The-Omniverse releases, or v0.3.5 — the playtest build is untouched by this work.

George verifies the report and the PR's CI afterward.
