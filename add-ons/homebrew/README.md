# Homebrew

Updates for the Homebrew tools you chose, in the notch.

- **Page:** the tools you installed by name and your apps that have updates, each with its versions. Libraries that
  were installed only because something needs them are one row; open it to see them. Click one to update it or
  copy its command. **Update all** says what it will update and asks once more.
- **While it updates:** a row beside the notch, then whether it worked. If it didn't, the page shows what Homebrew said.
- **Widget:** how many updates there are and the first two names. **Open** opens the page.
- **Security updates,** if you turn them on: tools with known security problems come first, and each one is mentioned
  beside the notch once for the version you have. Other updates never interrupt.
- **Settings:** check every day, every week or only when you ask, look for security updates or not, and Check Now.

It needs [Homebrew](https://brew.sh), in `/opt/homebrew` or `/usr/local`. It doesn't install it for you.

## What it runs

| Command | When |
|---|---|
| `brew update --quiet` | On the schedule you chose, and when you press Check |
| `brew outdated --json=v2` | After that, when Ledge starts, and when you open the page or widget |
| `brew list --installed-on-request --formula` | With it, to tell your tools from their libraries |
| `brew outdated --vulnerable --json=v2 <names>` | After `brew update`, only if you turned on security updates |
| `brew upgrade --formula <names>` | When you press Update, and to finish one that was cut short |
| `brew link <name>` | When an update left a tool without its command |

`brew update` gets Homebrew's package list and updates Homebrew itself, as it does in a terminal. It doesn't change
your packages. They change only when you press Update, which also updates what the package needs, and may clean up old
versions as Homebrew does in a terminal. If a check fails, the last list stays, with a line saying so, and it tries
again after an hour.

It runs `brew` as you, with your access to this Mac. Homebrew downloads from where it always does. The commands run
with Homebrew's analytics off, and the last list is kept in this add-on's settings on your Mac.

## Security updates

This is off until you turn it on in Settings, because Homebrew then sends the names and versions of your outdated tools
to [OSV.dev](https://osv.dev), a public list of security problems, at each check. Turning it off forgets what was found.

- It covers the tools you installed by name that have an update, pinned ones too. It doesn't check libraries, apps or
  tools that are up to date.
- Homebrew can't check every tool. The page names the ones it couldn't.
- None known doesn't mean a tool is safe, and an update may not fix every problem. To see the problems themselves, run
  `brew vulns <name>`.

## If an update is cut short

Quitting Ledge asks Homebrew to stop, and it puts the old version back or finishes the new one. If the Mac loses power
or Homebrew is killed, a tool's command can go missing. Before each update the add-on notes which tools have their
commands in place. When it next starts it finishes the update if it was half done, then links the command again. If it
can't, the page says which tool and what to run.

## What it can't do

- Update apps. That can ask for your password, so copy the command and run it in a terminal.
- Stop an update once it has started, short of quitting Ledge.
- Show apps that update themselves. Homebrew leaves those out, and so does this.
- Update pinned tools. They're listed as pinned and not counted.
- Find a Homebrew installed anywhere else.

Homebrew is made by its own project. This add-on isn't made or endorsed by them. The icon is Homebrew's
logo, used under its licence in [NOTICE.md](NOTICE.md).
