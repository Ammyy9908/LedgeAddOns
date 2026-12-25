# AI Worklog

What you and AI got done, added up.

- **Page:** one page that scrolls. The cost at API prices comes first, then hours, longest stretch, prompts, tokens, lines
  changed and the model that wrote the most, each with a line on what it comes to. Pick today, this week or all of it.
  This week also shows how last week stood by the same day.
- **Days:** the last seven are buttons on the page, the dark ones with nothing counted. The calendar button lists every
  day. Open one for its own page.
- **Records:** further down. Your longest day, stretch and week, days in a row, the dearest day and the most prompts,
  then your busiest hour and weekday and the nights you worked past midnight.
- **Badges:** at the end of the page, your five best, each with how far the next tier is. **See all** shows all ten. Click
  a name for its four tiers and the days you reached them. A new tier shows once in the notch, with its medal and
  confetti in a Ledge with LedgeKit 0.36, and as a plain message before that.
- **Widget:** today's hours, cost and prompts, and the week's cost. It also shows on your iPhone, under Glance.
- **Settings:** what you pay for your AI plans, whether to count commits, and an hour for the day's summary to show in
  the notch, from 5 to 11 PM. It says so when the day is your longest yet, after the first week.

## What's counted

| | How |
|---|---|
| Hours | Minutes with activity in any session. A silence over 15 minutes is a break, and sessions side by side count once. An agent working on its own counts too. |
| Prompts | What you sent, not what tools, subagents or the app sent. For Codex, the turns it ran. |
| Lines changed | Added and removed by Claude Code's own edit tools. Files changed by a shell command, or by Codex, aren't seen. |
| Cost | Each reply's tokens at the list price of its model, cache, fast mode and long prompts included. A model this version has no price for is named under "Not priced" and left out of the cost. |
| Plan | A year of your monthly price, by the day. |
| Commits | Off until you turn it on. Your own commits on any branch from the last 45 days, not counting merges. "With AI" is a Claude or Codex co-author line. |

The cost is an estimate, not a bill. Prices are in `Sources/AIWorklogCore/Prices.swift`, read from Anthropic's and OpenAI's
pricing pages on December 25, 2026. An earlier day is priced at the same list. Codex doesn't record fast mode, so its
turns are priced at the standard rate.

## Badges

| | For | Bronze | Silver | Gold | Platinum |
|---|---|---|---|---|---|
| Clocked in | Hours with AI | 10 | 50 | 100 | 500 |
| On a roll | Days in a row | 3 | 7 | 14 | 30 |
| Long day | Hours in one day | 4 | 6 | 8 | 12 |
| No breaks | Hours in one stretch | 1 | 2 | 4 | 6 |
| Past midnight | Nights with work between midnight and 5 AM | 1 | 5 | 20 | 50 |
| Pricey day | One day at API prices | $25 | $100 | $250 | $500 |
| Chatty day | Prompts in one day | 25 | 100 | 200 | 400 |
| Rewrites | Lines added and removed | 1,000 | 10,000 | 50,000 | 100,000 |
| Co-written | Commits with AI, with **Count commits** on | 10 | 100 | 500 | 1,000 |
| Paid off | A calendar month at API prices against your plan's price, once you type it | 1× | 2× | 5× | 10× |

They're worked out from the counts, so days before you added AI Worklog count, and changing your plan's price can change
that badge.

## What it reads and saves

It reads the sessions in `~/.claude/projects`, `~/.codex/sessions` and `~/.codex/archived_sessions`, and with commits on
asks `git log` in the folders those sessions ran in. macOS may ask to let Ledge into them. Claude Code deletes old
sessions, so AI Worklog keeps its own counts by day.

It saves the counts, the badges it has told you about, the paths of the session files and folders, and fingerprints of
the replies already counted, all in its own folder on this Mac. It never saves what was written, and never uses the
network.

It adds up when Ledge starts, every 5 minutes while the widget or page is open, every 15 otherwise, and when you
press Refresh. Commits are counted at most once an hour, or with Refresh.

## What it can't do

- Sessions on another Mac, on claude.ai or in ChatGPT aren't here to count.
- Sessions deleted before AI Worklog was added are gone.
- Claude Code and Codex can change how they write sessions, and AI Worklog would need an update.

Claude belongs to Anthropic, and Codex and ChatGPT to OpenAI. This add-on isn't made or endorsed by them.
