# Dimensions Collide: The RPG Game

Dimensions Collide is a Godot 4.7 RPG about heroes from different dimensions
who meet when their worlds collide. It is a from-scratch remake of an earlier
RPG Maker MV prototype. Accessibility is part of the design, including screen
reader support for blind players.

## What is in the game now

- Title screen with an intro video, main menu and story menu.
- Season select. Season 1 is playable, and Season 2 opens the battle test.
- Ported RPG Maker 2000/2003 maps, events, NPCs and item blocks.
- Turn-based battles with a command bar in the style of RPG Maker XP.
  The bar has Attack, Specials, Defend, Item and Escape.
- Battle enemies, target selection, skills, items and battle music.
- Dialogue boxes with character faces, a pause menu and a save menu.
- Online menu with login, lobby and a dedicated server.
- An accessibility manager with text-to-speech, typewriter text and
  screen reader mode.

## Requirements

Godot 4.7 (standard version, Forward Plus renderer).

## Open and run the game

1. Install Godot 4.7 from the official Godot website.
2. Open Godot and choose **Import**.
3. Select this repository's `project.godot` file.
4. Press **Run Project** (F5). The game starts at the title screen.

## Controls

- Arrow keys or W A S D: move in maps, move the menu cursor.
- Shift: walk faster in maps.
- Space: jump in maps, confirm in battle and menus.
- Z or Enter: confirm, talk and inspect.
- X or Escape: cancel or open the menu in maps.
- Gamepads also work.

## Project layout

- `scenes/`: game scenes (title, menus, levels, battle, cutscenes, server).
- `scripts/`: GDScript code (core, battle, levels, ui, server, net).
- `assets/`: audio, sprites, tilesets, backgrounds and ported map data.
- `tools/`: Python tools that convert the RPG Maker maps and events.
- `docs/`: notes about the project.

## Notes

- The `.godot` cache folder is ignored by git. Godot builds it again when the
  project opens.
- A large 4K wallpaper video in the project folder is not on GitHub, because
  GitHub does not accept files over 100 MB. The game does not use it.
- Some battle sound effect warnings can show in the console. They do not stop
  the game.

## Documentation

- `docs/getting-started-with-godot.md` explains the editor and project layout.
- `docs/accessibility-first-design.md` explains the accessibility approach.
- `docs/development-plan.md` gives a practical next-step roadmap.
