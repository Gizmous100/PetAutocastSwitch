<p align="center"><img src=".github/logo.png" width="128" alt="Pet Autocast Switch logo"></p>

# Pet Autocast Switch

A World of Warcraft addon (WoW Forever). In a dungeon, it switches the pet skills you choose to cast by themselves or not: Growl off, for example, so your pet doesn't pull threat from the tank. After you leave, it puts them back as they were.

The game lets only you switch these skills, with a click or a key. An addon can't do it on its own (Midnight's rules, which WoW Forever has). So when something needs switching, a window comes up in the middle of the screen. **One click on its icon switches every skill on the list.** You can bind a key to that icon too.

Type `/petauto` in game, or click the minimap button.

## Install

1. Download the latest release zip (or *Code → Download ZIP*).
2. Put the folder into `World of Warcraft\_forever_\Interface\AddOns\`.
3. Make sure the folder is named exactly **`PetAutocastSwitch`**. *Download ZIP* names it `PetAutocastSwitch-main`, so rename it.
4. Restart the game.

## How to use it

1. Call your pet and type `/petauto`.
2. Under **In a dungeon**, pick for each skill: **Leave** (the addon doesn't touch it), **On** (the pet casts it by itself) or **Off** (it doesn't).
3. Enter a dungeon. If a skill isn't as you chose, the window lists it, for example *Growl: off*. Click the icon in the window. The window goes away once the skills are switched, and a line in the chat says what changed.
4. Leave the dungeon. The window offers to put the skills back as they were. Click the icon again.

**Preview** in the settings shows the window right away, as in a dungeon. Its icon really switches the skills, and after that the window offers to put them back.

## The key

Options, Key Bindings, AddOns, *Pet Autocast Switch*: **Switch the pet's skills now**. The key does what the window's icon does, even after you close the window with the X. When nothing needs switching, it does nothing.

## Settings

- **In a dungeon:** Leave, On or Off for each skill of the pet that is out. A skill you chose for another pet stays on the list (*not on this pet*). Choices are kept per character.
- **Addon on:** off means no window, and the key does nothing.
- **In raids too:** off means dungeons only. Battlegrounds and arenas never count.
- **Back as before after the dungeon:** before it switches a skill, the addon notes how it was. Out of the dungeon the window offers to put it back.
- **Sound with the window** (the raid warning sound).
- **Minimap button.** Left-click: the settings. Right-click: the addon off, and again back on. Drag: move it round the map. It is also in the game's addon menu.
- **Window to the middle** puts the window back. You can drag it anywhere.

## How it works

- **It checks** when you enter or leave a dungeon, when you call or change your pet, and when its bar changes. A pet that comes later gets the window then.
- **The icon runs the game's own commands**, `/petautocaston` and `/petautocastoff`, one line per skill. Each line sets a state (not a toggle), so a second click does no harm.
- **The X** in a dungeon closes the window until you enter again, or until the list changes (another pet). Out of a dungeon, the X keeps the skills as they are now: nothing is put back.
- **How they were outside is kept** until they are back. If you go into a second dungeon before putting them back, the addon still remembers how they were outside.
- **In a fight** the game doesn't let addons change the window or what its icon does. The window fades but still works. Changes wait until the fight is over.
- **Any pet**, not only a hunter's: a warlock's demon too. Only the skills that can cast by themselves are listed.

## Commands

- `/petauto`: the settings.
- `/petauto preview`: the window as in a dungeon now (again to hide it).
- `/petauto on` | `off`: the addon on or off.
- `/petauto raids`: raids too, or dungeons only.
- `/petauto back`: put the skills back after a dungeon, or not.
- `/petauto sound`: the sound on or off.
- `/petauto status`: what the addon knows now.
- `/petauto minimap`: hide or show the minimap button.
- `/petauto reset`: the window back in the middle of the screen.

## Tests

`luajit tests/test_petautocastswitch.lua` runs the addon against a fake game API.

## License

MIT
