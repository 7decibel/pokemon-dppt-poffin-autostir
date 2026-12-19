# Pokemon DPPt Poffin Auto-stir

Automatically stirs the poffin minigame for you in Pokemons Diamond, Pearl, Platinum, and derivatory ROM hacks like Plat Kaizo and Renegade Platinum on DeSmuME or melonDS. It follows the direction arrow and keeps the batter at a speed calculated through the source code located at [pret/pokeplatinum](https://github.com/pret/pokeplatinum) to make 100% perfect poffins.

This is intended to keep an emulator player's wrist safe from tendonitis or carpal tunnel <3

Tested on Pokemon Platinum Kaizo in DeSmuME.

## Requirements
- Windows 10 or 11
- DeSmuME or melonDS

## How to use
1. Download `Poffin Stirrer.bat` and double click it. A console window will open and find your emu via windows process name.
2. Focus click back onto the emu window and begin making a poffin.
3. Anytime before stirring begins, press `'` (apostrophe). It will start stirring when the script detects the first arrow.
4. Press `'` again to stop stirring.

## Controls
Keys only work while the emulator window is focused.

  | Key | What it does |
  | --- | --- |
  | `'` | Auto on / off |
  | `;` | Preview the stirring circle without clicking (to check the aim) |
  | `M` | Toggle between horizontal and vertical orientation |

Clicking out of the emulator (or Alt+Tab) stops stirring right away.
Close the console window to quit.

Keep the emulator at 100% speed and keep the emulator window UNCOVERED.
NOTE THIS IS ALSO NOT TESTED WITH THE EMULATOR WINDOW BEING FULLSCREEN. It will work if it is NOT maximized to any size ratio your window is at. Stretching the image from its normal ratio might fuck up the aim and if it fucks up your poffin sorry but I warned you!

The game also takes over your mouse while stirring, so don't attempt to use your mouse for anything else until you stop the script.

## Credits
The game mechanics come from the [pret/pokeplatinum](https://github.com/pret/pokeplatinum) decompilation.
