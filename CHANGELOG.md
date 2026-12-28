# Changelog

## Unreleased

- **Growl switches in dungeons again.** In a dungeon on WoW Forever the game ignored `/petautocastoff Growl` from the icon, while in a battleground the same command worked. Now, when the command does nothing somewhere, the addon says so once. From the next click on, the icon right-clicks the skill on the pet bar there, as you would by hand. It remembers this for all your characters, and `/petauto status` lists those places.
- That right-click switches a skill each time it runs. So after one click the icon doesn't right-click again until the addon has looked at the pet bar, and a quick second click can't switch the skill back. In a fight the icon uses only the command (the game lets no addon change its macro then). With Shift held the right-click is skipped, because Shift-clicking the pet bar would take the skill off it.

## 1.3.3

- After a click the addon looks twice (after 1 and 3 seconds) before it says the game didn't switch something, since the game can be slow in a dungeon. The line now says which way, for example "did not switch Growl off".
- `/petauto log` shows the last clicks on the window's icon (where, what was asked, the macro), what the addon saw after each, and what the game changed on the pet bar. It is kept with the character's settings, for a report.

## 1.3.2

- The addon can see and set only the behaviors on your pet bar. When none is there, the settings now say so and tell you to drag them there from the pet's spellbook. Before, they said "now none" and nothing was switched in a dungeon. A behavior you chose that isn't on the bar is named too, and `/petauto status` says the same.
- The pet's behavior is read also when the game gives it some other way: not marked as a command, or by its name ("Defensive") or its picture's name only.
- The settings' subtitle no longer runs under the close button. It is shorter now and stops before the button.
- `/petauto bar` shows the pet bar as the addon reads it, slot by slot, for a report. `/petauto status` says the pet's behavior now.

## 1.3.1

- **Now on CurseForge.** Install and update it with the CurseForge app: pick your *WoW Forever* installation first. The addon itself is the same as in 1.3.0.

## 1.3.0

- Scenarios have their own choices, on a Scenarios tab (`/petauto preview scenario` in the chat). Until now the addon did nothing in them, and it still does nothing there until you choose something.

## 1.2.0

- Raids have their own choices too, on a Raids tab (`/petauto preview raid` in the chat). They start as your dungeon choices were, so nothing changes in raids until you change them there. If "In raids too" was off, they start empty. That option and `/petauto raids` are gone: an empty Raids tab means the addon does nothing in raids.

## 1.1.0

- Battlegrounds and arenas, with their own choices: the behavior and each skill, set apart from the dungeon ones. The settings have a tab for each (Dungeons, Battlegrounds & arenas), and Preview shows the tab you are on (`/petauto preview bg` in the chat). After a battleground or an arena, the window offers to put the pet back as it was, as after a dungeon.

## 1.0.0

- First version. In a dungeon (and in raids, if you want), a window lists the pet skills that aren't as you chose. One click on its icon switches them all. A key can do it too. After you leave, the window offers to put them back as they were.
- The pet's behavior too: Leave, Assist, Defensive or Passive in a dungeon. The same click sets it, and it goes back as it was after you leave. On a mount the game sets the pet to Passive, so the addon waits until you are off it.
- Settings window (`/petauto`, the minimap button): the behavior, Leave, On or Off for each skill, raids, back as before, the sound, the minimap button, and a Preview.
