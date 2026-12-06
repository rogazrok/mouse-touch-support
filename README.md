# Mouse & Touch Support

Play with the mouse as if the game always had it: point at a menu row to
highlight it, click to choose it, drag party Pokémon to switch them. On phones
and tablets, tap and swipe next to the on-screen pad.

- **Games:** Red, Blue, Yellow, Gold, Silver, Crystal, FireRed, LeafGreen,
  Emerald, Ruby, Sapphire
- **Game version:** 0.4.9 or newer
- **Mod version:** 1.0.0

The mod drives the game's own cursors and buttons. It adds no panels or icons,
and it does not touch your save, the story or the balance. Walking stays on
the keyboard or pad.

## Install

1. Download `mouse_touch_support-<version>.zip` from the
   [Releases](../../releases) page.
2. Unpack it into the game's mods folder, so that you get
   `%APPDATA%\pokemon-love2d\mods\mouse_control\manifest.json`.
3. Start the game. The mod is on by default.

To remove it, delete the `mouse_touch_support` folder. It leaves nothing behind.

## Controls

### Mouse

| Input | What it does |
|---|---|
| Move the pointer | Highlights the menu row under it |
| Left click on a row | Chooses it (A) |
| Left click on the text box | Next line (A). Hold the button to speed the text up, like holding A |
| Left click in the field | Acts on the tile the player is facing (A) |
| Left click in a cutscene | Skips ahead (A) |
| Right click | Back (B). Hold it like holding B |
| Middle click | START |
| Wheel | Scrolls long lists. In quantity boxes, counts up and down |
| Drag a party Pokémon onto another | Switches them |
| Side buttons (Gen 3) | Back = L, Forward = R: page through bag pockets and screens |

The left button only acts on what it points at. On a screen the mod does not
know, it does nothing, so a click never picks the wrong thing. Keys and the
right button always work.

When a new screen opens under a resting pointer, its cursor stays where the
game put it until you move the mouse.

More, by screen:

- **Bag (Gen 2, Gen 3):** click a part of the bag picture to open that pocket.
- **PC (Gen 3):** drag Pokémon between boxes in MOVE POKÉMON mode.
- **Maps:** click a place on the town map / PokéNav map to move the cursor
  there.
- **Pokédex, Pokégear, shops, Day Care, mail, link rooms, minigames,
  Battle Frontier, contests:** rows and on-screen labels are clickable.

### Keyboard typing

On any screen with an on-screen keyboard (names of the player, rival,
Pokémon and boxes, mail, link addresses), type on your real keyboard.
Backspace deletes, Enter finishes, Shift or Caps Lock gives capitals. Arrows,
Escape and the F keys work as before.

### Touch (phones and tablets)

The game's own touch pad keeps priority: a touch that starts on a virtual
button goes to the pad.

| Gesture | What it does |
|---|---|
| Tap a menu row | Chooses it |
| Tap the text box, the tile in front of the player, or a cutscene | A |
| Swipe up / down | Scrolls lists |
| Drag a party Pokémon onto another | Switches them |

B and START stay on the pad.

### Options

`START > MODS > Mouse & Touch Support`, or the launcher's settings panel.

| Option | Default | What it does |
|---|---|---|
| MOUSE SUPPORT | ON | Mouse control (desktop) |
| TYPE NAMES | ON | Keyboard typing on name screens (desktop) |
| TOUCH MENUS | ON | Tapping menu rows (phones and tablets) |

With an option OFF, the mod does nothing for that input.

## Safety: what happens after a game update

The mod reads parts of the game's engine (menu classes, screen layouts). A
game update can change them. The mod is built so that this never breaks the
game:

- **At start** it checks that the engine parts it needs are still there. If
  one is missing, the mod does not start.
- **While playing**, every hook is guarded. An error in the mod is skipped
  and the game carries on as if the mod were not installed. After 30 errors
  the mod switches itself off for the session.
- **When it switches off**, all held buttons are released, a message
  "MOUSE & TOUCH SUPPORT HAS STOPPED WORKING" is shown for about 20 seconds, and
  then a thin strip stays at the bottom of the screen. The reason goes to the
  game's log.
- The game refuses to load the mod on a version older than 0.4.9 or on
  2.0 and newer.

If you see the message, the game itself is fine. Wait for a mod update, or
open an [issue](../../issues) with the text after "details:".

A changed screen layout that does not cause errors cannot be detected: clicks
could land on the wrong row there. If that happens, turn MOUSE SUPPORT off
and report the screen.

## Compatibility with other mods

Mouse & Touch Support uses only the engine's official hooks and never edits another
mod's files. Rows that other mods add to the game's menus, or menus they
build from the engine's own widgets (`mod.ui` Menu, ListMenu, ChoiceBox,
TextBox, QuantityBox), are ordinary rows and work with the mouse.

### Supported

Checked together with Mouse & Touch Support:

| Mod | Version checked | Notes |
|---|---|---|
| Gen 3 Box | 1.27.9 | It has its own mouse and touch for the PC. While it is on, Mouse & Touch Support leaves the PC screen to it, so no click counts twice. Right click = B still works there |
| Modern Field Moves | 1.3.1 | Its town-map FLY works with the mouse. Hoenn PokéNav map: left = FLY, middle = closer look, right = back. FireRed map: left = FLY, middle = dungeon guide |
| Quality of Life | 1.3.0 | |
| Wilds of Kanto | 2.1.9 | |
| Exp Share | 0.1.11 | |
| Free Fly | 1.8.1 | |
| Soaring World | 1.0.2 | |
| Shiny Pokemon | 1.0.1 | |
| Unique Menu Icons | 1.5.0 | |

### Partial or not checked

| Mod | What to expect |
|---|---|
| Soaring World Emerald – Hoenn World, and other mods with a 3D world view | Menus work. In the field, a left click is A anywhere instead of only on the tile in front of the player |
| Untamed Advanced | Not checked. Menus built from the game's widgets should work |
| Useful Move Info | Not checked |
| Mods that draw whole screens with their own code (not `mod.ui`) | The left button does nothing on those screens. Keys, wheel and right click (B) work |

### Not recommended together

| Mod | Why |
|---|---|
| Battle Art Voxel Fork, first- / third-person camera (Gen 1) | While that camera is on, it captures the mouse everywhere, menus included, and uses the buttons as A / B itself. Mouse & Touch Support steps aside so the camera keeps working, so the pointer cannot pick menu rows. Turn the camera off in that mod's settings to get full mouse control |
| Useful Bag, FULLSCREEN BAG MENUS (Gen 1) | It draws the bag and PC item lists itself, so clicks cannot be matched to rows. Mouse & Touch Support does not pick anything there rather than the wrong item. Keys, wheel and right click work. Turning FULLSCREEN BAG MENUS off should give the normal bag back (not checked with the mouse) |

## Known limits

- Not yet checked in the real game: link play with a second player, touch on a
  real Android device, UI LAYOUT: DYNAMIC, the TILT camera.
- Emerald / Ruby / Sapphire: contests, Battle Dome, the CONDITION graph,
  placing decorations, the Berry Blender and the R/S mail composer were set up
  from the engine's code and need more play-testing.
- By wheel only: the Pokémon picker beside the Emerald CONDITION graph and the
  map inside the Frontier Pass.
- Items in the Gen 3 PC are not dragged; Pokémon are.

Found a screen where a click does the wrong thing? Open an
[issue](../../issues) with the game, the screen and what you clicked.

## For developers

The `tests` folder runs the mod against a real engine build in LÖVE
(`C:\Program Files\LOVE\lovec.exe`). It is not part of the release.

```powershell
powershell -ExecutionPolicy Bypass -File tests\run.ps1
```

```powershell
powershell -ExecutionPolicy Bypass -File tests\release.ps1
```

`run.ps1` is the regression suite. `release.ps1` adds a check per game and
a click-zone audit. `install.ps1` copies this checkout into the game's mods
folder.

Files: `main.lua` loads the generation's adapter; `guard.lua` is the safety
net; `mouse.lua` maps the pointer onto rows; `mouse_gen1/2/3.lua` describe
each generation's screens, with the Gen 3 screens in `gen3_*.lua`;
`typing.lua` is keyboard typing.
