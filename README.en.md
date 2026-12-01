<p align="center">
  <img src="docs/icon.png" width="128" alt="Claude Ring icon">
</p>

<h1 align="center">Claude Ring</h1>

<p align="center">
  <samp>Claude usage limits and Claude Code status in your macOS menu bar</samp>
</p>

<p align="center">
  <a href="https://github.com/antonsiekmann/Claude-Ring/releases/latest"><img src="https://img.shields.io/github/v/release/antonsiekmann/Claude-Ring?style=for-the-badge&label=version" alt="Version"></a>
  <img src="https://img.shields.io/badge/macOS-26%2B-000000?style=for-the-badge&logo=apple&logoColor=white" alt="macOS 26+">
  <img src="https://img.shields.io/github/last-commit/antonsiekmann/Claude-Ring?style=for-the-badge&label=last%20update" alt="Last update">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/antonsiekmann/Claude-Ring?style=for-the-badge" alt="License"></a>
</p>

[Deutsch](README.md)

A macOS menu bar app (macOS 26 or later) that shows how much of your Claude usage limit is left and
whether Claude Code is working right now. The app follows your system language (English or German).

> Claude Ring is an unofficial project and not affiliated with Anthropic. Claude and Claude Code are
> trademarks of Anthropic.

## Install

[**Download ClaudeRing.dmg**](https://github.com/antonsiekmann/Claude-Ring/releases/latest/download/ClaudeRing.dmg)
(latest version, Apple silicon and Intel), open it and drag “Claude Ring” onto “Programme”
(Applications); the disk image window shows where with an arrow. Older versions and changes are listed
under [Releases](https://github.com/antonsiekmann/Claude-Ring/releases).

Requirements: macOS 26 or later, Claude Code installed and signed in (run `claude` once in Terminal).

The app is ad-hoc signed, not notarized by Apple. So macOS blocks its first launch once: close the
message with “Done”, then go to **System Settings ▸ Privacy & Security ▸ Open Anyway** and confirm.
Alternatively, in Terminal: `xattr -dr com.apple.quarantine "/Applications/Claude Ring.app"`.

A **welcome window** then checks that Claude Code is signed in (and notices a sign-in in Terminal by
itself), sets up the status dot and the login item with one click and finally shows where the icon
sits in the menu bar. If the app was opened straight from the disk image, it offers to move it into
Applications. Open it again any time via **right-click ▸ Setup…** or **Settings ▸ General**.

## What it shows

- **Menu bar:** a ring with the share of the current 5-hour session that is left, next to the number,
  e.g. `◔ 87%`. Only the ring changes color: green, orange from the warning threshold, red from the
  critical threshold (80 and 95% used by default; the same thresholds trigger the notifications). In
  the middle of the ring sits a **status dot** for Claude Code:
  - coral, filled and pulsing: Claude Code is working (calm with Reduce Motion and in Low Power Mode)
  - yellow, half filled: Claude Code is waiting for your answer (a question, or a permission prompt
    that Claude Code reports as unanswered after 6 seconds)
  - green, a ring: idle
  - no dot: no Claude Code session is running

  Every state has its own shape, so it reads without color too. With several sessions, yellow wins
  over coral over green.

  Instead of the share, the number next to the ring can show what Claude Code would have cost today
  at API list prices (`◔ $12`, with cents below $10), the time until the session resets (`◔ 1:23`) or
  how long Claude Code worked today (`◔ 1:19`); the ring keeps showing what is left. Choose it under Settings ▸ Menu Bar ▸ Value.
- **Notification when Claude Code is waiting:** when a session has been waiting 10 seconds for an
  answer or approval, a notification names its project folder. Claude Code itself reports an open
  approval only after 6 seconds, so for approvals the notification comes about 16 seconds after the
  prompt. It leaves Notification Center as soon as the session continues. Clicking it brings the
  session's terminal or editor to the front, in iTerm2 and Terminal with its window and tab (see
  [Claude Code status](#claude-code-status)); for background sessions it opens the popover. Can be
  turned off under Notifications ▸ Claude Code.
- **Notification when Claude Code is done:** when a session is done after working at least a minute
  (adjustable from 30 seconds to 5 minutes), a notification names its project folder and how long it
  worked, e.g. “claude-ring · after 12 min”. See [Claude Code status](#claude-code-status).
- **Context nearly full:** shortly before Claude Code compacts a session's conversation on its own, a
  notification comes once: from 90% with a context window of 1 million tokens, from 72% with 200,000.
  After a compaction it can come again. Can be turned off under Notifications ▸ Claude Code.
- **Budgets and summaries:** optionally, Claude Ring tells you once a day when Claude Code used more
  than an amount you set at API prices, and once a week when the cost since the weekly limit's last
  reset passes a weekly budget of its own; after the weekly limit resets it sums up the
  week: the weekly limit's peak, the week's tokens and cost. At the start of a month an optional
  monthly summary compares the month before at API prices with the subscription, when Claude Ring
  knows every day of it; during a pause it waits up to a week. In the evening an optional daily
  summary arrives, from 8 PM by default (adjustable from 4 PM to 11 PM): the day's cost at API prices,
  its tokens and working time and, as far as the limits' history knows, how much of the weekly limit
  was used today. If the Mac is asleep at that time, it comes after waking; if Claude Code hasn't done
  anything by then, none arrives. When a pause, the quiet hours or the sleeping Mac hold it past
  midnight, “Yesterday with Claude Code” comes the next morning until noon with the whole day
  before; if the chosen time lies in the quiet hours, the settings point it out. When the weekly reset
  falls into a pause or the quiet hours, the weekly summary comes afterwards, up to a week later. Under
  Settings ▸ Cost, off by default.
- **Project budgets:** under Settings ▸ Cost, any project of the last 30 days can get a budget of
  its own per calendar month. When its cost at API prices since the first of the month passes it,
  “Project budget exceeded” comes once that month; after the budget is raised it can come again the same
  month. Clicking it opens the statistics with the project chosen; below its name stands the month so
  far, such as “Budget: 212 of $200 this month”, as in its project row's tooltip.
- **Expensive sessions:** optionally, a notification comes once per session when a running Claude Code
  session, subagents included, cost more than an amount you set at API prices; clicking it brings its
  terminal forward. Under Settings ▸ Cost; needs the status display under Claude Code, off by default.
- **Claude status:** when Anthropic's status page reports a problem, the popover shows a calm note
  with the newest incident and a link to the status page; a notification is optional. See
  [Claude status](#claude-status).
- **Popover (click):** a large ring for the session with a reset countdown, cards for the weekly limits,
  weekly usage by area, Claude Code's token usage with its value at API prices, and the running Claude
  Code sessions. Next to each session stands what it would have cost at API prices so far and how full
  its context is, in orange when it will be compacted soon; before the cost stands the model of its
  latest answer when the project name leaves room. Clicking a session brings its terminal or editor to
  the front, in iTerm2 and Terminal with its window and tab, right-clicking shows its transcript in
  Finder. In the popover, ⌘R refreshes, ⌘, opens the settings and Esc closes it; the buttons' tooltips
  name the shortcuts. When it opens, the popover has the keyboard right away without bringing Claude Ring
  to the front; a click elsewhere closes it, also on another menu bar item or in another Claude Ring
  window. The first button in the footer opens the statistics. Dragged away from the menu bar, the
  popover stays open as a small window above the others; it closes with its close button, a click on the
  icon or the shortcut.
- **Forecast:** below the session ring, when the limit will likely be reached at the pace so far
  (“Limit expected at 4:40 PM”) or that it lasts until the reset; the weekly card does the same for the
  week (“Expected to run out Wed 2:00 PM”). Optionally, a notification comes about 30 minutes ahead.
- **Daily allowance:** the weekly card shows how much of the weekly limit today gets when the rest is
  spread evenly: as the day began, it gets what was left divided by the time until the reset in days
  (at least one); less today's use from the history, that reads like “Spread evenly: about 4% for
  today”. If today used more, it says “Already used 12% today, more than an even spread allows”.
  Without today's use, the line gives the share per day from now on (“Spread evenly: about 9% per
  day”). Only what was added after midnight counts as today's use; what grew between the last
  reading the evening before and the day's first one, such as overnight with the screen locked, doesn't
  count for the day.
- **Keyboard shortcut:** if you like, ⌃⌥⌘C (or ⌃⌥⌘U, ⌃⌥⌘ Space) opens and closes the popover from any
  app, without an Accessibility permission. Off by default; turn it on under Settings ▸ General.
- **Shortcuts:** the actions “Get Claude Usage”, “Claude Code API Cost” (optionally for one project),
  “Claude Code Working Time”, “Claude Code Daily Summary”, “Get Claude Status”, “Open Claude Ring
  Statistics” and “Pause Claude Ring Notifications” are available in the Shortcuts app, in Spotlight
  and for Siri, for example to pause notifications during a meeting.
- **Statistics (right-click ▸ Statistics…):** a window with Claude Code's last 7 or 30 days: cost per day by
  model, project or type of token, projects, git branches and models with their share, the most expensive sessions and answers
  with their course, the weekly limit per week, what the prompt cache
  saved, when Claude Code works, the
  value compared with your subscription, Claude's incidents of the last 30 days, a summary to copy and
  share, as text or as an image, a CSV export and a PDF report, for all projects together or a single
  one; a menu jumps to a card and hides cards.
- **Pace mark:** a thin mark on the ring and the weekly bars shows how much would be left until the
  reset at an even pace. If the bar ends before it, you're using it faster than evenly. Can be turned
  off under Settings ▸ Popover.
- **Pause notifications (right-click):** for 1 hour, 4 hours or until 8 o'clock tomorrow; every
  notification also offers “Pause for 1 Hour”. Budgets, expensive sessions, the summaries and the
  new version notice come after the pause if they still apply; everything else that comes up during the pause
  is dropped. The test notification still comes. The popover shows the pause below its title, and the
  settings show it with a button to resume.
- **Quiet hours:** under Settings ▸ Notifications ▸ Quiet Hours you can turn off notifications at a
  fixed time every day, by default from 10 PM to 7 AM, to the minute and also across midnight. As during
  a pause, budgets, expensive sessions and summaries come afterwards if they still apply, so a weekly
  budget passed at 11 PM is reported at 7 AM, and a daily summary at 10 PM comes the next morning as a
  look back at the day before. The popover and the right-click menu show “Quiet hours until 7:00 AM”.
  Off by default.
- **Menu (right-click):** Settings…, Statistics…, Refresh Now, Check for Updates…, Setup…, Pause
  Notifications (with notifications on), Quit.

## Where the data comes from

The app reads the OAuth token that **Claude Code** keeps in the keychain under
`Claude Code-credentials` and calls the endpoint Claude Code uses for `/usage`:

```
GET https://api.anthropic.com/api/oauth/usage
Authorization: Bearer <token>
anthropic-beta: oauth-2025-04-20
```

It reads the token through `/usr/bin/security`, the tool Claude Code creates the item with, so macOS
doesn't ask for your keychain password. The token stays in memory only and never shows up in logs; the
app never stores, changes or renews it. When it expires, running `claude` once is enough: the app
checks the keychain every 30 seconds (without asking Anthropic) and fetches as soon as the sign-in is
back.

The plan name in the popover, such as “Ultra” or “Max 20x”, comes from the account profile Claude Code
fetches on every start and keeps in `~/.claude.json` (`oauthAccount`, read only). The plan fields in
the keychain date from sign-in and miss later upgrades, so they are only a fallback.

Anthropic limits `/api/oauth/usage` strictly and sometimes answers HTTP 429 for a long time. Claude
Ring then waits 5 to 30 minutes, honors `Retry-After` and shows the last data with a calm hint. A “!”
in the menu bar only appears when you can do something, or when the data is older than 15 minutes.

### Token usage and API cost

The “Token usage” card shows how many tokens Claude Code used on this Mac and what they would have
cost on the API: for the current session (the same 5-hour window as the ring), today, the current week
(up to the weekly reset), the calendar month so far and the last 30 days; the month's tooltip compares
it with the subscription and, from the third day on, projects it to the whole month at the pace so far,
such as “Projected for the month: about $1,900, 19 times your subscription”; today's names the day's
three most expensive projects and its working time, the week's its three most expensive projects and
how it compares with the week before up to this point, such as “Previous week up to this point:
$412.00 (+23%)”. A row's tooltip lists input, output, cache writes and
cache reads, and the cost per model. Below it stands the pace: what the last hour cost. With a daily
or weekly budget (Settings ▸ Cost), a bar each shows how much of it today or since the weekly limit's
last reset used (like the notification), orange from 80% and red from 100%.

**Per session:** the “Claude Code” card shows what each running session would have cost so far,
subagents included, and below it how full its context is: the tokens of the latest request of its main
conversation against the model's context window (200,000 or 1 million tokens). Subagents don't count
here, as they have a context of their own. Claude Code keeps about 45,000 tokens free for the answer
and a buffer, so it compacts at about 95% of 1 million and 77% of 200,000 tokens; 10 points before
that the value turns orange. The tooltip lists tokens, context and model. Sessions and transcripts
are matched by the session ID that the status dot's hook records. Until anything of a session has been
read, such as right after it started, it shows without these values.

- **Source:** the transcripts Claude Code writes anyway (`~/.claude/projects/**/*.jsonl`, subagents
  and workflows included). The app reads only the counts in `message.usage` plus an answer's model, git branch and
  time, never any input or content, and stores none of it on disk. Claude Code writes each answer
  several times; it counts once (`message.id` and `requestId`).
- **More profiles:** if you also start Claude Code with a config folder of its own
  (`CLAUDE_CONFIG_DIR=~/.claude-work`), add it under Settings ▸ Claude Code ▸ More transcript folders;
  the app then reads its `projects` subfolder too, and the popover, the statistics, notifications,
  Shortcuts and “Show Transcript in Finder” use all folders together. The same project in two profiles
  counts as one, an answer in two folders once.
- **Prices:** API list prices in US dollars as of 30 November 2026, as on the
  [pricing page](https://platform.claude.com/docs/en/about-claude/pricing) and in Claude Code's own
  model catalog. The math follows Claude Code's `/cost`: 5-minute and 1-hour cache writes, per-model
  cache reads, fast mode, 1.1× for US-only inference, $0.01 per web search, and Haiku 5.5's higher
  prices above 100,000 prompt tokens. Unknown models are estimated from their family, which the tooltip
  mentions.
- **Limits:** Claude Code on this Mac only, no chats on claude.ai. Claude Code deletes its transcripts
  after 30 days (`cleanupPeriodDays`); with a shorter setting, more is missing. The amount is a
  comparison: with a subscription you don't pay it.
- **Cost:** at launch the app reads the last 30 days of transcripts once, in parallel (about half a
  second for 750 MB), then every two minutes and when the popover opens only what was added. With
  token usage turned off under Settings ▸ Popover and the menu bar not showing “Cost today”, it reads
  the transcripts only when you open the statistics window, and the sessions show without cost and
  context.
- **In the menu bar:** “Cost today” under Settings ▸ Menu Bar ▸ Value shows today's amount (since
  midnight) next to the ring, in whole dollars, with cents below $10. It follows the scan every two
  minutes and starts over at $0 at midnight; while the transcripts are read for the first time, it
  shows “…”. “Cost this session” likewise shows the amount since the current 5-hour session began, over
  the same span as the popover's “Session” row; without a running session it shows the share. “Week
  resets in” counts down to the weekly limit's reset, as `5:03` under a day, else compactly in days
  and hours (`3d 4h`).

### History and forecast

With every successful refresh, the app remembers the session and weekly usage, only percentages and
reset times, in its preferences. An unchanged value only extends the current pause; older values are
thinned out (one per ten minutes after six hours, one per hour after a day) and dropped after eight
days, so a week takes about 12 KB (refreshing every 5 minutes). It costs no extra requests. After an
account switch the history starts over, and so it does after “Delete Collected Data…”.

- **Forecast:** from the values of the current window (reset minus 5 hours or 7 days), the app
  estimates the pace with a least-squares line and works out from the current value when 100% would be
  reached. Pauses count with their length, values from before a reset not at all. It shows once there
  are two values at least ten minutes apart, and only while usage grows. For the weekly limit it needs
  a day with its night: values over 24 hours, or else what was used before the first value counts as
  spread evenly since the reset. On the first day of a week there is no forecast; a busy morning says
  nothing about seven days.
- **Notification:** under **Settings ▸ Notifications ▸ Forecast** (off by default), “Session limit
  expected at 4:40 PM” comes about 30 minutes before the expected time, at most once per session and
  only when that is before the reset. The app checks with every new value, so it may come up to one
  refresh interval later. The weekly limit has a switch of its own there: “Weekly limit
  expected to be reached tomorrow at 2:00 PM” comes up to a day ahead, once a week and likewise only
  when that is before the reset.
- **Chart:** the history also shows as a chart, the session over the last 24 hours and the week over
  the last 7 days, with resets as dashed lines. Times without readings (Mac asleep, app not running)
  are bridged by a straight line; only a reset breaks it. With a forecast, a sloping dashed line
  continues the session and the week: to 100% at the expected time, or to the reset at the value
  expected then. It is part of the statistics window.
- **Weekly limit per day:** below it, a bar per day shows how much of the weekly limit each of the last
  7 days used, by calendar day in local time. After a reset the new week counts from 0; a drop without
  a reset, such as after a change of plan, doesn't count as usage. Usage is recorded only while the app
  is running: a day without a refresh shows a dash, and what was used meanwhile counts toward the next
  day with a refresh. If the value is the same before and after such days, they show 0%.

### Statistics

**Right-click ▸ Statistics…** (or **Window ▸ Statistics…** while one of the app's windows is open)
opens a window with the last 30 or 7 days, today included. It uses the same transcripts, prices and limits
as the “Token usage” card, and it can be resized.

- **Period:** the “7 days | 30 days” switch next to the project picker sets how far back the cards
  from the transcripts reach; the subtitle, the summary, the image, both CSV exports and the PDF report
  follow it and name the period, the files also in their names. Months, weeks, the year overview, the
  limits' history, the weekly limit per week and the incidents keep their own spans; “Your
  subscription's value” always compares the last 30 days with the monthly price and says so with “7
  days”. The choice is kept across relaunches.
- **Project:** the menu next to the title (“All Projects”, then the 30 days' projects, the most
  expensive first) limits the window to one project; clicking a row of the “Projects” card chooses it
  as well. Cost per day, working time, branches, models, “What if…”, sessions, most expensive answers, prompt cache and the heat map then
  show only its answers. “Projects”, “Your subscription's value” and the cards from the daily totals
  are hidden meanwhile, as the subscription and the daily totals can't be split by project; the limits'
  history stays. The summary, both CSV exports and the PDF report then cover the project. Answers without a project
  folder count only under “All Projects”. The choice stays while Claude Ring runs, also with the window
  closed; clicking “Project budget exceeded” chooses its project, clicking a notification about the
  daily or weekly budget, a summary or an expensive session that ended shows all projects again.
- **Cards:** the menu with the list symbol next to the project picker lists the cards the window shows
  under “Jump To”; choosing one scrolls to it. Under “Show”, a checkmark hides or shows each card, also
  across relaunches, and “Show All Cards” brings them all back.
- **Cost per day:** bars stacked by model, with the 30-day total, today and the tokens above them. The
  four most expensive models get a color each, the others show in gray as “Other”. Resting the pointer
  on a day lists its models with their amounts. The “Model | Project | Type” switch splits the bars by
  project instead, with the four most expensive projects in color, or by type of token: input, cache
  writes, cache reads and output at the model's list prices, with the surcharges for fast mode, US-only
  inference and web searches in gray on top. With a project chosen, it offers “Model | Type”. Below it stands when the built-in list
  prices are from, such as “List prices as of November 30, 2026”; “View Prices” opens Anthropic's
  current pricing page. “Built-in Prices” shows the prices the app uses as a table: every model with
  input, output, cache writes (5 minutes and 1 hour) and cache reads in US dollars per million tokens,
  a second line for Haiku 5.5's prompts over 100,000 tokens, plus fast mode, US-only inference, web
  searches and how the app estimates unknown models.
- **Working time:** how long Claude Code worked, in the 30 days, today and on average per working day,
  the cost per working hour at API list prices and a bar per day. It adds up the gaps between
  consecutive answers of the same session, subagents included; a gap over 5 minutes is a pause, and
  sessions at the same time count each on their own. Below it, the timeline of the day under the
  pointer, or of today, shows when Claude Code worked on which project: a row per project with bars
  from 0:00 to 24:00. “By project” lists each project's working time in the 30 days with its share;
  together they add up to the 30 days' working time.
- **Your subscription’s value:** for example “30 days at API prices: $1,840 – 9 times your
  subscription”. You enter the monthly price in US dollars in the window. Without one, the list price
  of Pro ($20), Max 5x ($100) or Max 20x ($200) applies; for other plans the comparison appears once
  you enter a price.
- **Weeks:** cost and tokens of the last up to 8 calendar weeks from the same daily totals, each with
  its change against the week before in small type (“+23%”, “−12%”; the tooltip names its amount). The
  current week compares with as many days of the week before; without cost in the week before, or
  while either week isn't fully recorded, the change is left out. A week starts on the first weekday
  set in System Settings.
- **Months:** cost and tokens of the last up to 12 months, each with its change against the month
  before in small type (“+23%”, “−12%”; the tooltip names its amount). The current month compares with
  the month before up to the same day and time of day; without cost in the month before, or while
  either month isn't fully recorded, the change is left out. For this, Claude Ring keeps each day's totals
  in `~/Library/Application Support/ClaudeRing/daily-costs.json`, whether or not Claude Code has
  deleted its transcripts since. A day keeps its highest value; the current month says “so far” and,
  from its third day, what the whole month comes to at that pace (“Projected: about $1,900”) when all
  of its days are recorded; one known only in part says “incomplete”. “Export Months as CSV…” saves all recorded months with cost,
  tokens and whether the month is over and fully recorded.
- **Year overview:** the last 53 weeks from the same daily totals as a calendar, a column per week and
  a row per weekday. The stronger a day, the more it cost; the four steps split the days with Claude
  Code into quarters, so a single expensive day doesn't fade all the others. Days without Claude Code
  are light gray, days not recorded only outlined. Above it: the days with Claude Code, the longest and
  the current streak of consecutive days with a cost, the most expensive day, and the total of all
  recorded days, such as “$9,876 · Total since Feb 2”; a day not recorded ends a streak. Resting the pointer on a day shows its date and cost.
- **Projects and models:** cost, tokens and share, the most expensive first. A project is named after
  the folder Claude Code was started in (the shortest working folder in its transcripts); the tooltip
  shows the path and the tokens by kind, and for a project with a budget how much of it this month has
  used.
- **Branches:** what Claude Code cost on each git branch, with tokens and share, the most expensive
  first; the six most expensive get a row each, the others share one. Each answer counts for the branch
  Claude Code writes into its transcript with it (`gitBranch`), so a session that switched branches is
  split across them. Under “All Projects” each branch carries its project, such as “claude-ring ·
  main”; with a project chosen, only its branches show. Answers without a branch (outside a Git
  repository, on a detached HEAD and from older versions of Claude Code) come last as “No branch”.
- **What if…:** what the same tokens would have cost if every answer had used Fable 5.2, Opus 5.5,
  Sonnet 5.5 or Haiku 5.5, with the difference to the actual amount, such as “−$463.22”. It uses each
  model's list prices, without the surcharges for fast mode and US-only inference. It compares prices,
  not results: another model would have answered differently.
- **Prompt cache:** the share of prompt tokens read from the cache and what that saved: the cache reads
  at the model's normal input price minus their cache price. Below, what writing to the cache cost
  extra, and the balance of both.
- **Sessions:** how many there were in the 30 days, what one cost on average, the share of the cost
  that fell on subagents, and the five most expensive with project, period, model, tokens and cost.
  Subagents count for the session that started them. Clicking a session, or “Show Timeline” in its
  context menu, shows its course: a bar per answer for its cost, the subagents' in a second color, and
  below them the main conversation's context as a line, marked “compacted” where it fell to less than
  half from one answer to the next, with the answers, duration, cost, most expensive answer and
  largest context. Right-clicking shows a session's transcript in
  Finder (`~/.claude/projects/<project>/<session ID>.jsonl`) without opening it.
- **Most expensive answers:** how many answers there were in the 30 days and what one cost on average,
  and below them the five most expensive single answers with time, project, model, tokens and cost;
  estimated prices are marked. The tooltip splits an answer into input, cache reads, cache writes and
  output, each with its tokens and cost at list prices, plus surcharges such as for fast mode. A
  sentence explains why answers get expensive: each one reads the whole conversation so far again,
  mostly from the cache, until “/compact” or a new session resets the price. Right-clicking shows the
  session's transcript in Finder.
- **When Claude Code works:** a heat map of the cost by weekday and hour in local time; the stronger
  the cell, the more.
- **Limits' history:** the chart from the section “History and forecast” with the weekly limit per
  day, and below it how often the
  session limit was used up in the last 7 days. “Export History as CSV…” saves every reading with the
  session, the week and their resets, in local time as ISO 8601.
- **Weekly limit per week:** a bar per week for the last up to 12 weeks: how much of the weekly limit
  the week used up to its reset, colored like the popover's weekly bar; the current week says “so far”.
  For this, Claude Ring keeps each week's highest level and the plan at every reset, for a year, in
  `~/Library/Application Support/ClaudeRing/weekly-peaks.json`. With at least 4 complete weeks on the
  current plan, a hint roughly estimates whether a smaller plan would have been enough (such as “Max 5x
  would probably have been enough in these weeks: at most 18% of your weekly limit”) or a larger one
  would give more room, taking the weekly limits as roughly Pro 1, Max 5x 5 and Max 20x 20. Session
  limits aren't included, and Anthropic's actual limits may differ. Weeks with a change of plan don't
  count for the hint. “≥” before a value means Claude Ring didn't see the last hours before the reset;
  the hint suggests a smaller plan only when every one of the weeks was seen to its end.
- **Incidents at Claude:** the incidents status.claude.com reported in the last 30 days, newest first,
  with name, impact (symbol and color as in the popover's note), start and end or “ongoing”, duration
  and the affected parts such as claude.ai or Claude Code; above them how many there were, their total
  duration (incidents at the same time once, only the time within the 30 days) and the longest.
  Clicking one opens it on the status page. The window asks
  `https://status.claude.com/api/v2/incidents.json`, with nothing about you and only while it is open;
  with “Show incidents at Claude” off, the card is hidden.
- **Copy and share the summary:** “Copy Summary” puts the main numbers on the clipboard as text: the
  30 days' cost and tokens, the top project and model with their share, what the prompt cache saved,
  and the plan. The menu next to it shares this text or an image, for example with Messages or
  AirDrop, or copies the image. The image (1200 × 630 points, a PNG) shows the 30 days' cost in large
  type, a bar per day, tokens, working time, and the top model and project with their share; it is
  always light. With a project chosen, all of it covers the project.
- **Export as CSV…:** one line per day and model with the date (ISO 8601), model, input, output, cache
  writes, cache reads and the cost in US dollars, with a dot as the decimal separator.
- **Export Working Time as CSV…:** one line per day and project with the date (ISO 8601), the
  project, the working time in hours with two decimals and the project's cost that day at API list
  prices, for example to bill a client for the time.
- **Save Report as PDF…:** a report of the 30 days on A4 pages, for an expense report or to bill a
  client: period, project, creation date and plan, cost at API list prices, tokens, working time,
  answers and sessions, the cost per day by model, tables per model and project with totals, and the
  most expensive branches and sessions. A note says that the amounts are API list prices, not what a
  subscription costs. The report is always light and its text stays searchable; with a project chosen,
  it covers only that project.

With the card hidden in the popover, the app reads the transcripts only when the window opens and when
it comes to the front again.

### Claude status

Every 10 minutes while the display is on and unlocked, and when the popover opens (at most once a
minute), the app asks Anthropic's public status page:

```
GET https://status.claude.com/api/v2/summary.json
```

No sign-in and nothing about you, no cache and no cookies; one request is about 8 KB. When the page
reports a problem or an open incident, the popover shows a calm note, such as “Claude: partially
degraded” with the newest incident's name (in English, as Anthropic writes it), its stage and “Open
Status Page”. “Hide” puts the note away until a new incident comes up or things get worse, so a long
incident about another product doesn't stay in the way. When the page can't be reached, the app shows
and sends nothing, and an answer older than 30 minutes goes away. Under Notifications ▸ Claude status
you can get a notification per new incident (not for those already going on at launch) and one once
an incident is resolved or a maintenance has ended, which replaces the earlier one in the Notification
Center; you can also turn the check off entirely there.

## Keyboard shortcut and Shortcuts

**Keyboard shortcut to open** (Settings ▸ General, off by default): one of ⌃⌥⌘C, ⌃⌥⌘U or ⌃⌥⌘ Space opens
and closes the popover, even while another app is in front. The choice is limited to combinations that
macOS and common apps leave free; window managers like Rectangle use ⌃⌥ with a letter, and ⌃⌥ Space
switches the input source. The app registers the shortcut with Carbon's `RegisterEventHotKey`: macOS
passes it only this one combination and no other keystrokes, so no Accessibility permission is needed.
While the popover is open, the app notices mouse clicks in other apps to close it on a click elsewhere,
but no keystrokes; this needs no permission either. While the shortcut is active, other apps don't
receive the combination. If another app already has it, or macOS uses it itself, the settings say so
below the switch and try again the next time they open.

**Shortcuts:** seven actions for the Shortcuts app, Spotlight and Siri, with phrases in English and
German (such as “Check usage with Claude Ring”, “Claude Ring cost today”, “Claude Ring working time” or
“Check status with Claude Ring”):

- **Get Claude Usage** answers with a short text, such as “Session: 87% left. Resets in 2 hours and
  14 minutes. Week: 36% left. …” (used instead of left when the menu bar shows “Used”), and returns
  the values one by one: session and week used and left in percent, both reset times and when the data
  was fetched.
- **Claude Code API Cost** for today, 7 days, this month or 30 days returns the amount in US dollars,
  the tokens and a sentence about them. Among its further options it can be limited to one of the last
  30 days' projects; the sentence then names the project.
- **Claude Code Working Time** for today, 7 days, this month or 30 days answers, for example, “Claude
  Code worked 3 hr, 12 min today.”, measured like the statistics, and returns the minutes and the
  hours one by one.
- **Claude Code Daily Summary** answers at any time of the day with the daily summary's text: the cost
  at API prices, tokens, working time and, as far as the history knows, the share of the weekly limit;
  if Claude Code hasn't done anything today, it says so.
- **Get Claude Status** answers like the popover's note, such as “Claude is running normally” or with the incident and its newest update, and returns the state, headline, incidents and
  time one by one. When the status page's last answer is older than a minute, it asks again.
- **Open Claude Ring Statistics** opens the statistics window.
- **Pause Claude Ring Notifications** for 1 hour, 4 hours, until tomorrow morning, or resumes them; if
  the quiet hours still hold notifications afterwards, the answer says so.

They run in the app itself and answer with the data it has: no extra request to Anthropic (apart from
the public status page), and the cost, working time and daily summary only while the app reads the
token usage anyway. If Claude Ring
isn't running, macOS launches it.

## Claude Code status

The status dot needs a small hook. Set it up in the welcome window, in **Settings ▸ Menu Bar** or in
**Settings ▸ Claude Code ▸ Set Up**. The app

1. creates `~/Library/Application Support/ClaudeRing/claude-ring-hook.sh`,
2. backs up `~/.claude/settings.json` once, before its first change, to
   `…/ClaudeRing/Backups/settings-original.json` (never replaced),
3. registers the script as a hook for a few events. All other settings and hooks, their order and the
   file's format stay exactly as they were.

The script writes one small file per session to `…/ClaudeRing/Sessions/` with the event, session and
process ID, start and current folder, tool name, notification type, start or end reason, the error
code of an aborted answer and the session kind, never any input or content. It prints nothing and
always exits successfully, so it can't disturb Claude Code. “Remove” takes everything out again.

In the popover, clicking a session brings the app it runs in, its terminal or editor, to the front and
closes the popover; the tooltip names the app. In iTerm2 and Terminal the session's window and tab come
forward too, as for a click on a notification, with the same question from macOS the first time. As with
the notification, Claude Ring first checks that the process ID still belongs to the session, since macOS
reuses them. Background sessions don't run in such an app, so their rows can't be clicked.

Sessions inside tmux run under the tmux server rather than in the terminal. For them, Claude Ring asks
the session's server through its socket, never the default server, which terminal shows the session right
now. That terminal comes forward, in iTerm2 and Terminal with its window and tab, and tmux switches it to
the session's window and pane. If several terminals show the session, the one used last wins; if none
does, say after `tmux detach`, its row can't be clicked. Claude Ring tells that a session runs in tmux by
the `TMUX` and `TMUX_PANE` variables tmux gives the process. It asks a server only through a socket you
own in a folder nobody else may write to, and only while the process behind it is your tmux. It runs the
`tmux` the server runs on, otherwise the one in `/opt/homebrew/bin`, `/usr/local/bin`, `/usr/bin` or
`/opt/local/bin`, and only if the program and its folder belong to root or you and nobody else may change
them.

Sessions in Orca run in Orca's background process “Orca Agents” rather than in the app. While Orca runs,
clicking their row brings Orca to the front; the tooltip says “Show in Orca”. For a session in one of
Orca's terminals, Orca switches to its tab (`orca terminal switch`); after a restart of Orca, which hands
out new handles, Claude Ring finds the tab by its pane in `orca terminal list`. Orca's CLI can't show a
chat itself, so for a chat Orca opens the worktree it runs in (`orca agent show`, `orca worktree
activate`). If tmux runs in one of Orca's terminals, Orca switches to that terminal and tmux to the
session. While Orca isn't running, the row can't be clicked. Claude Ring counts a session as Orca's only
if Orca's background process comes before any other app among its parent processes, and only then reads
`ORCA_TERMINAL_HANDLE`, `ORCA_PANE_KEY` and `ORCA_AGENT_SESSION_ID`; an editor you start from one of
Orca's terminals inherits these variables but counts as an app of its own. Apart from these three and
tmux's two, Claude Ring looks at no environment variables; it never reads the tokens and pairing codes
Orca gives its agents. It runs only the `orca` CLI from the bundle of the Orca that runs, only if the
script and its folders up to the bundle belong to root or you and nobody else may change them, and with
no Orca variables in its environment.

**Done notification:** when a session goes from working back to idle after working at least the time
set (1 minute by default), “Claude Code is done” names the project folder and how long it worked;
while the app reads the token usage, it also names what the answer cost at API prices, subagents
included. The
whole answer counts, minus the time Claude Code waited for you; an answer that ends in a question is
left to the waiting notification. When the usage limit or an API error ended the answer, the
notification says “Claude Code hit the usage limit” or “Claude Code was interrupted”. None comes after
you interrupt with Esc (Claude Code reports that as idle only a minute later), for background sessions,
or for work that was already running when the app started. It comes 5 seconds after the end, so an
answer that goes on right away (say, because of a Stop hook) sends none, and it leaves Notification
Center once the session works again or ends.

**Clicking a notification:** for “Claude Code is waiting for you”, “Claude Code is done”, “Context nearly
full” and an expensive session that still runs, a click brings the session's terminal or editor to the
front, even after the session ended while its tab is still open; Claude Ring itself stays in the
background. In iTerm2 and Terminal the session's window and tab come forward too. For a session inside
tmux, that's the terminal that shows it, and tmux switches to its window and pane; once the pane has
closed, the tab of the terminal that showed it when the notification came comes forward, and if no
terminal shows the session, the click opens the popover. To select the tab, macOS asks on the first click
whether Claude Ring may control iTerm2 or Terminal (later under System Settings ▸ Privacy & Security ▸
Automation); Claude Ring only selects the window and tab there. As the app is only ad-hoc signed, macOS
doesn't recognize a new version as the same app and asks again after every update. Without permission,
only the app comes forward. For a session in Orca, Orca comes forward and shows its terminal tab, for a
chat its worktree, even after the session ended while the tab is still open; macOS asks nothing for this.
Notifications about limits, resets and forecasts open nothing, and the focus stays with the app that was
in front; an incident notification opens the status page in the browser.

## Claude Code status line

**Settings ▸ Claude Code ▸ Show limits in the status line** puts Claude Ring's line below Claude
Code's prompt, such as `Session 58% (resets in 1:23) · Week 39% · today $12.40`. It shows the session
and the week, left or used as in the menu bar, the session's reset while the line stays within 60
characters, and today's cost while the app reads the token usage anyway. When the usage data is out of
date, a “!” follows, as in the menu bar.

Switched on, the app creates `~/Library/Application Support/ClaudeRing/claude-ring-statusline.sh` and
writes the line atomically to `…/ClaudeRing/statusline.txt`: whenever the usage, the cost or the
left/used setting changes, every minute while it shows the reset, every five minutes otherwise, and
not at all while the switch is off. If `~/.claude/settings.json` has no status line yet, the app adds
the script there as `statusLine`. It sets a `refreshInterval` of 60, so the reset keeps counting while
Claude Code is idle, and keeps the same single backup and the same rules as the hooks: the file's
order and format stay (indentation, line endings, even a single-line file), and invalid JSON is never
touched. The script needs only `/bin/sh`, `stat` and `date` and reads nothing but that file, not even
the session data Claude Code passes in. It prints the file's first line while it was written within
the last ten minutes, and always exits successfully. When Claude Ring isn't running, the line stays
empty.

**A status line of your own:** If `~/.claude/settings.json` already has a status line, Claude Ring
leaves it unchanged, even when its command already calls the app's script, and shows “Custom status
line present”. **Copy Command** copies two lines for a sh, bash or zsh script. Added at the end of your
script, they put Claude Ring's line below its output:

```sh
claude_ring="$HOME/Library/Application Support/ClaudeRing/claude-ring-statusline.sh"
if [ -x "$claude_ring" ]; then printf '\n'; "$claude_ring"; fi
```

The line break in front keeps Claude Ring's line apart even from a last line without a line break,
such as after `printf '%s'`; Claude Code drops the empty line it leaves after `echo`. Once the app is
removed, the two lines print nothing.

Switching it off takes out only the app's own entry, plus the script and the line; so does removing the
app completely.

## Updates

Shortly after launch and then once a day, the app asks GitHub for the latest release (no account, no
data about you). If there is a newer version, the popover and the settings show it; nothing is
downloaded until you click **Install**. The app checks the download against GitHub's SHA-256 checksum,
verifies the app inside (bundle ID, version, intact signature, macOS version), replaces itself and
restarts. Settings, hooks and the login item stay as they are. Only an app in Applications can replace
itself. After the restart, a window shows what has changed, including any versions you skipped; the
text comes from `CHANGELOG.md` inside the app (in German). A fresh install gets the welcome window
instead.

## Delete collected data

**Settings ▸ General ▸ Delete Collected Data…** deletes, after asking, what Claude Ring collects over
time: the limits' history (for the forecast, the chart and the weekly summary) and the daily totals
behind weeks and months in `~/Library/Application Support/ClaudeRing/daily-costs.json`. Collecting
starts again with the next day, not once more from the last 30 days of transcripts. Settings, hooks,
the sign-in and Claude Code's transcripts stay as they are.

## Remove completely

**Settings ▸ General ▸ Remove Claude Ring completely** removes everything the app created: the hook
entries and the app's status line in `~/.claude/settings.json` (nothing else in it changes), `~/Library/Application
Support/ClaudeRing`, the preferences with the usage history, the login item and delivered
notifications, caches and leftovers
of interrupted updates, and the app itself if it is in Applications (to the Trash). Claude Code and its
sign-in are never touched. macOS itself manages the entry under System Settings ▸ Notifications and
the permission under Privacy & Security ▸ Automation, so they stay.

## Development

Open `ClaudeRing.xcodeproj` in Xcode and run with ⌘R. Tests: ⌘U or

```
xcodebuild -project ClaudeRing.xcodeproj -scheme ClaudeRing -destination 'platform=macOS' test
```

German is the source language; the English texts live in `ClaudeRing/Localizable.xcstrings`. A test
fails while any entry lacks its English text.

| Script | Purpose |
|---|---|
| `scripts/install.sh` | Builds a release version and installs it to `/Applications/Claude Ring.app`. |
| `scripts/make-dmg.sh` | Builds the universal version and `build/dist/ClaudeRing-<version>.dmg` with a background picture (dmgbuild, pinned with checksums), then checks the DMG the way the update function opens it. |
| `scripts/release-notes.sh` | Prints the `CHANGELOG.md` section for a version; the release job uses it as the release page text. |

A release is a git tag `vMAJOR.MINOR.PATCH` with a matching section in `CHANGELOG.md`, headed
`## MAJOR.MINOR.PATCH` and nothing else (the release job stops at a heading with a date, which the app
would skip). GitHub Actions runs the tests, builds the DMG and publishes the release. Each commit is
tested once: when main's run has already tested the tagged commit (a small Linux job checks, and waits
for it if needed), the tag's run only builds and publishes.

## License

Copyright © 2026 Anton Siekmann

Claude Ring is free software under the [GNU General Public License v3.0](LICENSE).
