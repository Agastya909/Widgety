<div align="center">

# Widgety

**Now playing, a clock and the weather, right on your Mac's lock screen.**

![macOS 26+](https://img.shields.io/badge/macOS-26%2B-black?logo=apple)
![Swift](https://img.shields.io/badge/Swift-SwiftUI-F05138?logo=swift&logoColor=white)
[![Download](https://img.shields.io/github/v/release/Agastya909/Widgety?label=download&color=green)](https://github.com/Agastya909/Widgety/releases/latest)
[![MIT License](https://img.shields.io/badge/licence-MIT-blue)](LICENSE)

<img src="images/hero.jpg" alt="Widgety on a grey wallpaper: date, large clock and weather on the left, a music player with album art on the right" width="100%">

</div>

Widgety is a small menu bar app. Lock your Mac and it shows what's playing, with controls that work without unlocking. Your wallpaper and the password or Touch ID prompt stay where they are.

- **Music player:** album art, title, artist, a progress bar you can click or drag, previous, play/pause, next and volume. Shuffle and repeat appear for players that offer them. It works with any app that shows up in macOS's Now Playing, including browsers.
- **A progress bar that moves with the music:** bass makes slow swells, and treble adds small ripples.
- **Clock and weather:** digital or analog, with the temperature, conditions, and the day's high and low.
- **Three themes:** Dark, Light, and Album, which takes its colours from the cover.

> The pictures here show Widgety's real panels with made-up songs and covers.

## Before you start

1. **You need macOS 26 or later.** Widgety is built for Apple silicon and Intel, but hasn't been tested on a real Intel Mac yet.
2. **Turn off Apple's lock screen clock,** or you'll see two clocks. Open **System Settings → Lock Screen** and set **Show large clock** to **Never**.
3. **Optional: use a monochrome wallpaper.** Plain greys and soft gradients look best, because the glass, the text and the album colours stand out. Any wallpaper works. If yours is bright or busy, try the Light theme or move the Glass slider towards Solid.

## Install

1. Download the DMG from the [latest release](https://github.com/Agastya909/Widgety/releases/latest), open it, and drag **Widgety** to **Applications**.
2. Open Widgety. macOS will block it the first time, because the app isn't notarized by Apple.
3. Go to **System Settings → Privacy & Security**, scroll down, click **Open Anyway**, and confirm.

<details>
<summary><b>Or build it yourself</b> (needs Xcode 26 or later)</summary>

```sh
git clone https://github.com/Agastya909/Widgety.git
cd Widgety
xcodebuild -project Widgety.xcodeproj -scheme Widgety -configuration Release -derivedDataPath build build
cp -R build/Build/Products/Release/Widgety.app /Applications/
open /Applications/Widgety.app
```

</details>

### First steps

The first time you open Widgety, a setup screen asks for the two optional permissions and helps you turn off Apple's clock.

<p align="center"><img src="images/setup.png" alt="The setup screen, asking for location and system audio" width="460"></p>

1. Click **Allow** for the parts you want, then **Done**.
2. Play something and lock your Mac with <kbd>⌃</kbd> <kbd>⌘</kbd> <kbd>Q</kbd>.
3. To change how it looks, click the **♫** icon in the menu bar and choose **Settings…**

Widgety opens at login from then on. You can turn that off in Settings.

> [!TIP]
> After you update Widgety, macOS may ask for permissions again. Widgety asks when it starts, because you can't answer on the lock screen.

## Themes

<img src="images/themes.jpg" alt="The player in the Dark, Light and Album themes" width="100%">

## When nothing is playing

The clock and weather move to the centre. Choose a digital or an analog clock.

<img src="images/clocks.jpg" alt="The digital clock and the analog clock, each with the date and weather" width="100%">

## Settings

The top of the window previews your lock screen, with the song that's playing, and changes as you move each control.

<p align="center"><img src="images/settings.png" alt="Widgety's settings window, with a live preview above the controls" width="720"></p>

**Look**

| Setting | What it does |
|---|---|
| **Theme** | Dark, Light, or Album |
| **Clock** | Digital or analog |
| **Album colour** | How strongly the cover's colours fill the player. Album theme only |
| **Glass** | How see-through the player is, from Clear to Solid |
| **Reset to defaults** | Resets the theme, clock, sliders, hide timer and display. Your switches and permissions stay as they are |

**Player**

| Setting | What it does |
|---|---|
| **Beats** | Makes the progress bar move with the music. Needs the system audio permission |
| **Hide when paused** | Never, or after 1, 5 or 10 minutes |
| **Control YouTube Music** | Adds shuffle, repeat and sharper covers, and the volume bar moves YouTube Music's own slider instead of the Mac's volume. Brave only. [Needs a short setup](#youtube-music-controls) |
| **Movement** | How tall the waves get, from Calm to Strong |
| **Waves** | Their shape, from long and Smooth to short and Rigid |

**Mac**

| Setting | What it does |
|---|---|
| **Show on** | Which display shows Widgety. Appears only when you have more than one |
| **Open at login** | Starts Widgety when you log in |
| **Saved covers** | Clears saved album covers. Widgety keeps up to 100 MB |

**Permissions** lists what Widgety can use, why, and whether it's allowed.

### Smooth or rigid waves

<img src="images/waves.gif" alt="The moving progress bar at Smooth, Default and Rigid" width="560">

If you've turned on **Reduce motion** in macOS, the progress bar stays still.

## Permissions

Widgety asks only for what a feature needs. Everything else keeps working if you say no.

| Permission | Why | Without it |
|---|---|---|
| **Location** | To show the weather for your city | No weather |
| **System audio recording** | To measure how loud the bass, middle and treble are for Beats. Sound is measured in memory, and never saved or sent | The progress bar doesn't move with the music |
| **Automation (Brave)** | To use YouTube Music's own volume, shuffle, repeat and sharp covers | The volume bar controls the Mac's volume, covers are smaller, and YouTube Music has no shuffle or repeat buttons |

You can see and change these in Widgety's Settings, under **Permissions**.

### YouTube Music controls

This works with YouTube Music in the [Brave](https://brave.com) browser, as a tab or an installed app.

1. In Brave's menu bar, turn on **View → Developer → Allow JavaScript from Apple Events**.
2. Play a song in YouTube Music.
3. In Widgety's Settings, under **Player**, turn on **Control YouTube Music** and click **Allow** when macOS asks.

> [!WARNING]
> The Brave setting isn't only for Widgety. Any app you allow to control Brave can then run code in your open pages. Turn it off if you stop using this.

## Privacy

Widgety has no account, no analytics and no server of its own. It goes online for three things:

- **Weather:** your location, rounded to about 10 km, goes to [Open-Meteo](https://open-meteo.com/).
- **City name:** your location goes to Apple's Maps service.
- **Sharper album covers:** with **Control YouTube Music** on, Widgety downloads the cover from the address your open YouTube Music page uses. Other players show the cover they provide.

Anyone who can see your locked Mac can see what's playing, and can use the music and volume controls.

## Good to know

- **It uses private parts of macOS.** Apple has no public way to draw on the lock screen, read what's playing, or check the audio permission, so a macOS update could break Widgety. It also can't be on the App Store.
- **The display stays on while music plays on the lock screen.** It sleeps as usual once you pause.
- **YouTube Music's page can change.** If it does, its volume, shuffle, repeat or sharp covers may stop working until Widgety is updated.

## Credits

- [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) by Jonas van den Berg and contributors reads and controls what's playing (BSD 3-Clause, included in `Vendor`).
- [SkyLightWindow](https://github.com/Lakr233/SkyLightWindow) showed how to place windows on the lock screen (MIT).
- Weather data by [Open-Meteo.com](https://open-meteo.com/) (CC BY 4.0).

## Licence

[MIT](LICENSE). The code in `Vendor` keeps its own licence.
