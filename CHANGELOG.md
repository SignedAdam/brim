# Changelog

## 0.7.0

- OMP and Hermes hold several accounts at once. Click their icon on an account's row to add that account next to the ones they already have, and click it again to take just that account out; its login is parked, so adding it back needs no new sign-in. In Hermes the accounts become `ANTHROPIC_TOKEN`, `ANTHROPIC_TOKEN_2` and so on in every home, which Hermes pools: it moves to the next account when one hits a limit. Claude Code and Codex still hold one account, so a click there switches them.
- `brim switch <account> omp` and `hermes` add the account instead of replacing the one there. `brim signout <account> hermes|omp|all` takes it out.
- Drag accounts into the order you want, in the notch and in Settings. Right-click has Move Up and Move Down in both.
- Disable an account with the power button on its row in the notch, by right-click in the notch or Settings, or with its checkbox in Settings. Enable it again from the notch's + menu or Settings. `brim disable` and `brim enable` do the same; `brim hide` and `brim show` still work.
- Right-click an account in the notch or Settings to add it to a tool or remove it from one.
- "1 reset" next to an account's name is no longer cut off. The open notch is a little wider, and a long account name shortens instead.
- Two ChatGPT accounts with the same email, such as a personal and a Business plan, both stay in OMP.
- Brim sees OMP's accounts when OMP isn't running. Before, once every OMP had quit, its accounts disappeared from Brim and adding one failed with "can't read agent.db".

## 0.6.0

- "Sign in again" on an account whose login expired is now a link: click it to sign in as that account in the browser. Brim keeps the account's label and settings, and refuses a sign-in as a different account. Adding an account that Brim already tracks also refreshes its login instead of failing with "already tracked".
- A Claude account whose subscription isn't active shows Anthropic's status, such as "Subscription past due", instead of the rate-limit error Anthropic returns for it. When Anthropic has an invoice to pay, click the status to open it on claude.ai.
- Errors from Anthropic and OpenAI show their message, such as "HTTP 429: Rate limited. Please try again later.", instead of the raw JSON. Hover an error in the notch to read it in full.

## 0.5.0

- `brim log`: what Brim did and what went wrong, from the app and the command line: switches (with the account the tool had before), failed switches and sign-ins, accounts added, renamed, hidden or removed, token refreshes, usage fetch errors and recoveries, parked logins that can't be refreshed, resets used, and alerts. Filter with `--kind`, `--kind error`, `--account` and `--since`; `-f` keeps printing new events. It's `~/.brim/events.jsonl` and replaces the free-text `brim.log`.
- `brim switch <account> <tool> <tool>…` switches several tools at once, `all` switches every tool on this Mac that takes the account, and `--json` prints a result per tool.
- `brim reset <account>` uses a banked limit reset from the command line. It asks first; `--yes` skips the question.
- Claude accounts show and use their banked limit resets too, in the notch ("2 resets", hold to use one) and with `brim reset`. The tooltip and `brim status --json` (`next_reset`) name the reset that goes next and the limits it clears, since a Claude reset can clear the Week and Fable limits or Fable alone.
- `brim hide` and `brim show` do what the account checkbox in Settings does. `brim list --json` lists accounts with the tools holding each and the parked logins that make a switch instant. `brim status <account>…` shows just those accounts.
- A label shared by a Claude and a ChatGPT account names both: `brim status adam` shows both, `brim switch adam all` signs each tool in as the one it takes. Where one account is needed, Brim asks for the id prefix instead of picking one.
- Claude rows show the Fable weekly limit where the 5-hour session used to be. A Claude account that still has a 5-hour session shows it under its name, as "Session 42%". The column header names what each row shows, such as "Fable / Session" with Claude and ChatGPT accounts.

## 0.4.0

- Signing a ChatGPT account in from the browser gets one login for Codex and one for OMP in the same tab, so later switches to that account never open the browser. OpenAI asks for a Continue click for the second login, or for the password or email code again when the browser isn't signed in to ChatGPT as that account.
- Hermes takes Claude accounts only.
- `brim switch <account> <tool> --no-open` prints the sign-in link instead of opening the browser.
- AGENTS.md: how an agent reads limits, switches tools and finishes a sign-in for the user.

## 0.3.0

- `brim add claude|codex --no-open` prints the sign-in link instead of opening the browser, so an agent or another browser can finish the sign-in.
- Switching a tool to an account you signed in to with `brim add` hands that login to the tool instead of opening the browser again.
- With more than 6 accounts the closed notch shows Claude and Codex side by side in two columns (on by default), and can leave out used-up accounts (off by default). Both are under Closed notch in Settings.
- Settings lists every account with a checkbox: unchecked hides it from the notch until you check it again. The Restore menu is gone.
- Plans use their current names. Claude: Max 20x is Ultra, Max 5x is Max. ChatGPT: Pro 100, Pro 200 and the new Pro 500 (Pro Max), and Business, Business Premium, Enterprise and Edu tiers as Codex names them.

## 0.2.0

- Use a banked ChatGPT limit reset from the notch: hover "N resets" and it asks "Reset?", press and hold to use one, let go early to cancel. The row shows the fresh limits straight away.

## 0.1.0

First release. Brim.app: Claude, ChatGPT / Codex and OpenRouter usage around the MacBook notch, account switching for Claude Code, Codex, Hermes Agent and OMP, alerts and hooks, `brim status --json`.
