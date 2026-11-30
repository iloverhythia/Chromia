# Notes for the next production release

Add one line per change, starting with "- " (players read these in the
update log). Publishing to production turns them into the new version's notes
in scripts/Savia.gd and empties this list.
- Leaderboards: spinlock (Spin with the grid following your cursor, the Spin-lock camera preset or any negative HUD Parallax with Spin) has its own choice, under Spin on the website and in the game's leaderboard menu, and its own badge. Spin no longer counts these passes. Passes from before this update stay under Spin
- /share settings (and the Content Browser's settings profiles) now bring your colorset, note mesh and cursor along when they're your own: adding someone's shared settings puts in their colorset and mesh, and their cursor goes on when you pick their profile in Presets
- VR (Meta Quest): the menu does much less work every frame. The settings boxes and mod buttons rest while their page isn't open (about 90 of them were checking themselves every frame), and the map list stops resizing its buttons once they're in place. For a steadier frame rate in the headset's menu
- Settings > Transfer > "Transfer maps only": send your maps to another device on the same Wi-Fi with a code, without your settings. Only the maps the other device doesn't have yet are sent, the transfer runs in the background so neither game lags, and the maps show up in the map list as they arrive (no restart)
- Replays: the bar you scrub with has a red mark at each miss, like the website's replay viewer, so you can jump straight to them
- Backgrounds: Contours, Lilac Orbit, Aurora and Pulse Floor are replaced by four new ones, each with colours of its own: Deep Sea (light shafts, bubbles and rippling light on the sea floor), Molten Core (a plain of glowing lava cracks under a smoky red sky, embers rising), Nebula (glowing clouds of magenta, blue and teal gas, twinkling stars and a ringed planet) and Crystal Cave (floating crystals shimmering in aqua, violet and rose, with sparkles). If you had one of the old ones picked, you get one of the new ones instead
- The game's log no longer makes the game wait for the graphics card each time a line is written (only every few seconds, and never from background work like star ratings): when the menu was already slow, each line written about it made it slower still
- You can now drop a Sound Space / Roblox text map (.txt, "audio id,x|y|ms,...") on the game with its song and it becomes a map you can play. The song is found by its name: the same name as the .txt or the audio id (like 1234567.mp3), dropped with it or in the same folder; one map dropped with one song always go together, and if no song is found the game asks you to pick it. Works from Import Content and the Import Map button too.
- Level XP: maps with fewer than 20 notes no longer give any XP.
- Level XP: the empty parts of a map that you can skip no longer count towards XP, whether you skip them or wait them out.
- Level XP is boosted by the song speed (x speed squared, like ranked XP: 1.5x speed gives 2.25x) and by mods that make a map harder: Harder Rock +25%, Hard Rock +12%, Hard Mode +15%, Sudden Death +12%, No Regen +6%, Ghost +18% (Half Ghost +8%), Nearsighted +12%, True Flashlight +22% (Flashlight +12%), Chaos +12%, Earthquake +6%, 360 +6%. The XP popup shows the boost.
- Prestige now goes up to 100,000 (your level only stops having a top at prestige 100,000 now). Every 10,000 prestiges add a gem to a halo round your badge.
- New cards and frames: Prestige 50,000 "Eclipse" (a black sun in a flickering gold corona) and Prestige 100,000 "Chromia" (the logo's colours, little notes circling and the Chromia note on top), each with its own moving card effect.
- Map list: Filters > Show > embossed stays on after you play a map (it turned itself off when you came back to the list)
- Playtesting from SSQE (its Playtest button opening Chromia) no longer crashes the game after you pass the map. Playtests aren't sent to the server any more either (they showed up on your profile as unranked passes of a map called __smm)
- Map editor: no more tiny pops in the song. The editor's volume goes up to twice full volume, which made loud songs clip; the song and hit sounds now go through a limiter (as loud, without clipping). Coming back from a playtest at another speed with Retain Pitch on also no longer leaves the song pitch-shifted in the editor
- Content Browser > Maps: a Daily maps button lists every Map of the Day so far in order (newest or oldest first), each with its number and day, ready to download
- Save video: the video ends 2 seconds after the map's last note instead of running on through the rest of the song (and sometimes never stopping until you held give up)
- Menu Customizer: with button roundness at 0, the Favorite button (and other buttons while held down or switched on) is square too instead of staying round.
- Settings on a computer: pin a setting by resting the mouse on it and pressing P (press P again to unpin) instead of a Pin button popping up next to every setting. The key can be changed or turned off in Settings > Keybinds (pin_setting). VR and phones keep the Pin button.
- VR: the game's log now notes what each click on the menu screen landed on, to track down buttons that can't be clicked in the headset.
- Menu Customizer: "Contour lines" is now called "Waves" and is the menu background for everyone again (pick "Off" in Menu Customizer > Background for the 3D background). The other pattern called Waves is now "Ripples".
- Menu Customizer: new "Void" background: the plain black the menu had at the start of the game.
- Settings > Replays & Misc > Experimental: the "Wave Menu" switch is gone (the Menu Customizer's background picks it now). "Wave Menu: use colorset colors" is now "Menu background: use colorset colors".
- Menu Customizer: a new "Settings menu" part with the Settings page's own colours: background, group boxes, their borders, group titles, text, switches / sliders / the page you're on, number and text boxes, and the pages list. Without them it follows your other colours as before.
- Menu Customizer: scroll bar colour, and the colour of tips (the text that shows when you rest on something) and their text.
- Mesh Builder: the sliders' fill and dot follow your Menu Customizer button colours.
- Map list: after folding away the Difficulties column (and starting the game that way), the Filters page shows all its filters and sorts again instead of only some of them (and no longer shows the old "stars" / "most played" boxes under Order).
- VR: the Hands window opens without the long freeze the first time: the hand pictures are made one after another once it shows, instead of all at once.
- VR: the Spectate window (everyone online) is lighter to draw: its text no longer gets the menu background's black outline (each outlined line was drawn twice), and opening it no longer puts you in the chat box with the keyboard popping up over the window. Tap the chat box to type.
- Rankers: the Rank Map button now shows on a map's screen straight away (sometimes it only appeared after opening Settings and going back)
- Video links, Game view: a 9:16 video of a VR play is drawn closer, with the grid and panels filling the picture (it was tiny and could sit off to a side)
- Map leaderboards: very old passes no longer show something like "[50, es]" as their time
- Rhythia Nightly not opening because of some of your maps: Chromia now repairs those map files by itself when it starts (their notes, song and cover aren't touched). Start Chromia once, then Nightly
- Rhythia Nightly's folder (SoundSpacePlus) is cleaned up by itself, once: everything that only Chromia uses is moved out of it (kept in Chromia's folder, chromia/old_folder), including Chromia's saved map list, which Nightly mistook for its own. Your maps, replays, bests and settings stay where Nightly has them, and Chromia doesn't put its own files there any more
- Settings profiles made in Rhythia Nightly are back where Nightly finds them (directly in SoundSpacePlus): Chromia had moved them into a folder Nightly doesn't look in
