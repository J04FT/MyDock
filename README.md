# MyDock

**Version 1.0**

☕ **Enjoying MyDock? It's free, and you can [support it on Ko-fi](https://ko-fi.com/j04ft).**

💬 **Questions, ideas or want to show your setup? [Join the MyDock Discord](https://discord.gg/DHzJ6eA7z5).**

A dock for your Mac that looks and feels like the Apple Dock, but does a lot more.
It starts with your own Apple Dock's apps, size and magnification, so it feels at home straight away.

MyDock is free and small, and it barely touches your battery. It only does work when you use it, and moving parts like the animated background are drawn by your Mac's graphics chip.

Every extra has its own switch in **Settings > Features**, so you only get what you want.

## What it can do

**Feels like the real Dock**
- The "Apple Dock" look is matched to the real macOS Tahoe Dock: the same glass, rounded corners and spacing.
- Magnification, bouncing apps, app names when you point at icons, and the little dots under open apps.
- Red badges on apps (like unread messages), read from macOS.
- Recent apps in their own section near the Bin.
- Put the dock at the bottom, left or right of the screen, on any screen, or have it follow your mouse.
- Keeps the Apple Dock from popping up in full-screen apps and games.

**Make it yours**
- Liquid Glass (the standard look): Apple's clear Liquid Glass, the same glass as MyNotch. Make it **Clear**, **Tinted** (pick a colour, your wallpaper's colour or your own) or **Frosted**, and set how bright its edge shines. "Lively glass" draws it at full strength.
- 12 more looks: Apple Dock, Clear Liquid Glass, Frosted Glass, Neon, Gradient, Outline and more.
- Sliders for glass (clear to solid), corner roundness, icon spacing and size.
- Size & Magnification plays a moving preview of your own apps growing under the pointer, so you can see each change as you make it.
- Colour tint: a wash of colour from your wallpaper, or one you pick.
- Animated background: a gentle shimmer, flowing colours or a drifting glow behind the icons.
- App icon styles: make every icon in the dock **Mono**, **Tinted** (in a colour you pick), **Clear** or **Dim**, made from each app's own icon. Right-click an app > MyDock > Keep Normal Icon to leave it alone.
- Icon packs: swap any app's icon for your own picture, one at a time or a whole folder at once. Only MyDock changes; the real apps don't.
- Running-app marks: dots, lines or glows, in any colour.
- Opening, hiding and popup animations, including Jelly, Spin and Glow.
- Sounds: a little sound when apps open or quit, or when you drop something on the dock.
- Presets: one click to switch between ready-made looks, or save your own whole dock.
- Dividers: add your own lines to split the dock into groups.

**Keep things in the dock**
- Drag an app onto the dock to keep it there. Drag it up and out to remove it.
- Drag icons along the dock to put them in any order.
- A different dock for each desktop (Space), if you like.
- Your changes only affect MyDock. The Apple Dock is left as it was.

**Folders and App Collections**
- Click a folder to open it as a Grid, Fan or List (right-click > Display as).
- App Collections put a group of apps in one spot. Click one and its apps pop up in a bubble, with **Open All** to start them all at once.
- Smart collections fill themselves with every app of one kind (Games, Design, Developer Tools and more), even ones you install later.
- Pick each collection's icon and colour, choose apps from a searchable list, and set how it opens.

**Clicks & gestures**
- Click to hide: click the app you're using to tuck it away.
- Scroll on icons: scroll up on an open app to see all its windows, or down to hide it.
- Fade hidden apps: apps hidden with Cmd-H look see-through.
- Middle-click to quit: click an app with the scroll wheel to quit it.
- Keyboard control: press Control-Option-D, then use the arrows and Return.

**Handy extras**
- Window previews: point at an open app to see its windows. Click one to jump to it, or close, minimise or full-screen it.
- Drop Box: hold a file over Finder in the dock and a little shelf pops up. Park files there and drag them out later.
- Widgets: Now Playing (Spotify or Music), Timer and Stopwatch, Up Next (your calendar), Weather, System stats, Clock, Battery, Today, Quick Actions and Clipboard. Each one has its own design (Classic, Line art, Bold, Minimal, Ring, Glass or Poster), and its popup can be customised and resized.
- Rich popups: Now Playing shows the album art, a song scrubber you can click, and big play buttons. Up Next lists your events by Today, Tomorrow and date. Weather shows "feels like", the next few hours, air quality, humidity and the days ahead.
- Popup styles: each widget's popup can match the widget's design, or be Styled (solid dark), Glass, Line art, Bold, Poster or Minimal. You can also use one style for them all.
- Widget clicks: choose what clicking each widget does, like Play/Pause or Next song for music, Start/Pause for the timer, opening its app, or nothing. Right-click > Open always opens the popup.
- Live icons: the Clock app shows the real time, and Downloads shows a progress bar.
- Drag highlight: drag a file over the dock and the apps that can open it light up.
- Island popups: a black pill at the top of the screen for music, timers and charging (off to start with).
- Back up your whole setup to one file and restore it, on this Mac or another one.

## What you need

- A Mac with macOS 14 (Sonoma) or newer. Apple silicon and Intel both work.
- To build it yourself: Apple's free Command Line Tools (the build script offers to install them).

## How to install

There are two ways: build it yourself (recommended), or use a ready-made zip if someone shares one with you.

### Build it yourself

1. Download this project (the green **Code** button > **Download ZIP**, or `git clone`) and put the folder anywhere you like, for example in Documents.
2. Open Terminal, go to the folder and run the build script. For example, if you put it in Documents:
   ```
   cd ~/Documents/MyDock
   bash build.sh
   ```
   If the Command Line Tools aren't installed yet, a box will pop up. Click Install, wait, then run `bash build.sh` again.
3. MyDock opens, and a copy goes in your main Applications folder. Next time, just open it from Spotlight (type MyDock).

The first time you build, macOS may ask for your login password to trust MyDock's own signing certificate.
The build script makes this certificate on your Mac; it has no personal details in it and never leaves your Mac.
It means the permissions you give MyDock stay switched on after updates.
If the certificate can't be made, MyDock is still signed the simple way and works fine,
but macOS may ask for permissions again after an update.

### Installing the prebuilt app (dmg or zip)

Download `MyDock-1.0.dmg` (or the zip) from **Releases** on this page. Anyone with the code can make both by running `bash release.sh` (they end up in `build/release/`).

1. Open the dmg (or unzip the zip) and drag **MyDock** into your Applications folder.
2. Open it. MyDock isn't from the App Store or signed with a paid Apple developer account,
   so macOS will block it the first time. Go to **System Settings > Privacy & Security**,
   scroll down, and click **Open Anyway** next to MyDock. You only need to do this once.

With the dmg or zip, Settings > General > Updates has a button that opens Releases, where you download the newer version.

### Updating

You only need Terminal once. After that, when there's new code in the folder (for example after a `git pull`),
click the MyDock menu bar icon > **Check for Updates…**, or go to **Settings > General > Updates**.
MyDock builds the new version, then closes and opens again by itself.

## Getting started

- Click the dock icon in your menu bar and turn on **Use MyDock**. The Apple Dock hides and MyDock takes over.
- Open **Settings** (menu bar icon > Settings…, or Cmd + ,). General has quick switches, and Features lets you turn each extra on or off.
- Quitting MyDock always brings the Apple Dock back.

## Permissions macOS will ask for

MyDock only asks when it needs something, and everything stays on your Mac.

- **Accessibility**: to hide the Apple Dock, bring windows to the front, and read app badges.
- **Automation** (Finder, Music, Spotify, System Events): to empty the Bin, control music and use Quick Actions.
- **Screen Recording**: only for the pictures in window previews. Without it you'll see app icons instead.
- **Calendars**: only for the Up Next widget.
- **Files and folders**: the first time you open Downloads, Documents or Desktop from the dock, or use the update button.

## If something goes wrong

- The Apple Dock is missing: press **Cmd + Option + D**, or quit MyDock.
- Something looks stuck: quit MyDock from the menu bar icon and open it again.
- An update didn't work: the details are in `~/Library/Logs/MyDock-update.log`.
- Still stuck: open an issue on GitHub and say what you did and what happened. A screenshot helps a lot.

## Privacy

MyDock has no accounts, no tracking and no analytics. Your settings stay on your Mac.
It only goes online for two widgets, and only if you turn them on:
the Weather widget sends the town you type to [Open-Meteo](https://open-meteo.com) (a free weather service), then asks it for that town's weather and air quality,
and Now Playing downloads the album cover Spotify gives it for the song that's playing.

## Made by

MyDock is made by [J04FT](https://github.com/J04FT). If you like it, you can [support it on Ko-fi](https://ko-fi.com/j04ft).

## Licence

MIT. You can use, change and share MyDock, as long as you keep the copyright notice. See [LICENSE](LICENSE).
