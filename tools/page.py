"""Turns the VCS Emulator's page into this game's: page.py EMULATOR_PAGE DOCS. Stops if the emulator's page has changed shape."""
import hashlib, pathlib, re, sys

page, docs = pathlib.Path(sys.argv[1]).read_text(), pathlib.Path(sys.argv[2])


def swap(old, new, count=1):
    global page
    assert page.count(old) == count, f"the emulator's page has changed: {old[:60]!r}"
    page = page.replace(old, new)


def between(start, end, new):
    global page
    assert page.count(start) == 1 and end in page.split(start)[1], f"the emulator's page has changed: {start!r}"
    head, tail = page.split(start)
    page = head + new + tail.split(end, 1)[1]


swap("<title>VCS Emulator</title>", "<title>Load the Truck for the VCS</title>")
swap("<h1>VCS Emulator</h1>", "<h1>Load the Truck for the VCS</h1>")
# Only the controls the game uses. The rest stay in the page, hidden, because its script looks for them.
between('<div class="row">\n  <label class="file">', '<details>', '''<div class="row">
  <button id="reset">Reset</button>
  <button id="mute" aria-pressed="false">Mute</button>
  <button id="pause" aria-pressed="false">Pause</button>
  <button id="full">Full screen</button>
  <a href="load-the-truck.a26" download>Download the cartridge</a>
</div>
<div hidden>
  <input type="file" id="file"><button id="select"></button><button id="bw"></button><button id="left"></button><button id="right"></button>
  <select id="controller"><option value="0"></option></select><select id="region"><option value="-1"></option></select>
  <select id="mapper"></select><button id="blend" aria-pressed="false"></button><button id="power"></button>
</div>
<details open>''')
between("<summary>Keys and files</summary>", "</details>", '''<summary>How to play</summary>
  <p>Put every box in the truck. Fill it. Close the doors.</p>
  <table>
    <tr><th>Walk and turn</th><td>Up and Down, Left and Right. A gamepad or a touch screen works too; the red button is Space.</td></tr>
    <tr><th>Take or put down a box</th><td>Tap Space. The white arrow shows which box, or where it goes.</td></tr>
    <tr><th>Sidestep</th><td>Hold Space and press Left or Right.</td></tr>
    <tr><th>Close the doors</th><td>When the bar turns white, stand outside the truck, face it and tap Space.</td></tr>
    <tr><th>Other keys</th><td>2 Reset, P pause, M mute, F full screen</td></tr>
  </table>
</details>''')
between("<footer>", "</footer>", '''<footer>
  A game by TheGrumpyGameDev for the Atari 2600 Video Computer System; not made or endorsed by Atari.
  The game and the emulator it runs in were built by Claude, an AI agent (Claude Code), at the author's direction.<br>
  <a href="https://playdeezgames.github.io/load-the-truck/">the original game</a> &middot;
  <a href="https://playdeezgames.github.io/vcs-emulator/">the emulator</a> &middot;
  <a href="https://github.com/playdeezgames/load-the-truck-vcs">source</a> &middot;
  <a href="https://thegrumpygamedev.itch.io/">itch.io</a> &middot;
  <a href="https://playdeezgames.github.io/oeuvre-of-splorr/">more games</a>
</footer>''')
between("function describe() {", "\n}\n", 'function describe() { say("Tap Space to start. On a touch screen, tap the red button."); }\n')

rom = docs / "load-the-truck.a26"
build = hashlib.sha1(b"".join((docs / f).read_bytes() for f in ("vcs.wasm", "odin.js", "load-the-truck.a26"))).hexdigest()[:10]
page, n = re.subn(r'(odin\.js|vcs\.wasm)\?v=\w+', rf"\1?v={build}", page)
assert n == 2, "the emulator's page has changed: its file links"
between("  vcs = mem.exports;\n", "\n  requestAnimationFrame", f'''  vcs = mem.exports;
  return fetch("load-the-truck.a26?v={build}");
}}).then((r) => {{
  if (!r.ok) throw new Error("cartridge: " + r.status);
  return r.arrayBuffer();
}}).then((b) => {{
  insert(new Uint8Array(b), "Load the Truck");
  requestAnimationFrame''')
swap('say("The emulator could not load.", true)', 'say("The game could not load. Try reloading the page.", true)')
(docs / "index.html").write_text(page)
