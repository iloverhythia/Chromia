# Notes for the next production release

Add one line per change, starting with "- " (players read these in the
update log). Publishing to production turns them into the new version's notes
in scripts/Savia.gd and empties this list.
- VR: the Spectate window (the player list) and the Map Browser are much lighter. Each card is now one picture that is only made again when something on it changes, instead of fifteen to twenty separate things drawn every time the menu is drawn.
- Quest: the picture frames round profile pictures in lists hold still. Working one out again took most of a frame on a headset, and with the Spectate window open one was worked out in every frame: that was most of why the player list lagged.
- VR: scrolling the Spectate list no longer stops for a moment each time a new row of cards or a new kind of picture frame comes into sight.
