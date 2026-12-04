<p align="center"><img src="media/logo.png" width="160" alt="LevelPace"></p>

# LevelPace - XP Bar

**LevelPace replaces the plain experience bar with a dedicated, information-rich XP bar.** At a glance you see how fast you are leveling, how long until your next level, how much rested XP you have left, and how much XP is waiting in the quests you have already completed but not yet turned in.

It is designed for players who level through dungeons, questing, or both, and want honest numbers without a cluttered screen.

## Installation

- **CurseForge**: search for *LevelPace - XP Bar* in the CurseForge app.
- **Manually**: download the latest zip from the [Releases](../../releases) page and extract the `LevelPace` folder into `World of Warcraft/<game version>/Interface/AddOns/`.

---

## Features

### A better XP bar
- **Dedicated bar** at the top of the screen by default, which you can move and resize (width and height)
- **Current XP / XP needed** with the **percentage** displayed directly on the bar
- **Rested XP** shown as a light-blue zone, with a marker where your rested bonus ends
- **Pending quest XP**: the XP from quests that are **completed but not yet turned in** is drawn in gold on the bar, so you know exactly where you will land after visiting the quest givers
- A **"+1 lvl" badge** appears when turning in your completed quests is enough to level up
- Subtle tick marks every 10% of the bar

### Info line under the bar
- Your **level**
- Your **XP per hour**
- **Time to next level** at your current pace
- Your **rested XP as a percentage of the bar**

### Reliable XP per hour
Most XP/h counters jump wildly every time you turn in a big quest. LevelPace uses a smarter approach:
- **Session average** based on your actual played time, with **AFK time excluded**
- The session **survives /reload and short disconnects**: if you come back within 30 minutes, it resumes where you left off
- The value is shown in gray during the first minutes, while it is still an estimate
- A **recent XP/h (last 30 minutes)** is also available in the tooltip, to see how your current activity is going
- XP is split between **mobs and exploration**, **quests** and **dungeon quests**

### Built for dungeon leveling
- **Live XP/h for the current dungeon**, shown centered under the bar, only while you are inside a dungeon
- **XP/h in dungeons vs. outside dungeons**, so you can compare both ways of leveling
- **End-of-dungeon summary** when you leave: duration, XP gained and XP/h for the run
- A run ends when you leave the dungeon alive, leave or join a group, reset the instance, or enter a different dungeon. **Dying and running back does not end the run.**

### Leveling insights
- **Estimated number of mobs to kill** before your next level, based on your average XP per kill
- **Time spent on each level** (AFK excluded), for your current level and the previous ones
- An optional **level-up message** telling you how long the level you just finished took

### Detailed tooltip
Hover the bar to see everything: XP, remaining XP, mobs to level, rested XP, session stats, current dungeon run, dungeon vs. outside XP/h, time per level, and the full list of completed quests with the XP each one will give.

---

## Options

Everything is configurable in **Options > AddOns > LevelPace**:
- Lock or unlock the bar, and set its width and height
- Hide the default Blizzard XP bar
- Show or hide the info line and the dungeon XP/h line
- Turn the dungeon summary and the level-up message on or off
- Choose where messages appear: **in chat**, **on screen**, or **both**
- Customize the **colors** of the XP, pending quest XP and rested zones
- Start a new XP session at any time
- Choose the addon's **language**

---

## Languages

LevelPace follows your game language automatically. You can also choose another language in the options:

English, Français, Deutsch, Español (EU), Español (AL), Italiano, Português, Русский, 한국어, 简体中文, 繁體中文

*Some translations were not written by native speakers. Corrections are very welcome:* each language lives in its own file in [`Locales/`](Locales), and any missing key falls back to English.

---

## Slash commands

| Command | Description |
|---|---|
| `/lpace options` | Open the options panel |
| `/lpace unlock` / `/lpace lock` | Unlock the bar to move it, then lock it again |
| `/lpace width <n>` / `/lpace height <n>` | Set the bar size |
| `/lpace reset` | Restore the default position and size |
| `/lpace resetxp` | Start a new XP session |
| `/lpace blizzard` | Show or hide the default Blizzard XP bar |
| `/lpace lang <code>` / `/lpace lang auto` | Change the language |
| `/lpace dungeon` | Show the current dungeon tracking state (diagnostic) |

`/levelpace` works as well as `/lpace`.

---

## Compatibility

- **Questie** (optional): when installed, LevelPace uses it to find the XP reward of completed quests when the game does not provide it, and to recognize dungeon quests.
- Lightweight, with no external libraries.
- Your settings are saved per account, and your XP history is saved per character.

---

## Feedback

Found a bug or have an idea? Please [open an issue](../../issues). Lua errors, screenshots and the output of `/lpace dungeon` help a lot!

## License

[MIT](LICENSE)
