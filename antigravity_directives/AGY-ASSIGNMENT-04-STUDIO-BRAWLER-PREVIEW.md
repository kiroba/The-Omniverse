# AGY Assignment 04 — OmniStudio S1: Brawler preview in Studio (desktop)

Context: Kiro directed (Nov 28, 2026, evening laptop session) that the Plaza build starts now — pulled forward from the Nov 30 cycle, the playtest gate being satisfied (playtest ran 12–2 PM today). The approved engine spec (Nov 27) sets the pathway Brawler, Plaza, 9x9, Spades, Hub, and the first slice is S1: preview-first Brawler in Studio (desktop). The Studio must show Brawler content exactly as the game shows it before any editing surface exists. The 3D module (flutter_scene, ruled) and the walkable Plaza ride on S3, after the preview is faithful.

Repo folders on the laptop: confirm the Studio folder with Kiro before starting (local work is `phaser_studio`; there may be no OmniStudio repo on GitHub yet — do not assume a remote). Plaza-Brawler reference folder: C:\Users\kiidh\Documents\GitHub\Plaza-Brawler. Plaza-Brawler is READ-ONLY reference for this slice.

Dependency: AGY-01 (Studio runtime test) runs first. If the Studio does not run on the laptop yet, report that and stop — S1 builds on a running Studio.

1. Port the sim as-is: `MatchEngine` is pure Dart, fixed 60 Hz, zero Flutter imports. It drops into Studio unchanged. Fixed-step `tickWith(a, b)`, seed `sha256(host_nonce || guest_nonce)`.
2. Re-aim the painter: `ArenaPainter` today holds a direct reference to the live mutable engine and reads it every paint, bypassing the read-only `MatchSnapshot`. There is no view layer — this is the one real seam. Re-implement the painter logic against a state view (the snapshot), so a Studio preview can feed it snapshots.
3. Reproduce the rest of the preview surface: stage assets and frame selector, pack manifest parsing, hit-feel timing. Honour the fallbacks — missing sprite paints the procedural fighter, missing stage paints a gradient. Stage animation runs on engine steps, not the clock: pause or hit-stop freezes the stage too, and a preview that scrubs time must step the engine, not a timer.
4. Menus are plain Flutter and are NOT part of the preview surface. No editing surface in this slice — preview only.
5. Run `flutter analyze` and `flutter test`; report the exact counts and any failures verbatim.
6. Push the branch and open the PR against the Studio repo's main (branch name starting `feat/studio-brawler-preview`). If pushing is not possible from the seat, report the branch name and stop.
7. Summarize in under 15 lines: what was built, PR link, analyze/test results, and what is still missing for a faithful preview.

Constraints: Studio repo only for code changes. Do NOT modify Plaza-Brawler, do not touch v0.3.5 or any release. Acceptance gate: Studio shows Brawler content exactly as the game shows it — same fighters, stages, and hit-feel — judged by Kiro's eyes, as always.

George verifies the report and the PR's CI afterward.
