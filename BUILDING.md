# Building TotA for your iPhone

This guide goes from your own Tales of the Abyss disc to the game on your iPhone. You only need to type a couple of
commands. Everything else is clicking.

**Before you start:** this is an unofficial hobby port with no guaranteed support. It's been played on one phone (an
iPhone Duo) and its layout checked on regular iPhones in the simulator.

## 1. Get the Mac ready (once)

You need a Mac with Apple silicon (M1 or newer) and about **25 GB of free space**.

1. Install **Xcode** from the Mac App Store, open it once and let it install its components. Make sure the
   **iOS** platform is installed (Xcode → Settings → Components).
2. Install **Homebrew** from [brew.sh](https://brew.sh) if you don't have it.
3. Open **Terminal** and install the tools:
   ```bash
   brew install bash cmake ninja python xdelta sdl2
   ```
4. Download this project (the green **Code** button → **Download ZIP**, or `git clone`) and put it in a folder
   **without spaces in its path**, for example `~/TotA-iOS`.

## 2. Get your disc ready

You need **your own** Tales of the Abyss (USA) disc as an `.iso` file. A clean Redump-style dump has md5
`7629b262da685bc46fcb1e6d5fc831e0`. The script checks it and tells you if it's something else.

**Partial Undub (optional):** download *Partial Undub v1.0* (`.xdelta`) from
[lifebottle/Tales-of-the-Abyss-Undub](https://github.com/lifebottle/Tales-of-the-Abyss-Undub/releases). The
script applies it for you. It needs the clean disc above. If you already patched your disc yourself, just use that
`.iso` and skip `--undub`.

## 3. Build the app

In Terminal, go to the project folder and run the script with your disc:

```bash
cd ~/TotA-iOS
./make_ipa.sh ~/Downloads/"Tales of the Abyss (USA).iso"
```

With the undub, and with your texture pack to get the title-logo icon (making that icon needs two Python packages:
`python3 -m pip install pillow==10.1.0 numpy==2.5.5`):

```bash
./make_ipa.sh ~/Downloads/"Tales of the Abyss (USA).iso" --undub ~/Downloads/partial.xdelta --textures ~/Downloads/SLUS-21386
```

The script takes 7 steps and prints each one. **The first run takes about an hour.** It translates the game,
downloads and builds the libraries and PCSX2's graphics core, then builds the app. Later runs reuse all of that.
When it's done you get:

```
Done: dist/TotA.ipa
```

**Building without downloading:** if this repository's release has a `tota-deps-v1.tar`, download it and put it in the
project's `dist/` folder before running the script. It holds every library the build needs, and the script then
downloads nothing (it still checks every file's SHA-256). You can also make it yourself with `./make_deps_archive.sh`.

Other options: `--name` (the name under the icon), `--bundle-id`, `--deps FILE` (a deps archive somewhere else), and
`--clean` (start over).
`./make_ipa.sh --help` lists them.

> The `.ipa` contains code translated from your disc. Keep it to yourself.

## 4. Install it on your iPhone

### With Sideloadly (easiest)

1. Install [Sideloadly](https://sideloadly.io) on the Mac and connect your iPhone with a cable.
2. Drag `dist/TotA.ipa` into Sideloadly, enter your Apple ID and press **Start**.
3. On the iPhone: **Settings → General → VPN & Device Management**, trust your Apple ID.
4. On iOS 16 and later, turn on **Developer Mode** when asked (Settings → Privacy & Security → Developer Mode). The
   phone restarts.

With a free Apple ID the app works for 7 days. Re-install it with Sideloadly to refresh it. Your save and files stay.

### With AltStore

Install [AltStore](https://altstore.io), then in AltStore → My Apps press **+** and pick `TotA.ipa` (send it to the
phone with AirDrop or Files first). AltStore refreshes it for you every week.

### With Xcode (developer account)

If you have an Apple developer account, you can sign the app in Xcode instead: open
`build/ios-release/app/ps2-native-recomp.xcodeproj`, pick the **ps2run** target, set your team under Signing &
Capabilities and run it on your phone. A paid account can also add the *Increased Memory Limit* capability, which
helps on phones with less memory.

## 5. Put your disc (and textures) on the phone

The app reads everything from its own folder, which you can open from the Mac or from the Files app.

1. Connect the iPhone, open **Finder**, select the iPhone and go to the **Files** tab.
2. Drag your `.iso` onto **TotA**. **Use the same disc you built from** (with the undub if you built with it).
   If you used `--undub`, the patched disc is `build/ios-release/TotA-undub.iso`.
3. **HD textures (optional):** copy your pack's `SLUS-21386` folder (the one that holds `replacements`) into
   **TotA → pcsx2-gs → textures**. The `pcsx2-gs` folder appears after the first start. Large packs take a while
   to copy. Then turn **HD textures** on in the settings panel and restart the app.

The folder ends up like this:

```
TotA/
  Tales of the Abyss (USA).iso
  memcards/card.ps2              your save (back it up from here)
  pcsx2-gs/textures/SLUS-21386/  your HD texture pack
  env.txt                        settings the panel writes
```

## 6. Play

- **Settings:** tap the gear at the top of the screen, or press **Select + Start** (or the PS/Home button) on a
  controller.
  - **Frame rate** 30 / 60 / 120 (60 is the default; 120 needs a ProMotion screen and falls back to 60 if the phone
    can't keep up)
  - **Resolution** 2× / 3× / 4× (from the next start; the first start picks one for your phone's screen)
  - **Touch controls** Auto / On / Off
  - **HD textures** On / Off (from the next start)
- **Controllers:** connect it in iPhone Settings → Bluetooth. The touch controls hide while a controller is
  connected (with Auto).
- **Saves:** the game saves to `memcards/card.ps2`. Copy that file out now and then to back it up.

## Troubleshooting

- **The script stops with an error:** it names a log in `build/ios-release/logs/`. Look at the end of that file. Run
  the script again after fixing the problem; finished steps are skipped. `--clean` starts over.
- **"Xcode has no iOS SDK":** Xcode → Settings → Components → install iOS.
- **"move this folder somewhere without spaces":** one of the libraries can't handle spaces in paths.
- **The app says to copy a disc image:** the `.iso` isn't in the TotA folder yet (step 5).
- **The app closes by itself:** it may be running out of memory. Try 2× resolution, or turn HD textures off.
- **120 fps feels like 60:** turn off Low Power Mode and *Limit Frame Rate* (Settings → Accessibility → Motion). The
  panel tells you when 120 fell back to 60.
- **The app stopped opening after a week:** that's the free Apple ID limit. Re-install it with Sideloadly or
  refresh it in AltStore.
