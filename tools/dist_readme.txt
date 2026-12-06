JETBRAWL
========

A jetpack arena shooter for Windows. Nothing to install: double-click Jetbrawl.exe.

The first time, Windows may say "Windows protected your PC" because the game is not
signed. Click "More info", then "Run anyway".


PLAYING

  Play against bots   a round on your own, first to 15 kills
  Host a game         run a match that friends can join
  Join a game         type the code a host gives you

  W or Space  fly          A / D  move            S  crouch, or dive in the air
  Mouse  aim               Left button  shoot     Right button  grenade
  Middle button or V  melee                       Wheel or 1 2 3  switch weapon
  R  reload    Tab  scoreboard    Esc  menu and all controls    F11  window / full screen

A game controller works too: left stick moves (up flies), right stick aims, RT shoots,
LT throws a grenade, B melee, RB/LB switch weapon, X reload, Start opens the menu.


PLAYING TOGETHER

Everyone needs this same copy of the game, and an internet connection.

The host picks "Host a game", then "Open the lobby". After a moment the lobby shows a
game code such as K7M-2QX, with a Copy button. Send it to your friends, wherever they
are. Everyone else picks "Join a game", types the code in, and presses "I am ready".
When everyone is ready the host presses "Start game"; it counts down from 5 and the
round begins. Codes never contain 0, 1, I or O. Someone who joins after the round has
started goes straight in.

The first time you host, Windows asks whether to let the game through the firewall.
Allow it, or nobody can reach you.

How the code works: both games look up their own public address, swap those addresses
through a free public message service (ntfy.sh), and then connect straight to each
other. The addresses are scrambled with the game code on the way. Give a code only to
people you would let connect to your PC.

While joining, the game briefly runs Windows PowerShell to send a few special network
packets that open your own router toward the host. Some antivirus programs ask about
a game starting PowerShell; allow it, or joining across networks may not work.

The game first tries to link the two PCs directly. If that does not work within a few
seconds it goes through a relay on the internet instead, by itself; play is then a
little less immediate, and the Esc screen says "through the relay". The relay has a
daily allowance, so if joining through it fails late in a long day, try again tomorrow.

If a friend still cannot get in, both players can find a file called godot.log (press Windows+R and open  %APPDATA%\Godot\app_userdata\Jetbrawl\logs )
which lists what each try did.

A few internet connections (some phone hotspots and some providers) do not allow
direct links at all. The lobby tells the host when theirs is one of them and then
offers two manual ways in: asking the router (UPnP), or pasting the address of a
tunnel program such as playit.gg (a UDP tunnel to 127.0.0.1, port 27815).

With no internet, the lobby shows a "Same network" code that works on your own Wi-Fi.

To try it on one PC: start the game twice, host in one, and join "localhost" in the other.
