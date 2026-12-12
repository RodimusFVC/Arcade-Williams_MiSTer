<p align="center">
  <img src="Useful Information/Defender.png" width="260">
  <img src="Useful Information/Mayday.png" width="260">
  <img src="Useful Information/Colony7.png" width="260">
  <img src="Useful Information/Stargate.png" width="260">
  <img src="Useful Information/Bubbles.png" width="260">
  <img src="Useful Information/Conquest.png" width="260">
  <img src="Useful Information/Jin.png" width="260">
  <img src="Useful Information/Joust.png" width="260">
  <img src="Useful Information/Robotron.png" width="260">
  <img src="Useful Information/Sinistar.png" width="260">
  <img src="Useful Information/Splat.png" width="260">
  <img src="Useful Information/Blaster.png" width="260">
  <img src="Useful Information/MysticMarathon.png" width="260">
  <img src="Useful Information/PlayBall.png" width="260">
  <img src="Useful Information/Inferno.png" width="260">
  <img src="Useful Information/TurkeyShoot.png" width="260">
  <img src="Useful Information/AlienArena.png" width="260">
  <img src="Useful Information/SpeedBall.png" width="260">
  <img src="Useful Information/Joust2.png" width="260">
  <img src="Useful Information/LottoFun.png" width="260">
</p>

<h1 align="center">Williams FPGA Core</h1>

<p align="center">
  Arcade hardware implementation for MiSTer FPGA
</p>

---

## Overview

FPGA implementation of **Defender (1980)** and the other games of Williams' 6809 arcade hardware: the first generation
(Defender, Stargate, Robotron 2084, Joust, Bubbles, Sinistar, Splat, Blaster and the licensed / third-party games on it)
and the second generation (Mystic Marathon, Turkey Shoot, Inferno, Joust 2). One core runs them all; the `.mra` you
launch selects the game. Everything in MAME's `williams.cpp` is supported except Star Rider (laserdisc), the Williams
Multigame and Predators.

This core targets MiSTer FPGA and aims for accurate gameplay behavior, video timing, and sound reproduction.

---

## Core Information

| Field        | Value |
|--------------|--------|
| Core Name    | Williams |
| Developer    | Williams Electronics (and licensees) |
| Players      | 1–2 alternating |

## Games

20 games, plus 38 other versions in `_alternatives`:

| Game | Year | Genre | MAME set | Other versions (`_alternatives`) |
|------|------|-------|----------|----------------------------------|
| Defender | 1980 | Shooter | `defender` | Attack (Bootleg Of Defender), Defence Command (Bootleg Of Defender), Defender (Blue Label), Defender (Green Label), Defender (White Label), Defense (Bootleg Of Defender), Defense Command (Bootleg Of Defender), Galaxy Wars II (Bootleg Of Defender), Next Century (Bootleg Of Defender), Operacion Defender (Bootleg Of Defender), Star Trek (Bootleg Of Defender), T.T Defender, Tornado (Bootleg Of Defender, Set 1), Zero (Bootleg Of Defender, Set 1), Zero (Bootleg Of Defender, Set 2) |
| Mayday | 1980 | Shooter | `mayday` | Battle Zone (Bootleg Of Mayday), Mayday (Set 2), Mayday (Set 3) |
| Colony 7 | 1981 | Shooter | `colony7` | Colony 7 (Set 2) |
| Stargate | 1981 | Shooter | `stargate` | – |
| Bubbles | 1982 | Maze | `bubbles` | Bubbles (Prototype), Bubbles (Solid Red Label) |
| Conquest (prototype: no coin, press Start) | 1982 | Shooter | `conquest` | – |
| Jin | 1982 | Maze | `jin` | – |
| Joust | 1982 | Platform | `joust` | Joust (Red Label), Joust (Yellow Label) |
| Robotron 2084 | 1982 | Shooter | `robotron` | Robotron 2084 (1987 'Shot-In-The-Corner' Bug Fix), Robotron 2084 (2012 'Wave 201 Start' Hack), Robotron 2084 (2015 'Tie-Die V2' Hack), Robotron 2084 (Release 3, Prototype), Robotron 2084 (Release 4, Yellow-Orange Label), Robotron 2084 (Unidesa License) |
| Sinistar | 1982 | Shooter | `sinistar` | Sinistar (AMOA-82 Prototype), Sinistar (Revision 2, Cockpit), Sinistar (Revision 2, Upright), Sinistar (Revision 3, Cockpit) |
| Splat | 1982 | Shooter | `splat` | – |
| Blaster | 1983 | Shooter | `blaster` | Blaster (Conversion Kit), Blaster (Location Test) |
| Mystic Marathon | 1983 | Sports | `mysticm` | Mystic Marathon (Prototype) |
| PlayBall | 1983 | Sports | `playball` | – |
| Inferno | 1984 | Shooter | `inferno` | – |
| Turkey Shoot | 1984 | Shooter | `tshoot` | – |
| Alien Arena | 1985 | Shooter | `alienar` | Alien Arena (Stargate Sound) |
| Speed Ball | 1985 | Sports | `spdball` | – |
| Joust 2 - Survival Of The Fittest | 1986 | Platform | `joust2` | Joust 2 - Survival Of The Fittest (Revision 1) |
| Lotto Fun | 1987 | Casino | `lottofun` | – |

---

## Controls

Default MiSTer gamepad mapping:

| Games | D-Pad / Joystick | A | B | X | Y | Select | Start | Right Shoulder | Left Shoulder |
|-------|------------------|---|---|---|---|--------|-------|----------------|---------------|
| Defender | 2-way vertical | Thrust | Fire | Smart Bomb | Hyperspace | Coin | Start | Reverse | Pause |
| Mayday | 8-way | Fire | Mayday | Back Fire | – | Coin | Start 1P | Start 2P | Pause |
| Colony 7 | 8-way | Button 1 | Button 2 | Button 3 | – | Coin | Start 1P | Start 2P | Pause |
| Stargate | 2-way vertical | Thrust | Fire | Smart Bomb | Hyperspace | Coin | Start | Reverse | Inviso |
| Bubbles | 4-way | – | – | – | – | Coin | Start 1P | Start 2P | Pause |
| Conquest | Dial: mouse X, left analog stick or D-pad | Fire | Thrust | – | – | Coin | Start 1P | Start 2P | Pause |
| Jin | 4-way | Button 1 | Button 2 | – | – | Coin | Start 1P | Start 2P | Pause |
| Joust | 2-way horizontal | Flap | – | – | – | Coin | Start 1P | Start 2P | Pause |
| Robotron 2084 | 8-way (move) + 8-way (fire) | Fire Right | Fire Down | Fire Up | Fire Left | Coin | Start | – | Pause |
| Sinistar | 49-way (8-way here) | Fire | Sinibomb | – | – | Coin | Start 1P | Start 2P | Pause |
| Splat | 8-way (move) + 8-way (throw) | Throw Right | Throw Down | Throw Up | Throw Left | Coin | Start 1P | Start 2P | Pause |
| Blaster | 49-way (8-way here) | Button 1 | Button 2 | Button 3 | – | Coin | Start 1P | Start 2P | Pause |
| Mystic Marathon | 8-way | Jump | – | – | – | Coin | Start 1P | Start 2P | Pause |
| PlayBall | 2-way horizontal | – | – | – | – | Coin | Start 1P | Start 2P | Pause |
| Inferno | 8-way (move) + 8-way (fire) | Fire Right | Fire Down | Fire Up | Fire Left | Coin | Start | Trigger | Pause |
| Turkey Shoot | Gun: left analog stick or D-pad | Fire | Grenade | Gobble | – | Coin | Start 1P | Start 2P | Pause |
| Alien Arena | 4-way | Fire | Button 2 | – | – | Coin | Start 1P | Start 2P | Pause |
| Speed Ball | Trackball: mouse (P1) or left analog stick | Button | – | – | – | Coin | Start 1P | Start 2P | Pause |
| Joust 2 - Survival Of The Fittest | 2-way horizontal | Flap | Transform | – | – | Coin | Start 1P | Start 2P | Pause |
| Lotto Fun | 8-way | – | – | – | – | Coin | Start | – | Pause |

Service controls on every game (keyboard): **9** Advance, **0** Auto Up / Manual Down, **8** High Score Reset.
They can also be mapped to free pad buttons in the core's button setup.

---

## Features

- Arcade-accurate CPU timing (6809 main CPU, 6800 sound CPU, blitter on the second-generation boards)
- Game settings and high scores saved in the game's own CMOS RAM (NVRAM, Autosave on by default)
- Defender and Stargate: Game Options > Controls (Standard / Mode 1 / Mode 2: reverse on the joystick)
- Speed Ball: trackball speed setting
- Flip Screen option: the whole picture turned 180° in the core (HDMI and analog)
- MiSTer-compatible .mra provided
- Verified ROM definitions with checksums

---

## ROM Requirements

ROM files are **not included**.

To use this arcade core, you must provide legally obtained ROM files.

To simplify setup:

- `.mra` files are provided in the **Releases** section.
- The `.mra` specifies all required ROM files along with checksums.
- The ROM `.zip` filename corresponds to the naming convention used by the MAME project.

For setup instructions and environment configuration, refer to:

MiSTer Arcade ROM guide:  
https://github.com/MiSTer-devel/Main_MiSTer/wiki/Arcade-Roms

---

## Installation

1. Copy the core `.rbf` file to your MiSTer `/_Arcade/cores` folder.
2. Copy the `.mra` files to your MiSTer `/_Arcade` folder, including the `_alternatives` folder (other versions of
   the games).
3. Place the appropriate ROM `.zip` files in your `/games/mame` directory.
4. Launch the core from the MiSTer Arcade menu.

---

## Legal Notice

This project contains **no copyrighted game data**.

Users are responsible for obtaining and using ROM files in accordance with applicable laws.

Do not request ROM files in issues or discussions.

---

## Credits

FPGA core development: RodimusFVC  
Original arcade games © Williams Electronics and their licensees (Vid Kidz, Taito, Hoei, Falcon, Duncan Brown,
HAR Management)
