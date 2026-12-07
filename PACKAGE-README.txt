larp, GIMZZY build, for GTA VI, Xbox Series files.

1. configure.cmd     once: asks for the game's folder (the one with game_scarlett_master.exe).
                     Then asks where the shader cache goes. Run it again to change either.
2. play.cmd          starts the game: asks for Series X or Series S and the resolution.
                     The first time it also asks which drive or
                     folder the shader cache goes to, and about an NVIDIA driver setting.
                     Keep the intro video with -Intro: play.cmd -Intro
   change-cache.cmd  asks again where the shader cache goes. Close the game first.
   play-5060.cmd     for a laptop with an RTX 5060 8 GB (or another 8 GB card beside an integrated
                     GPU): runs larp.exe on the NVIDIA GPU, offers the NVIDIA driver setting until it
                     is set, and starts a Series S with a 2200 MB stream budget unless options.ini
                     sets one.
   precompile-5060.cmd  run once before play-5060.cmd (after an update or a new cache): makes
                     every shader pipeline earlier runs used, with the game held at its menu, saves
                     the cache and closes by itself. Play then has no compiling in the world.
                     The first run ever has no list yet: play once, then precompile.

options.ini          the frame-rate cap, the game's budget for streamed textures (lower it for a
                     card whose memory fills), audio, mouse and keyboard, and whether to wait for
                     shader compiling; read at each launch, the file explains each line.

In the game: F9 shows the performance panel (frame rate and time, memory); F10 the settings menu:
the upscaler (DLSS or FSR) with its mode and sharpening, frame generation (by DLSS, FSR or Streamline), fullscreen and
Reflex, kept for the next launch. F2 frees the mouse pointer. Controller or keyboard and mouse play follows what you
last used; F6 switches it by hand.

Plays with a controller or mouse and keyboard (keys in KEYBOARD.txt, Caps Lock for driving).

What runs write: the shader cache where you chose (made during the first runs, so the first
loads are slow); saves, settings and logs in %APPDATA%\TheUnrealZaka\VIctoryUnified-DLSS (moved
there from %APPDATA%\GimzzyLarp once). To hand on a problem:
%APPDATA%\TheUnrealZaka\VIctoryUnified-DLSS\logs\play.log. bin\ is the program.

To update: unpack the new package into a new folder and move game-dir.txt (and cache\, if you kept
it in the game folder) over; saves stay in %APPDATA%; options.ini comes with the package, so set
your values again.

Needs Windows 10/11 x64 and an NVIDIA card with a current driver.
