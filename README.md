<p align="center"><img src=".github/logo.png" width="128" alt="Pet Autocast Switch logo"></p>

# Pet Autocast Switch

A World of Warcraft addon (WoW Forever). In a dungeon, it switches the pet skills you choose to cast by themselves or not: Growl off, for example, so your pet doesn't pull threat from the tank. It can set the pet's behavior too: Passive, Defensive or Assist. Raids, scenarios, and battlegrounds with arenas, have their own choices: Assist in battlegrounds and Passive in dungeons, for example. After you leave, it puts them back as they were.

The game lets only you switch these, with a click or a key. An addon can't do it on its own (Midnight's rules, which WoW Forever has). So when something needs switching, a window comes up in the middle of the screen. **One click on its icon switches everything on the list.** You can bind a key to that icon too.

Type `/petauto` in game, or click the minimap button.

## Install

**From CurseForge:** install it with the CurseForge app. Pick your *WoW Forever* installation first.

**From GitHub:**
1. Download the latest release zip (or *Code → Download ZIP*).
2. Put the folder into `World of Warcraft\_forever_\Interface\AddOns\`.
3. Make sure the folder is named exactly **`PetAutocastSwitch`**. *Download ZIP* names it `PetAutocastSwitch-main`, so rename it.
4. Restart the game.

## How to use it

1. Call your pet and type `/petauto`.
2. On the **Dungeons** tab, pick the pet's **Behavior**: **Leave** (the addon doesn't touch it), or the one it should have there, such as **Passive**.
3. Pick for each skill: **Leave** (the addon doesn't touch it), **On** (the pet casts it by itself) or **Off** (it doesn't).
4. Enter a dungeon. If the behavior or a skill isn't as you chose, the window lists it, for example *Behavior: Passive* and *Growl: off*. Click the icon in the window. The window goes away once they are switched, and a line in the chat says what changed.
5. Leave the dungeon. The window offers to put them back as they were. Click the icon again.

The **Raids**, **Scenarios** and **Battlegrounds & arenas** tabs work the same way, each with its own choices. The dungeon choices don't count in raids, scenarios or battlegrounds, and theirs don't count in dungeons.

**Preview** in the settings shows the window right away, as in a dungeon (or a raid, a scenario or a battleground, on those tabs). Its icon really switches them, and after that the window offers to put them back.

## The key

Options, Key Bindings, AddOns, *Pet Autocast Switch*: **Switch the pet's skills and behavior now**. The key does what the window's icon does, even after you close the window with the X. When nothing needs switching, it does nothing.

## Settings

- **Four tabs:** Dungeons, Raids, Scenarios, and Battlegrounds & arenas. Each has its own behavior and skills. In a raid, a scenario or a battleground the settings open on its tab.
- **Behavior:** Leave, or the behavior the pet should have there. The choices are the ones on your pet's bar (Assist, Defensive and Passive with no pet out).
- **The behaviors must be on the pet bar.** The game tells addons which behavior is on only for the ones on the pet bar, and the addon sets one by clicking it there. If you took them off the bar, drag the ones you use back from the pet's spellbook. The settings say when none is there, or when the one you chose isn't.
- **Skills:** Leave, On or Off for each skill of the pet that is out. A skill you chose for another pet stays on the list (*not on this pet*). Choices are kept per character.
- **Addon on:** off means no window, and the key does nothing.
- **Back as before when you leave:** before it switches the behavior or a skill, the addon notes how it was. When you leave a dungeon, a raid, a scenario, a battleground or an arena, the window offers to put it back.
- **Sound with the window** (the raid warning sound).
- **Minimap button.** Left-click: the settings. Right-click: the addon off, and again back on. Drag: move it round the map. It is also in the game's addon menu.
- **Window to the middle** puts the window back. You can drag it anywhere.

## How it works

- **It checks** when you enter or leave a dungeon, a raid, a scenario, a battleground or an arena, when you call or change your pet, and when its bar changes. A pet that comes later gets the window then.
- **The icon runs the game's own commands**, `/petautocaston` and `/petautocastoff`, one line per skill. For the behavior it runs its command (`/petpassive`, `/petdefensive`, `/petassist`) and clicks the pet bar's own button for it, because on WoW Forever `/petdefensive` does nothing. Each line sets a state (not a toggle), so a second click does no harm.
- **Where the command does nothing, the icon right-clicks the skill on the pet bar.** In dungeons on WoW Forever the game ignored `/petautocastoff Growl` from the icon. When that happens, a line says so, and from the next click on the icon right-clicks the skill on the pet bar there, as you would. The addon remembers the place for all your characters; `/petauto status` lists them. A right-click switches the skill each time, so after one click the icon waits until it has looked at the pet bar. In a fight it uses only the command. With Shift held it skips the right-click, because a Shift-click takes the skill off the bar.
- **On a mount** the game sets the pet to Passive. The addon leaves the behavior alone until you are off the mount.
- **The X** inside closes the window until you enter again, or until the list changes (another pet). Outside, the X keeps the pet as it is now: nothing is put back.
- **How it was outside is kept** until it is back. If you go into a second dungeon, a raid, a scenario or a battleground before putting it back, the addon still remembers how it was outside.
- **In a fight** the game doesn't let addons change the window or what its icon does. The window fades but still works. Changes wait until the fight is over.
- **Any pet**, not only a hunter's: a warlock's demon too. Only the skills that can cast by themselves are listed, and the behaviors on its bar.

## Commands

- `/petauto`: the settings.
- `/petauto preview`: the window as in a dungeon now (again to hide it).
- `/petauto preview raid` | `scenario` | `bg`: the same, as in a raid, a scenario or a battleground.
- `/petauto on` | `off`: the addon on or off.
- `/petauto back`: put the pet back as it was when you leave, or not.
- `/petauto sound`: the sound on or off.
- `/petauto status`: what the addon knows now, with the pet's behavior.
- `/petauto bar`: the pet bar as the addon reads it, slot by slot. Useful in a report when the behavior isn't read right.
- `/petauto log`: the last 40 lines of a log: each click on the window's icon (where, what it asked, the macro), what the addon saw after it, and what the game changed on the pet bar. It is kept with the character's settings, so after a `/reload` it is also in the saved file. Useful in a report when something wasn't switched.
- `/petauto minimap`: hide or show the minimap button.
- `/petauto reset`: the window back in the middle of the screen.

## Tests

`luajit tests/test_petautocastswitch.lua` runs the addon against a fake game API. GitHub runs it on every push.

## Releases

A tag such as `v1.3.0` builds the zip and publishes it as a GitHub release (`.github/workflows/release.yml`, with the BigWigs packager). The tag must match `## Version:` in `PetAutocastSwitch.toc`, and `CHANGELOG.md` needs a `## 1.3.0` section. The zip also goes to CurseForge (project 1894128) as a WoW Forever file, because the `.toc` has the project's ID (`## X-Curse-Project-ID:`) and the repository has a `CF_API_TOKEN` secret. Without either, the workflow warns that the release goes to GitHub only.

*Actions → Release → Run workflow* only builds the zip, as a downloadable artifact, without publishing anything.

### Setting up CurseForge (once, done for 1.3.1)

1. **Make the project.** In the CurseForge author console, create a World of Warcraft addon project named *Pet Autocast Switch*. For the description, paste in `.github/curseforge-description.html`. The logo is `.github/logo.png` and the license is MIT. CurseForge reviews a new project before anyone else can see it.
2. **Give the workflow a token.** It needs a CurseForge API token, made in the author console under your account's API tokens. One token works for all your projects, so the one you use for other addons will do. In this repository, add it under *Settings → Secrets and variables → Actions* as a secret named `CF_API_TOKEN` (or run `gh secret set CF_API_TOKEN -R Gizmous100/PetAutocastSwitch` and paste it in).
3. **Put the project's ID into the addon.** The project page shows its *Project ID*. Add the line `## X-Curse-Project-ID: <that ID>` to `PetAutocastSwitch.toc`, under `## Version:`.
4. **Release the next version** with a tag, as above. Its run shows the CurseForge upload, and the file appears on the project's *Files* tab.

A release doesn't change the CurseForge project page. When a release adds or renames a feature, update `.github/curseforge-description.html` and paste it into **Description** in the author console again.

Don't install or update this addon with the CurseForge app on the machine where you work on it. The app replaces the whole folder with the release zip, and the `.git` folder, the tests and this README are lost.

## License

MIT
