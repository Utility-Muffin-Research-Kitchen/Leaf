# Emulator core licenses

Leaf release ZIPs include prebuilt libretro cores and standalone emulators. Each
is the work of its respective authors and is distributed under its own license;
the full, verbatim license text for every one ships alongside this file in
`cores/<core>.txt`.

Leaf is free software and is distributed at no cost. Several cores below are
licensed for **non-commercial use only** - Leaf and these cores must never be
sold, bundled with hardware for sale, or otherwise used commercially.

The source of every core and emulator here is public, except for DraStic itself
in `fun_drastic`. The table links to it.

[Cores-spruce](https://github.com/Utility-Muffin-Research-Kitchen/Cores-spruce)
builds the libretro cores (it is forked from spruceOS's build lane, downstream
of [libretro-super](https://github.com/libretro/libretro-super)). The exact
commit of each core is in its
[config/mlp1-core-lock.json](https://github.com/Utility-Muffin-Research-Kitchen/Cores-spruce/blob/main/config/mlp1-core-lock.json),
or for Flycastrophe in
[config/mlp1-flycastrophe.lock.json](https://github.com/Utility-Muffin-Research-Kitchen/Cores-spruce/blob/main/config/mlp1-flycastrophe.lock.json).
`Leaf-<version>-SOURCES.txt`, which is in the same release as your Leaf ZIP,
names the Cores-spruce commit that your cores come from.

[leaf-sources](https://github.com/Utility-Muffin-Research-Kitchen/leaf-sources/releases)
has the complete source of DSperate, Yabadabadoo, YabaSanshiro and Flycastrophe as
archives, in the release with the number of your Leaf version.

Most libretro cores are built from those commits unchanged. Seven have a patch
of ours, which the table links to. EasyRPG has one changed line in the build
files of mpg123, a library inside it.

The standalone emulators are built by our own repos, which have the build
scripts, our patches and the exact upstream commit. The table links to our repo
first and then to the project it builds. Most emulators also bring the license
files of the libraries inside them, in their own folder under `emulators/`.

| Core | License | Source |
|---|---|---|
| arq_gba | GPL-2.0-or-later / MPL-2.0 / MIT | https://github.com/Arqulation/arqGBA/tree/v2.6.1 |
| arq_n64 | GPL-2.0-or-later / MIT / ISC / OFL-1.1 | https://github.com/Arqulation/arqN64/tree/0d4a3cbabf0bb9179985b207f8622128e90394f2 with [our patch](https://github.com/Utility-Muffin-Research-Kitchen/Cores-spruce/blob/main/patches/mlp1/arq_n64.patch) |
| arq_psx | GPL-2.0-or-later / BSD-3-Clause / BSD-2-Clause / MIT / Zlib | https://github.com/Arqulation/arqPSX/tree/v1.3 |
| dosbox_pure | GPL-2.0 | https://github.com/libretro/dosbox-pure |
| dsperate (standalone) | GPL-3.0-or-later / bundled third-party notices | https://github.com/Utility-Muffin-Research-Kitchen/DSperate-pak from https://github.com/beebono/DSperate |
| dsperate_tate (standalone) | GPL-3.0-or-later / bundled third-party notices | https://github.com/Utility-Muffin-Research-Kitchen/DSperate-pak from https://github.com/beebono/DSperate |
| fun_drastic (standalone) | Proprietary, used with permission | https://github.com/Utility-Muffin-Research-Kitchen/Fun-Drastic-standalone |
| easyrpg | GPL-3.0 / bundled third-party notices | https://github.com/EasyRPG/Player |
| fake08 | MIT | https://github.com/jtothebell/fake-08 |
| fbalpha2012 | FB Alpha (non-commercial) | https://github.com/libretro/fbalpha2012 |
| fbneo | FB Neo (non-commercial) | https://github.com/libretro/FBNeo |
| fceumm | GPL-2.0 | https://github.com/libretro/libretro-fceumm |
| flycastrophe | GPL-2.0 | https://github.com/Helaas/Flycastrophe |
| flycast_standalone (standalone) | GPL-2.0 / bundled third-party notices | https://github.com/Utility-Muffin-Research-Kitchen/Flycast-standalone from https://github.com/flyinghead/flycast |
| gambatte | GPL-2.0 | https://github.com/libretro/gambatte-libretro |
| genesis_plus_gx | Genesis Plus GX (non-commercial) | https://github.com/libretro/Genesis-Plus-GX |
| gpsp | GPL-2.0 | https://github.com/libretro/gpsp/tree/69e86ebe89f14c3f5f75b809c12c0a953b3d6ce4 |
| gw | zlib | https://github.com/libretro/gw-libretro |
| handy | zlib | https://github.com/libretro/libretro-handy |
| mame | GPL-2.0+ | https://github.com/libretro/mame |
| mame2003_plus | MAME (legacy, non-commercial) | https://github.com/libretro/mame2003-plus-libretro |
| mame2010 | MAME (legacy, non-commercial) | https://github.com/libretro/mame2010-libretro |
| mednafen_ngp | GPL-2.0 | https://github.com/libretro/beetle-ngp-libretro |
| mednafen_pce_fast | GPL-2.0 | https://github.com/libretro/beetle-pce-fast-libretro |
| mednafen_wswan | GPL-2.0 | https://github.com/libretro/beetle-wswan-libretro |
| mgba | MPL-2.0 | https://github.com/libretro/mgba |
| mupen64plus_standalone (standalone) | GPL-2.0 / MIT / bundled third-party notices | https://github.com/Utility-Muffin-Research-Kitchen/leaf-n64-standalone from https://github.com/josegonzalez/minui-n64-pak and the projects in `cores/mupen64plus_standalone.txt` |
| mupen64plus_next | GPL-2.0 | https://github.com/libretro/mupen64plus-libretro-nx with [our patch](https://github.com/Utility-Muffin-Research-Kitchen/Cores-spruce/blob/main/patches/mlp1/mupen64plus_next.patch) |
| np2kai | MIT | https://github.com/libretro/NP2kai with [our patch](https://github.com/Utility-Muffin-Research-Kitchen/Cores-spruce/blob/main/patches/mlp1/np2kai.patch) |
| pcsx_rearmed | GPL-2.0 | https://github.com/libretro/pcsx_rearmed |
| picodrive | PicoDrive (non-commercial) | https://github.com/libretro/picodrive |
| pokemini | GPL-3.0 | https://github.com/libretro/PokeMini with [our patch](https://github.com/Utility-Muffin-Research-Kitchen/Cores-spruce/blob/main/patches/mlp1/pokemini.patch) |
| ports (standalone) | MIT | https://github.com/Utility-Muffin-Research-Kitchen/Leaf |
| ppsspp (standalone) | GPL-2.0+, with GPL-3.0 parts / bundled third-party notices | https://github.com/Utility-Muffin-Research-Kitchen/PPSSPP-spruce from https://github.com/hrydgard/ppsspp |
| ppsspp_gles (standalone) | GPL-2.0+, with GPL-3.0 parts / bundled third-party notices | https://github.com/Utility-Muffin-Research-Kitchen/PPSSPP-spruce from https://github.com/hrydgard/ppsspp |
| prosystem | GPL-2.0 | https://github.com/libretro/prosystem-libretro |
| puae | GPL-2.0 | https://github.com/libretro/libretro-uae with [our patch](https://github.com/Utility-Muffin-Research-Kitchen/Cores-spruce/blob/main/patches/mlp1/puae.patch) |
| puae2021 | GPL-2.0 | https://github.com/libretro/libretro-uae with [our patch](https://github.com/Utility-Muffin-Research-Kitchen/Cores-spruce/blob/main/patches/mlp1/puae2021.patch) |
| snes9x | Snes9x (non-commercial) | https://github.com/libretro/snes9x |
| stella2014 | GPL-2.0 | https://github.com/libretro/stella2014-libretro |
| swanstation | GPL-3.0 | https://github.com/libretro/swanstation with [our patch](https://github.com/Utility-Muffin-Research-Kitchen/Cores-spruce/blob/main/patches/mlp1/swanstation.patch) |
| yabadabadoo | GPL-2.0-or-later, with a 32-bit RetroArch (GPL-3.0) | https://github.com/Utility-Muffin-Research-Kitchen/Yabadabadoo-pak from https://github.com/ProRapSuperstarOriginalMaster/Yabadabadoo |
| yabasanshiro_standalone (standalone) | GPL-2.0 | https://github.com/Utility-Muffin-Research-Kitchen/Yabasanshiro-standalone from https://github.com/sydarn/yabause |

Leaf never includes game ROMs or proprietary console BIOS files; users must
supply their own where an emulator requires them.

RetroArch itself is GPL-3.0. We build it from
https://github.com/libretro/RetroArch with the patches in
https://github.com/Utility-Muffin-Research-Kitchen/retroarch-builds.
