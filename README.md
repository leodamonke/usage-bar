# Usage Bar

Shows how much of your Claude and ChatGPT limits you have used, in the Mac menu bar. Free. Needs macOS 14 or later.

**Install:** download `Usage-Bar.dmg`, open it, and drag Usage Bar into Applications.
It isn't notarized by Apple yet, so the first time you open it macOS will stop it. Go to System Settings › Privacy & Security, scroll down and click **Open Anyway**.

It needs the free `claude` (Claude Code) and `codex` tools, signed in. Usage Bar helps with both. The outer ring is the 5-hour limit, the inner ring is the week.

**Privacy:** nothing is collected. The numbers come from those official tools on your Mac, so Usage Bar never sees your sign-in.

**Build:** `./build.sh` makes `build/Usage-Bar.dmg`. Needs only the Xcode Command Line Tools.

Not affiliated with Anthropic or OpenAI.
