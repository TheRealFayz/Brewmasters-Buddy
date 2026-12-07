# Brewmaster's Buddy

A World of Warcraft 1.12 addon for OctoWoW's **Path of the Brewmaster** challenge, where you only earn XP while you are **Completely Smashed**.

Brewmaster's Buddy keeps track of how drunk you are and lets you know the moment you sober up, so you never waste a kill without XP.

## Features

- **Challenge aware** – only runs on characters doing the Path of the Brewmaster challenge. On any other character it stays hidden and silent.
- **Status indicator** – a small movable box showing your current drunk level: Sober, Tipsy, Drunk or Completely Smashed, colored from red to green. Anything below Completely Smashed is marked **NO XP**.
- **Sobering alert** – when you drop out of Completely Smashed, a large pulsing warning appears in the middle of your screen and a sound plays.
- **Smashed sound** – a sound plays when you reach Completely Smashed.
- **Drunk sound** – a different sound plays when you climb to Drunk, the rung just below Completely Smashed.
- **Combat warning** – if you enter combat while not Completely Smashed, you get warned right away.
- **Reminders** – while you are not Completely Smashed, a short reminder repeats every 30 seconds (adjustable or off).
- **Sobering countdown** – a bar under your status that slides down until you're expected to need another drink. It learns how long each drink keeps you smashed, and the timings are shared by all your characters.
- **Booze counter** – shows how much booze is in your bags, and warns you with the nearest innkeeper when you're running low.
- **One-click drink** – click the drink icon (or set a key binding) to drink the best booze in your bags.
- **Quest warning** – if you turn in a quest while not Completely Smashed, you're told you got no XP for it, so you don't do it again.
- **Booze seller tooltips** – mousing over an innkeeper or booze vendor adds a note to their tooltip. With pfQuest installed, the addon knows exactly who sells booze and where the nearest innkeeper is.

## Installation

**With the OctoWoW launcher:** add this repository's URL in the launcher's addon manager. It installs the `Brewmasters-Buddy` folder for you.

**By hand:**

1. Download this repository (green **Code** button, then **Download ZIP**).
2. Extract it into `World of Warcraft\Interface\AddOns\`.
3. Rename the extracted folder from `Brewmasters-Buddy-main` to **`Brewmasters-Buddy`** (it must match the `.toc` file name).
4. Restart the game and make sure the addon is enabled on the AddOns screen at character select.

Your folder should look like this:

```
Interface\AddOns\Brewmasters-Buddy\
    Brewmasters-Buddy.toc
    Brewmasters-Buddy.lua
    Bindings.xml
    Sounds\
        Drunk.mp3
        No XP.mp3
        Smashed.mp3
        Sober.mp3
```

## Commands

Use `/bb` or `/brewbuddy`.

| Command | What it does |
| --- | --- |
| `/bb` | Show your current level and the list of commands |
| `/bb lock` | Lock or unlock the indicator so it can't be dragged |
| `/bb show` / `/bb hide` | Show or hide the indicator |
| `/bb reset` | Move the indicator back to its default position |
| `/bb sound` | Turn alert sounds on or off |
| `/bb combat` | Turn the combat warning on or off |
| `/bb remind <seconds>` | How often to remind you while not smashed (`0` turns it off) |
| `/bb low <count>` | Warn when your booze drops to this many (`0` turns it off) |
| `/bb drink` | Drink your best booze (same as clicking the icon) |
| `/bb booze` | List the booze timings learned so far |
| `/bb inn` | Show the nearest innkeeper |
| `/bb set <sober\|tipsy\|drunk\|smashed>` | Set your level by hand, for example after logging in |
| `/bb test` | Preview the sobering alert |
| `/bb testsmashed` | Preview the smashed sound |
| `/bb testdrunk` | Preview the drunk sound |
| `/bb testquest` | Preview the no-XP quest warning |
| `/bb debug` | Print drunk-related system messages to chat |

## How it works

OctoWoW adds each active challenge to your spellbook. Brewmaster's Buddy checks for the **Path of the Brewmaster** spell when you log in and whenever your spells change, and only turns on when it finds it.

The game prints a system message whenever your drunk level changes ("You feel tipsy", "You feel completely smashed", "You feel sober again" and so on). Brewmaster's Buddy listens for those messages and updates your status.

The game does not announce your drunk level when you log in, so the indicator shows **Unknown** (with your last known level) until the next message arrives. Have another drink, or use `/bb set` to set it yourself.

If the indicator doesn't change when you drink, turn on `/bb debug`, have a drink, and include what it prints when you report the problem.

## How the countdown learns

Each time you drink, the addon remembers what you drank. When you drop out of Completely Smashed, it records how long that drink lasted and keeps an average for it. The bar uses that average next time. A drink it hasn't timed yet shows "Learning..." until you sober up from it once.

Timings are kept separately for drinking while already smashed and drinking from below smashed, since the two last different amounts of time. They are saved account wide, so all your characters share them. Use `/bb booze` to see what has been learned.

You can bind a key to drinking your best booze under **Key Bindings > Brewmaster's Buddy**.
