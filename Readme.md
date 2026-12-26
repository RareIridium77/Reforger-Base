# Reforger Base  

Author: [RareIridium77](https://github.com/RareIridium77)  
Version: see `Reforger.Version` in [reforger_init.lua](lua/autorun/reforger_init.lua)  
Settings: `reforger_menu` in the console, spawn menu, tab Reforger, or the icon Reforger in the context menu (C) for the main ones. Every page has presets, own ones are saved on your computer in `data/reforger/presets`  

Reforger Base is a shared system for Garry's Mod addons under the [Reforger] tag.  
Its main purpose is to provide a unified damage and logic framework for different vehicle systems, such as:

- **[LVS](https://github.com/SpaxscE/lvs_base)**
- **[Simfphys](https://github.com/SpaxscE/simfphys_base)** 
- **[GMod Glide](https://github.com/StyledStrike/gmod-glide)**

---

## Install
Subscribe on [Steam](https://steamcommunity.com/sharedfiles/filedetails/?id=3516478641), or put this folder into `garrysmod/addons` and restart the game or the server. At least one of LVS, Glide or Simfphys is needed, without them Reforger turns itself off. GitHub has the newest version.

The server asks GitHub once if there is a newer version, `reforger.update.check 0` turns it off.

---

## Documentation
Documentation is provided directly in the source code and in the project folders.  
Each core system, module, and entity includes inline documentation for developers.

- [Initialization](lua/autorun/Readme.md)
- [Core](lua/reforger/core/Readme.md): convars, logging, networking, loader
- [Modules](lua/reforger/modules/Readme.md): damage, vehicles, engines, rotors
- [Entities](lua/entities/Readme.md): hitboxes of players and engines

---

## Addons
- [Reforger-Damage-Reworked](https://github.com/RareIridium77/Reforger-Damage-Reworked): vehicle damage
- [Reforger-Factions](https://github.com/RareIridium77/Reforger-Factions): sides, classes, flags, spawn points and vehicle places
- [Reforger-Stupid-Bots](https://github.com/RareIridium77/Reforger-Stupid-Bots): player bots that fight in squads and use vehicles, needs Reforger-Factions
- [Reforger-Effects](https://github.com/RareIridium77/Reforger-Effects): distant sounds of vehicles and weapons, WIP
- [Reforger-Battle-Watch](https://github.com/RareIridium77/Reforger-Battle-Watch): map of the battle in the browser, needs Reforger-Stupid-Bots

---

## Potentially Conflicting Addons
These addons may interfere with Reforger’s damage logic and cause unintended behavior:  

- [Damage Players In Seats](https://steamcommunity.com/sharedfiles/filedetails/?id=428278317)  
  _May apply additional damage to players inside vehicles, or cause performance issues._  

- [[LVS & Simfphys] Derby and more crash damage](https://steamcommunity.com/sharedfiles/filedetails/?id=3327523626)  
  _May override or conflict with Reforger’s collision damage system._  

- [!*$%? ERRORS by Earu](https://steamcommunity.com/sharedfiles/filedetails/?id=1604765873)  
  _Breaks `reforger_base_entity` damage handling._  

---

## License
MIT, see [LICENSE](LICENSE). Use it, change it, reupload it, but keep the author and the license text.
