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

To check the calendar transition behavior locally:

    TZ=America/New_York flutter test test/domain/intelligence/contribution_trend_test.dart
