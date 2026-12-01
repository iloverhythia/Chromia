# Notes for the next production release

Add one line per change, starting with "- " (players read these in the
update log). Publishing to production turns them into the new version's notes
in scripts/Savia.gd and empties this list.
- iPhone / iPad: new Force 120 Hz setting (under 120 Hz). If your device keeps settling on 80 Hz, turn it on: every 120 Hz way of showing the picture is tried again and the first that looks right is kept, however busy the menu was. You are asked once whether the picture looks right. It never uses the plain 120 that an iPhone shows as a delayed 60.
- iPhone / iPad: putting the game away or closing it while it was trying a refresh rate no longer counts against that rate. That could end a 120 Hz that worked and leave the device on 80; those old marks are cleared, so a device that used to hold 120 gets it back.
- Website profile's Activity: each pass counts for the day it was where you are, midnight to midnight, whoever looks at it
- Rhythia skin HUD with "attach HP / timer to grid" on: the health bar and its mod icons are under the grid again (they sat up and to the left, inside it), and the song's name, time and progress bar are back above it (they were off the top of the screen).
