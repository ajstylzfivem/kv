INSTALL
1. Put the kv-loadscreen folder in your resources folder.
2. Add to server.cfg:   ensure kv-loadscreen
3. Remove or disable any other loading screen resource.

ADD YOUR FILES (all go in kv-loadscreen/html)
  music.mp3    your song. To change it, replace the file and keep the name.
  video.webm   background video
  logo.png     server logo (transparent PNG works best)

Convert an mp4 to webm (needs ffmpeg), removes the video's sound and shrinks it:
  ffmpeg -i clip.mp4 -t 40 -an -vf scale=1280:-2 -c:v libvpx-vp9 -b:v 1500k video.webm

After changing files, run in the server console:
  refresh
  ensure kv-loadscreen
Then reconnect. Every player downloads these files, so keep the video small.

NOTE: the screen waits for kv-multicharacter to close it. If you stop using that
resource, delete the loadscreen_manual_shutdown line in fxmanifest.lua.
