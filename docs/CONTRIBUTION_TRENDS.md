# Weekly contribution comparison

The Contributions screen compares two adjacent seven-day windows from GitHub's
daily calendar. The day on which the snapshot was taken is excluded because it
may be incomplete. A cached snapshot retains its original comparison dates;
a timestamp in the future cannot move the comparison beyond today.

Each window must contain seven explicit, non-negative daily counts. Zero is a
real observation; an absent or invalid day means the comparison is unavailable.
The display reports the absolute difference, not a percentage against zero.
All processing uses the already-fetched calendar on the device. No additional
provider call, permission, scheduled sync, or server-side storage is needed.

In **Last 12 Months**, the card shows each comparison range, how many
of its seven days were observed, and a total only for a complete range.
**View comparison days** expands both groups of exact dated counts and labels
unreported days separately from observed zero. The card marks saved versus
loaded source, stays independent of heatmap paging, and updates only when
the available calendar changes. It never fetches data by itself.

To check the calendar transition behavior locally:

    TZ=America/New_York flutter test test/domain/intelligence/contribution_trend_test.dart


## Weekly consistency on Progress

**Weekly consistency** uses the most recent seven completed days above, even
if the earlier comparison week is incomplete. An active day has at least one
reported contribution; the score is active days divided by seven and rounded
to the nearest percent. Missing or negative counts leave the score unavailable
rather than change the denominator. Seven explicit zeros yield 0%. This tracks
frequency only; it is not a score of the quality, impact, or value of work.
The card retains the saved source date range and makes no provider request.

## Calendar periods and history

Last 12 Months, This Week and This Month filter the four calendar totals and the
heatmap to the same date observations, without issuing a provider request.
Weeks start on Monday. If only saved data is available, the end date remains
the saved calendar's sync date instead of claiming activity up to today.
The date bounds are shown above the calendar. A period without observations
shows a missing-data state rather than a zero total. The annual heatmap
opens on the most recent four weeks; Earlier/Later weeks page through the
whole range independently of the period totals. **Latest weeks** returns
directly to the newest four-week page for the available snapshot. It does
not change the selected period, selected inspection date, or comparison.
The pager shows and announces the exact local dates for the currently
displayed page, clipped to the selected period and the saved snapshot end,
rather than including padding dates from a partial week. Paging changes
only the visible heatmap and makes no provider request. The separate streak,
current-week context and complete-week comparison appear in the annual view.
Current Streak is derived from dated evidence, independently of overall
progress, like Profile. A reported zero can appear without an XP or Level
value, and repository metadata alone is not evidence for a zero streak.
The annual **This Week** card requires a valid calendar observation in the
current local week. It shows the contribution sum from those dates and labels
how many elapsed days were reported. A recorded zero can be shown with partial
coverage; old history alone does not imply zero for the current week.
Week, month, or year is remembered as a device display preference, including
when returning to the tab or reopening the app offline. It does not store any
snapshot, account ID, date, or page number. The annual view still reopens at the
most recent four weeks when revisiting the page. An unrecognized preference
falls back to Last 12 Months. The sample preview has no period controls.

### Read the heatmap without relying on color

The key lists all five observed bands: **0**, **1–2**, **3–5**, **6–9** and
**10+** contributions per day. Observed zero has no mark, the next three bands
use one to three dots, and peak uses a diamond. The same marks appear in the
grid and the key. Missing observations use `?`; out-of-range or future
cells use `–`. The preview key describes example bands, not actual counts.

### Find the strongest reported day
**Peak reported day** is based on positive dates in the selected period, not
just the visible heatmap page. The card includes reported coverage and labels
the source as saved or loaded. In a tie the most recent reported date is shown.
**Show peak in heatmap** opens the week page and reveals the highlighted cell
without fetching or changing the saved display period. Zero-only and
unreported windows have no peak to jump to.

### Read the daily counts without a heatmap

For saved or synced contribution data, **View daily counts** opens an exact
text breakdown of the heatmap page currently shown. The sheet names its source
and includes a localized date and exact count per row. Recorded zero is
`0 contributions`; missing observations, future dates, and padding outside
the period are labeled separately. Changing periods or paging and reopening
the sheet uses the new visible weeks. Sample preview does not offer real
daily counts. The sheet makes no GitHub requests.

After using **Inspect a date**, choose **Previous day** or **Next day** to
read adjacent dates without opening the picker again. The controls stop at
the current period’s bounds, including the saved snapshot date when offline.
They retain the difference between a recorded zero and a missing day. They
do not change the period, heatmap page, or saved preference, and they do not
request data. Use **Show date in heatmap** to move the heatmap separately.
