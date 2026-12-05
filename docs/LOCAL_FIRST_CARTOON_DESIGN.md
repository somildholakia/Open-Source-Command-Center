# Cartoon UI and Local-First Architecture

**Status:** Active implementation plan  
**Branch:** `feature/cartoon-local-first-redesign`

## Product direction

Open Source Developer Command Center should feel like a friendly, colorful contribution adventure rather than a generic AI dashboard or collaboration tool.

### Visual system

- Keep the existing Flutter design-token system and theme support.
- Use warm coral, sunny yellow, mint/teal, lilac, and sky-blue accents against accessible neutral surfaces.
- Use rounded, tactile cards with clear borders and restrained shadows; avoid excessive blur, glassmorphism, and gradients on every surface.
- Create original cartoon characters and decorative details from native Flutter drawing/widgets first. Prefer small SVG/vector assets when illustration complexity justifies them.
- Make the dashboard the first reference implementation, then migrate Activity, Contributions, Progress, Profile, Settings, and authentication in the same visual language.
- Preserve light/dark/system modes and verify readable text contrast in each.
  Test Activity's small source labels, event types, timestamps, milestone
  headings and footer against their painted backgrounds using the
  [WCAG 2.2 small-text target of 4.5:1](https://www.w3.org/WAI/WCAG22/Understanding/contrast-minimum.html).
  Keep colorful accents on badges and icons; avoid fading meaningful text.
- Motion should be purposeful and short. Honor platform reduced-motion preferences;
  never animate large areas continuously. Startup checks the saved session
  after the first frame in either motion mode, without waiting for branding.
  With reduction enabled, the artwork and status stay static, and F6 moves
  focus into view without animated scrolling.

## Responsive layout rules

- Support narrow Android devices from 320 logical pixels without horizontal overflow.
- Use wrapping layouts for chips/actions and adaptive grids based on available width, not device labels alone.
- Use safe areas, scrollable content, minimum 48dp touch targets, and text scaling that does not clip.
- Avoid fixed heights for text-bearing cards. The Home and Activity summary
  tiles share row height but can grow with text, and reduce column count if
  the available width is too small. Startup keeps its branding decorative in
  a safe scroll viewport. Allow large illustrations to shrink at narrow widths.
- Validate compact phone, regular phone, tablet, landscape, and large text scale in widget tests.

## Performance rules

- Prefer native Flutter widgets and vector/cartoon painting over a real-time 3D engine.
- Avoid adding large image/font/animation packages unless a measured need exists.
- Use lazy lists for long timelines/repositories and bounded caches for derived
  data. Activity and Home's expanded repository explorer build rows as they
  approach their respective screen's single scroll viewport. Searching, sorting
  or scrolling to the end of either loaded provider page never requests more
  data; Home's compact repository preview still shows at most three cards.
- Keep BLoC rebuilds scoped with `buildWhen`/selectors. Contributions ignores
  unrelated provider status, and reuses period totals and visited calendar
  pages for the displayed snapshot. The screen keeps at most three periods in
  memory; changing the snapshot or account/disconnecting invalidates the
  projection. Relevant saved/error status still updates immediately.
- No background timers or polling. A signed-in app with an existing GitHub
  connection may try one foreground recovery after a network-only failure. A
  complete sync re-arms this recovery; repeated returns during the same outage,
  mixed/rate-limit failures, and local preview do not retry. Explicit refresh
  stays available.
- Keep animations short and avoid shader-heavy effects on low-end devices.
  Startup overlaps independent Firebase and local-store initialization while
  preserving both readiness checks before the app reads auth or progression.
- Measure startup, frame jank, memory and scroll performance on a modest Android device before calling performance work complete.

## Local-first data policy

The app should remain useful when offline and should not require a paid application server or paid database for its core personal experience.

| Data | Source of truth | Local behavior |
| --- | --- | --- |
| Theme, preferences | Device | Persist locally |
| GitHub OAuth token | GitHub authorization + device | Keep in secure storage; never write to logs or ordinary preferences |
| Connected account metadata | Device | Persist locally; clear on disconnect |
| Repositories, activity, contribution snapshots | GitHub is authoritative | Cache normalized snapshots locally, show cached data offline, refresh on demand |
| XP, levels, streaks, achievements, quests | Deterministic local engine over normalized activity | Persist only non-derivable history and recompute derived metrics |
| User-owned notes, filters, dismissed items | Device | Persist locally where implemented. Activity saves only the main event-type category; no query, date filter, repository scope or identity is saved. |
| Firebase account | Firebase Auth | Remains an external service unless the product later adopts an entirely local-only account mode |
| Analytics/crash reporting | Optional external Firebase services | Make the trade-off explicit; allow development/local mode without requiring a paid backend |

### Storage implementation sequence

1. Inventory every persistent write and classify it as secret, preference, cache, or user-owned data.
2. Preserve `flutter_secure_storage` for GitHub credentials and avoid storing tokens in JSON caches.
3. Keep `shared_preferences` for small settings and progression metadata only.
4. Add a versioned local repository/cache abstraction for normalized GitHub snapshots. Use account-scoped keys, timestamps, schema versions, expiry, and atomic replacement.
5. Cache successful responses only. On a network/API failure, return a typed error plus the last known snapshot when one exists; always show when data is stale.
6. Clear account-scoped snapshots and progression when the user disconnects or requests local-data deletion. Do not silently erase data when the network is unavailable.
7. Avoid Firestore or a custom backend for core app storage. Firebase Auth is still external; GitHub data still needs network access to refresh.

SharedPreferences is suitable for small JSON snapshots only while their size remains bounded. If the cache grows into large timelines or repository histories, migrate that cache to SQLite behind the same interface rather than allowing preference files to grow without limit.

## Definition of done

- Cartoon visual language is consistent across all screens, not just the dashboard.
- No known overflow at 320dp; responsive tests cover narrow and large layouts.
- Existing authentication, GitHub authorization, theme selection, and progression behavior remain intact.
- Offline launch shows cached data when available and honest empty/error states otherwise.
- No secrets appear in source, logs, preferences, screenshots, or analytics.
- `dart format`, `flutter analyze`, the complete test suite, and a debug APK build pass in an environment with Flutter installed.
- A human checks the app on an Android emulator/device in both light and dark themes.

## Privacy and offline acceptance checklist

- [x] Provider response snapshots are versioned and scoped to the connected provider account.
- [x] A transient refresh failure keeps last-known normalized data visible and marks it stale.
- [x] Explicit GitHub disconnect clears the active account's snapshots.
- [x] App sign-out clears the active provider account's snapshots as well as disconnecting its token.
- [x] Confirm all cache lifecycle tests pass on the current pull-request head.
- [x] Clear disconnected account progression history without affecting other accounts.
- [ ] Manually verify disconnect cleanup and account switching on Android.
- [ ] Verify offline startup and refresh behavior on an Android emulator.
- [ ] Verify compact-phone and tablet layouts in both light and dark themes.
- [ ] Confirm the full formatting, analyzer, and test workflow passes before merge.

The cache is intentionally limited to small normalized snapshots (512 KiB per
snapshot). It is not a database for unbounded timelines. If history grows, add
SQLite behind the cache abstraction rather than moving user data to a paid server.
OAuth credentials must remain in secure storage and must never be written to
these JSON snapshots or ordinary preferences.
