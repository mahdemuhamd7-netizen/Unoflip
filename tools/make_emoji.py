"""Original colour emoji for the chat (own artwork, no third-party set).
Writes assets/ui/emoji/e<N>.png (256 px) via rsvg-convert."""
import subprocess, os, sys
OUT = sys.argv[1] if len(sys.argv) > 1 else "assets/ui/emoji"
os.makedirs(OUT, exist_ok=True)

DEFS = '''<defs>
<radialGradient id="face" cx="40%" cy="32%" r="75%"><stop offset="0" stop-color="#ffe78a"/><stop offset=".55" stop-color="#ffc93c"/><stop offset="1" stop-color="#f39a1c"/></radialGradient>
<radialGradient id="angry" cx="40%" cy="30%" r="80%"><stop offset="0" stop-color="#ffb08a"/><stop offset=".5" stop-color="#ff6a3d"/><stop offset="1" stop-color="#d1301b"/></radialGradient>
<linearGradient id="tear" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#bfe9ff"/><stop offset="1" stop-color="#3aa8ff"/></linearGradient>
<linearGradient id="fire" x1="0" y1="1" x2="0" y2="0"><stop offset="0" stop-color="#ff3d1f"/><stop offset=".6" stop-color="#ff8a1f"/><stop offset="1" stop-color="#ffd23d"/></linearGradient>
<linearGradient id="heart" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#ff7a9a"/><stop offset="1" stop-color="#e01e4b"/></linearGradient>
<linearGradient id="glass" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#3a3f5c"/><stop offset="1" stop-color="#0b0d18"/></linearGradient>
</defs>'''

def face(fill="url(#face)"):
    return f'''<circle cx="128" cy="134" r="104" fill="#000" opacity=".18"/>
<circle cx="128" cy="126" r="104" fill="{fill}"/>
<ellipse cx="96" cy="66" rx="40" ry="20" fill="#fff" opacity=".35" transform="rotate(-20 96 66)"/>'''

EYES = '<ellipse cx="92" cy="104" rx="12" ry="18" fill="#4a2a10"/><ellipse cx="164" cy="104" rx="12" ry="18" fill="#4a2a10"/>'
HAPPY_EYES = '<path d="M72 108 q20 -26 40 0" fill="none" stroke="#4a2a10" stroke-width="11" stroke-linecap="round"/><path d="M144 108 q20 -26 40 0" fill="none" stroke="#4a2a10" stroke-width="11" stroke-linecap="round"/>'
BIG_SMILE = '<path d="M68 140 Q128 230 188 140 Z" fill="#6b2412"/><path d="M80 142 L176 142 L172 156 L84 156 Z" fill="#fff"/><path d="M98 190 Q128 206 158 190 Q140 176 128 178 Q116 176 98 190Z" fill="#ff6d6d"/>'

E = []
# 0 grin
E.append(face() + EYES + BIG_SMILE)
# 1 laughing with tears
E.append(face() + HAPPY_EYES + BIG_SMILE +
 '<path d="M52 118 q-22 30 -6 48 q18 10 26 -12 z" fill="url(#tear)"/><path d="M204 118 q22 30 6 48 q-18 10 -26 -12 z" fill="url(#tear)"/>')
# 2 cool
E.append(face() + '<path d="M44 92 H212 V104 Q206 150 168 146 Q140 142 136 112 H120 Q116 142 88 146 Q50 150 44 104Z" fill="url(#glass)"/>'
 '<path d="M62 102 L92 102 L74 126Z" fill="#fff" opacity=".35"/><path d="M146 102 L176 102 L158 126Z" fill="#fff" opacity=".35"/>'
 '<path d="M90 172 Q132 200 170 164" fill="none" stroke="#6b2412" stroke-width="11" stroke-linecap="round"/>')
# 3 wow
E.append(face() + '<ellipse cx="92" cy="100" rx="14" ry="20" fill="#4a2a10"/><ellipse cx="164" cy="100" rx="14" ry="20" fill="#4a2a10"/>'
 '<path d="M72 70 q20 -14 38 -4" fill="none" stroke="#4a2a10" stroke-width="8" stroke-linecap="round"/><path d="M146 66 q18 -10 38 4" fill="none" stroke="#4a2a10" stroke-width="8" stroke-linecap="round"/>'
 '<ellipse cx="128" cy="172" rx="24" ry="30" fill="#6b2412"/>')
# 4 angry
E.append(face("url(#angry)") + '<path d="M66 82 L112 100" stroke="#4a1208" stroke-width="12" stroke-linecap="round"/><path d="M190 82 L144 100" stroke="#4a1208" stroke-width="12" stroke-linecap="round"/>'
 '<ellipse cx="94" cy="118" rx="11" ry="13" fill="#4a1208"/><ellipse cx="162" cy="118" rx="11" ry="13" fill="#4a1208"/>'
 '<path d="M86 186 Q128 150 170 186" fill="none" stroke="#4a1208" stroke-width="12" stroke-linecap="round"/>')
# 5 crying
E.append(face() + '<path d="M70 104 q22 14 42 0" fill="none" stroke="#4a2a10" stroke-width="10" stroke-linecap="round"/><path d="M144 104 q22 14 42 0" fill="none" stroke="#4a2a10" stroke-width="10" stroke-linecap="round"/>'
 '<path d="M74 110 Q66 170 80 226 L104 226 Q98 170 96 112Z" fill="url(#tear)"/><path d="M182 110 Q190 170 176 226 L152 226 Q158 170 160 112Z" fill="url(#tear)"/>'
 '<path d="M96 186 Q128 150 160 186 Q128 172 96 186Z" fill="#6b2412"/>')
# 6 tongue out wink
E.append(face() + '<ellipse cx="92" cy="104" rx="12" ry="18" fill="#4a2a10"/><path d="M144 106 q20 -18 40 0" fill="none" stroke="#4a2a10" stroke-width="11" stroke-linecap="round"/>'
 '<path d="M76 150 Q128 200 180 150" fill="none" stroke="#6b2412" stroke-width="11" stroke-linecap="round"/>'
 '<path d="M112 170 Q110 220 134 222 Q158 222 152 168Z" fill="#ff5f7e"/><path d="M132 176 V206" stroke="#d63a5b" stroke-width="5" stroke-linecap="round"/>')
# 7 heart eyes
HEART = lambda x, y, s: f'<path transform="translate({x} {y}) scale({s})" d="M0 -8 C-6 -26 -34 -24 -32 0 C-30 18 -8 28 0 38 C8 28 30 18 32 0 C34 -24 6 -26 0 -8Z" fill="url(#heart)"/>'
E.append(face() + HEART(92, 100, 1.1) + HEART(164, 100, 1.1) + BIG_SMILE)
# 8 thumbs up
E.append('<g transform="translate(0 6)"><path d="M58 120 H96 V226 H58Z" fill="#3a6df0"/><path d="M96 124 L126 64 Q134 40 150 46 Q166 54 160 86 L152 112 H202 Q222 114 218 136 Q230 148 218 162 Q228 178 212 190 Q218 208 198 214 L120 216 Q104 214 96 206Z" fill="url(#face)" stroke="#c97a10" stroke-width="5" stroke-linejoin="round"/>'
 '<path d="M160 140 H214 M162 166 H214 M164 190 H206" stroke="#c97a10" stroke-width="5" stroke-linecap="round"/></g>')
# 9 fire
E.append('<path d="M128 236 C64 236 44 186 56 146 C64 120 82 106 86 82 C104 100 108 118 106 132 C116 96 132 60 122 20 C170 46 206 96 206 156 C206 206 172 236 128 236Z" fill="url(#fire)"/>'
 '<path d="M128 232 C98 232 86 210 92 188 C98 168 116 160 118 140 C138 158 164 176 164 200 C164 222 148 232 128 232Z" fill="#ffe36b"/>')
# 10 party popper
E.append('<path d="M40 226 L98 98 L168 168 Z" fill="#ff9f1c"/><path d="M58 186 L118 178 M74 148 L138 150" stroke="#ff4f6d" stroke-width="12"/>'
 '<ellipse cx="133" cy="133" rx="50" ry="18" transform="rotate(45 133 133)" fill="#c46a00"/>'
 '<circle cx="168" cy="56" r="12" fill="#3ad1ff"/><circle cx="212" cy="96" r="10" fill="#ff4f6d"/><circle cx="130" cy="34" r="9" fill="#7a3cff"/>'
 '<rect x="190" y="40" width="22" height="10" rx="4" fill="#35d07f" transform="rotate(30 200 45)"/><rect x="200" y="140" width="24" height="10" rx="4" fill="#ffd23d" transform="rotate(-25 212 145)"/>'
 '<path d="M150 92 q20 -40 52 -30" fill="none" stroke="#ffd23d" stroke-width="7" stroke-linecap="round"/><path d="M164 120 q34 -10 50 14" fill="none" stroke="#3ad1ff" stroke-width="7" stroke-linecap="round"/>')
# 11 heart
E.append(HEART(128, 112, 3.0) + '<ellipse cx="86" cy="82" rx="18" ry="11" fill="#fff" opacity=".45" transform="rotate(-35 86 82)"/>')

for i, body in enumerate(E):
    svg = f'<svg xmlns="http://www.w3.org/2000/svg" width="256" height="256" viewBox="0 0 256 256">{DEFS}{body}</svg>'
    src = os.path.join(OUT, f"e{i}.svg.tmp")
    open(src, "w").write(svg)
    subprocess.run(["rsvg-convert", "-w", "256", "-h", "256", src, "-o", os.path.join(OUT, f"e{i}.png")], check=True)
    os.remove(src)
print("ok", len(E))
