# Brim

Your AI subscription limits, wrapped around the MacBook notch.

![Brim, open](docs/open.png)

Closed, it's a sliver either side of the camera: one hairline per account on the left, the next reset on the right.

![Brim, closed](docs/closed.png)

Past 6 accounts, Settings can split the closed notch into a Claude column and a Codex column and leave out used-up accounts.

Hover the notch and it opens: every account's weekly limit next to Claude's Fable limit or ChatGPT's 5-hour session (a Claude account that still has a 5-hour session shows it under its name), how far through each window you are (the tick), and a countdown to each reset. On a screen without a notch it becomes a small pill in the menu bar.

- **Claude** and **ChatGPT / Codex**, as many accounts of each as you like. Every account Claude Code, Codex, Hermes Agent or OMP is signed in to on this Mac is picked up automatically; add others with a browser sign-in.
- **Accounts per tool**: each row shows the tools that hold that account. Hover a row and the other tools appear dim. OMP and Hermes hold several accounts at once: click one to add this account next to the others, and click it again to take the account out. Claude Code and Codex hold one, so a click there switches them. Every login that leaves a tool is parked in Brim and kept fresh, so putting it back needs no new sign-in.
- **Your order**: drag a row up or down, in the notch or in Settings. Right-click a row for the same moves, the tools, and Disable.
- **Disable an account** with the power button on its row, by right-click, or with its checkbox in Settings: Brim stops checking and showing it, and its logins and tools stay as they are. Enable it again from the **+** menu or Settings.
- **Banked resets**: a Claude or ChatGPT account with limit resets banked shows "2 resets" next to its name. Press and hold it to use one; letting go early cancels. Claude spends its resets in Anthropic's order, and the tooltip names the next one and the limits it clears.
- **OpenRouter**: credit left and today's spend. A key in `$OPENROUTER_API_KEY` (or `~/.config/secrets/global.env`) is picked up by name, never copied; or add one with **Add OpenRouter Key…** / `brim add openrouter`.
- **Alerts** at thresholds you pick, when a balance runs low, when unused weekly quota is about to expire, when a limit resets, and when OpenAI or Anthropic announce a reset in public ([resets.albastov.com](https://resets.albastov.com)).
- **Agent-friendly**: `brim status --json`, `brim switch`, an event log (`brim log`), plus hooks that get every alert as JSON, so an agent can spend leftover quota or pause heavy work.

## Install

macOS 14+. Download **Brim.app** from the [latest release](https://github.com/SignedAdam/brim/releases/latest), move it to Applications, then:

```sh
xattr -dr com.apple.quarantine /Applications/Brim.app   # unsigned build
/Applications/Brim.app/Contents/MacOS/brim install        # runs at login
```

Or from source (Xcode command line tools):

```sh
git clone https://github.com/SignedAdam/brim && cd brim
make install        # builds Brim.app into /Applications, puts brim on your PATH, runs at login
```

## Command line

```
brim status [<account>…] [--json] [--fresh]   usage per account, or just the ones named
brim list [--json]                accounts, the tools holding each, and the logins parked
brim where [--json]               what each tool is signed in as, and what Brim has parked
brim switch <account> <tool>…|all tool: claude-code, codex, hermes, omp; all = every tool here
                                  that takes it (--no-open prints the link, --json the result).
                                  Hermes and OMP keep the accounts they already have
brim signout <account> hermes|omp|all   take the account out of Hermes or OMP, keep their others
brim reset <account> [--yes]      use a banked Claude or ChatGPT limit reset (asks first; can't be undone)
brim log [-f] [--kind K,…]        what Brim did: switches, sign-ins, token refreshes, fetch
         [--account A] [--since 2h]  errors, resets, alerts. --kind error: failures only
brim add claude|codex             sign in to another account (--no-open prints the link)
brim add openrouter [--env VAR]   add an OpenRouter key (stdin, or by env var name)
brim rename | disable | enable | remove   manage accounts
brim alerts                       recent alerts, JSON lines
brim quit
```

`<account>` is a label, an email or an id prefix. A label two accounts share, like a Claude and a ChatGPT account both called "adam", means both: `brim switch adam all` signs every Claude tool in as the Claude one and Codex as the ChatGPT one. Commands print JSON when their output isn't a terminal. The event log is `~/.brim/events.jsonl`, one JSON object per line, written by the app and the command line.

Agents: see [AGENTS.md](AGENTS.md) for reading limits, switching, and finishing a sign-in for the user.

Everything lives in `~/.brim` (owner-only).

## Switching

![Hovering an account: the tools it could use, dim](docs/hover.png)

Claude and ChatGPT refresh tokens rotate: once anyone uses one, every other copy is dead. So a login is never in two places. It is either installed in one tool, which owns and refreshes it while Brim only reads it, or parked in `~/.brim/vault.json`, where Brim refreshes it before it expires. Switching Claude Code or Codex takes the current login out, parks it, and puts the other account's in. Adding an account to OMP or Hermes leaves their other accounts alone; removing one parks its login. The first time a tool gets an account, the browser opens once: one click on Authorize for Claude. For ChatGPT, the same tab then asks for one more Continue per other tool without a login for that account, so later switches never open the browser. Brim polls usage with its own sign-in, separate from every tool.

- **Claude Code**: the Keychain item `Claude Code-credentials` and `oauthAccount` in `~/.claude.json` (the rest of that file is left byte for byte). Running sessions pick it up on their next request.
- **Codex**: `~/.codex/auth.json`. Running sessions keep the account they started with; new ones use the new one.
- **Hermes Agent**: Claude accounts only, several at once. Each account is a one-year inference token (what `claude setup-token` makes), written to `ANTHROPIC_TOKEN`, `ANTHROPIC_TOKEN_2`, `ANTHROPIC_TOKEN_3`… in the `.env` of every home (`~/.hermes` and each profile) that sets `ANTHROPIC_TOKEN`. Hermes pools them: it uses the first and moves to the next when one hits a limit. Gateways pick it up on their next turn.
- **OMP**: `~/.omp/agent/agent.db`, several Claude and ChatGPT accounts at once; OMP picks between them itself. Brim touches only the row of the account you click, waits out OMP's refresh lease on it, and leaves the other accounts and providers alone. Running instances pick it up on their next credential lookup.

Every write is atomic and preceded by a backup in `~/.brim/backups` (the last 20 per store). If a step fails, the tool keeps the login it had.
