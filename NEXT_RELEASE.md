# Notes for the next production release

Add one line per change, starting with "- " (players read these in the
update log). Publishing to production turns them into the new version's notes
in scripts/Savia.gd and empties this list.
- VR: the Spectate window (the player list) and the Map Browser are much lighter. Each card is now one picture that is only made again when something on it changes, instead of fifteen to twenty separate things drawn every time the menu is drawn.
- Quest: the picture frames round profile pictures in lists hold still. Working one out again took most of a frame on a headset, and with the Spectate window open one was worked out in every frame: that was most of why the player list lagged.
- VR: scrolling the Spectate list no longer stops for a moment each time a new row of cards or a new kind of picture frame comes into sight.
- Computers: small stutters while playing, after you had watched or followed someone or started a map with the Spectate window open. The game went on receiving the whole list of who is online, about once a second for the rest of the session, and read it in the middle of the song (the more people online, the bigger the stutter). The list now stops when you play a map by yourself.
- VSync on: no small stutter every ten seconds in a map (the game asked Windows for the screen's refresh rate during the song).
- The check of your map files for older clients, and the anti-cheat's look at running programs, wait while a map is played instead of running into the start of it.
- Linux: the menu's frame limit no longer asks the system about the window on every frame (about 3 ms of each one).
- Each song's line in the game's log now also counts small stutters (frames of 4 ms or more that stand out from the usual one) and says, for the worst of them, whether the game's own scripts, a message from the server or something outside the game took the time. A lag report sent with Settings > Crash Reports > Send this session's log now says where small stutters come from.
- Rhythia skin HUD: Settings > UI is followed again. With Simple HUD on there is only Pauses and Misses beside the grid, as the settings' preview shows (the skin's ring, grade, accuracy, score, notes and the combo in the grid all still showed). Show Letter Grade and Display True Combo turned off take those away too, and SP has its own place under the first number instead of sitting on top of the score.
