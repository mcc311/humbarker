"""Draws the covers: six nods to famous sleeves, each with our dog in it. Run: python3 tools/covers.py"""
import math
import random
from pathlib import Path

OUT = Path(__file__).parent.parent / "public/assets/covers"
CREAM, BROWN, PLUM = "#fff4e3", "#8a4b4f", "#3e1f3a"
EAR = "M330 92C250 92 212 180 226 262C236 306 278 306 300 262C326 220 356 186 358 130C360 104 350 92 330 92Z"


def torso(m):
    def p(a, b, c, d): return f"{a + (c - a) * m:.1f} {b + (d - b) * m:.1f}"
    return (f"M262 300C180 300 110 300 104 372C98 440 130 474 190 474L340 474C410 474 430 400 {p(424, 290, 424, 322)}L{p(524, 266, 524, 322)}"
            f"C{p(570, 262, 566, 322)} {p(600, 210, 576, 272)} {p(588, 168, 540, 256)}L466 216L584 152C620 128 598 76 556 86L464 110C440 76 400 62 352 62C220 62 190 220 262 300Z")


def dog(x, y, size, mouth=0, fur=CREAM, ear=BROWN, dark=PLUM, legs=((172, 138), (366, 372)), back=None, turn=0, patches="", extra="", name="d", floor=588):
    """The dog with its feet on (x, y). `legs` are (top, foot) pairs, and `back` has the two far legs."""
    def leg(top, foot, colour):
        foot = foot if isinstance(foot, tuple) else (foot, floor)
        return f'<path d="M{top} 446L{foot[0]} {foot[1]}" stroke="{colour}" stroke-width="50"/>'
    far = "".join(leg(*pair, f"color-mix(in srgb, {fur}, {dark} 26%)") for pair in back or ())
    lip = f'<path d="M484 212L580 176" stroke="{dark}" stroke-width="13"/>' if mouth < .35 else ""
    # An iPhone can leave a hairline in the body, so there is more fur under it, and the tail goes well in
    spots = f'<clipPath id="{name}"><path d="{torso(mouth)}"/></clipPath><g clip-path="url(#{name})" stroke="none">{patches}</g>' if patches else ""
    return (f'<g transform="translate({x} {y}) rotate({turn}) scale({size}) translate(-300 -612)" fill="none" stroke-linecap="round" stroke-linejoin="round">{far}'
            f'<path d="M190 390H330" stroke="{fur}" stroke-width="150"/><path d="M170 374L118 346C70 320 48 270 52 214" stroke="{fur}" stroke-width="36"/>{"".join(leg(*pair, fur) for pair in legs)}<path d="{torso(mouth)}" fill="{fur}" stroke="{fur}" stroke-width="10"/>{spots}{extra}'
            f'<path d="{EAR}" fill="{ear}"/>{lip}<ellipse cx="585" cy="96" rx="37" ry="32" fill="{dark}"/><circle cx="438" cy="174" r="21" fill="{dark}"/><path d="M410 120L452 136" stroke="{dark}" stroke-width="17"/></g>')


def save(name, body, sky):
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / f"{name}.svg").write_text(f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 600 600"><path fill="{sky}" d="M0 0h600v600H0z"/>{body}</svg>\n')


# A zebra crossing, four abreast
trees = "".join(f'<circle cx="{x}" cy="{y}" r="{r}" fill="{c}"/>' for x, y, r, c in [
    (20, 130, 130, "#3f7d54"), (130, 190, 80, "#4f9163"), (200, 236, 46, "#3f7d54"), (590, 110, 140, "#3f7d54"), (474, 190, 84, "#4f9163"), (398, 240, 44, "#3f7d54")])
stripes = "".join(f'<path d="M{300 + (a - 300) * .80:.0f} 420L{300 + (a + 50 - 300) * .80:.0f} 420L{300 + (a + 50 - 300) * 1.16:.0f} 540L{300 + (a - 300) * 1.16:.0f} 540Z"/>' for a in range(-110, 720, 92))
car = '<g transform="translate(66 292)"><path d="M0 46q0-22 22-24 12-24 40-24 30 0 42 26 16 2 16 22v14H0z" fill="#fffaf0"/><path d="M30 22q8-14 26-14v14zM64 8q20 0 28 14H64z" fill="#7fa6b8"/><circle cx="26" cy="60" r="12" fill="#3b3540"/><circle cx="94" cy="60" r="12" fill="#3b3540"/></g>'
steps = [((172, 96), (366, 410)), ((172, 214), (366, 300)), ((172, 96), (366, 410)), ((172, 214), (366, 300))]
others = [((172, 226), (366, 290)), ((172, 110), (366, 400)), ((172, 226), (366, 290)), ((172, 110), (366, 400))]
coats = [("#7d93ad", "#4d5f78"), ("#d9a066", "#8f5a33"), ("#4b4350", "#2a2430"), (CREAM, BROWN)]
pack = "".join(dog(84 + 142 * i, 512, .225, fur=f, ear=e, legs=steps[i], back=others[i], dark="#17121a" if i == 2 else PLUM, name=f"w{i}") for i, (f, e) in enumerate(coats))
pack = pack.replace('<circle cx="438" cy="174" r="21" fill="#17121a"/>', '<circle cx="438" cy="174" r="21" fill="#fff4e3"/>')
save("crossing", f'{trees}<path d="M-10 312Q300 286 610 312V610H-10z" fill="#cfc3b2"/><path d="M264 298h72L700 600H-100z" fill="#78808c"/><g fill="#fffaf0">{stripes}</g>{car}{pack}', "#a9d8ea")

# Light goes in under the tail and comes out of the mouth as a rainbow
rainbow = "".join(f'<path d="M366 284L610 {216 + i * 27}V{243 + i * 27}Z" fill="{c}"/>' for i, c in enumerate(["#ef5a5a", "#f79a4b", "#fbd65c", "#62bb78", "#4c9ed9", "#8f6bcb"]))
save("prism", f'{rainbow}<path d="M300 108L508 462H92Z" fill="#2a2536" stroke="#d6e6ee" stroke-width="9" stroke-linejoin="round"/><clipPath id="t"><path d="M300 108L508 462H92Z"/></clipPath><g clip-path="url(#t)">{rainbow}</g>'
     f'<path d="M-10 392L218 353" stroke="#fff" stroke-width="7"/>{dog(296, 450, .42, mouth=1, name="p")}', "#17141f")

# Under water, after a bone on a line
rays = "".join(f'<path d="M{x} -10L{x + w} -10L{x + w - 130} 610L{x - 220} 610Z" fill="#fff" opacity=".09"/>' for x, w in [(120, 60), (290, 90), (470, 50), (640, 110)])
bubbles = "".join(f'<circle cx="{x}" cy="{y}" r="{r}" fill="none" stroke="#e4f8ff" stroke-width="5" opacity=".85"/>' for x, y, r in [(352, 168, 13), (378, 122, 9), (340, 92, 17), (92, 330, 9), (70, 292, 13)])
bone = '<g transform="translate(494 262) rotate(-24)" fill="#fffaf0"><rect x="-44" y="-12" width="88" height="24"/><circle cx="-46" cy="-14" r="18"/><circle cx="-46" cy="14" r="18"/><circle cx="46" cy="-14" r="18"/><circle cx="46" cy="14" r="18"/></g>'
save("pool", f'<path d="M0 260Q300 330 600 250V600H0z" fill="#1f86b8"/><path d="M0 440Q280 380 600 460V600H0z" fill="#176d9f"/>{rays}<path d="M494 -10V240" stroke="#fffaf0" stroke-width="4"/>{bone}{bubbles}'
     f'{dog(262, 500, .58, mouth=.45, turn=-9, legs=((172, (70, 560)), (366, (470, 540))), back=((196, (190, 590)), (350, (372, 592))), name="s")}', "#35a6d1")

# Two helmets in one, over a dog
half = 'M300 96C172 96 128 190 128 300C128 372 150 410 176 430H300Z'
save("helmet", f'<path d="M152 196C86 190 62 300 82 384C92 430 138 430 152 384Z" fill="{BROWN}"/><path d="M448 196C514 190 538 300 518 384C508 430 462 430 448 384Z" fill="{BROWN}"/>'
     f'<path d="M176 380H424C430 480 380 530 300 530S170 480 176 380Z" fill="{CREAM}"/><path d="{half}" fill="#cfd6de"/><path d="M200 118C150 150 128 214 128 300C128 372 150 410 176 430H196C168 350 168 200 232 108Z" fill="#aab4c0"/>'
     f'<g transform="matrix(-1 0 0 1 600 0)"><path d="{half}" fill="#f2b64a"/><path d="M200 118C150 150 128 214 128 300C128 372 150 410 176 430H196C168 350 168 200 232 108Z" fill="#d18f2e"/></g>'
     f'<path d="M300 226H164Q150 226 150 240V318Q150 332 164 332H300Z" fill="#1d1a26"/><path d="M300 200H398Q452 204 452 268Q452 344 384 352H300Z" fill="#1d1a26"/>'
     f'<path d="M178 262h96M178 282h66" stroke="#ef5a5a" stroke-width="9" stroke-linecap="round"/><path d="M406 252L344 284Q350 314 376 312Q406 306 406 252Z" fill="#fbd65c"/>'
     f'<path d="M300 96V430" stroke="#17141f" stroke-width="5"/><ellipse cx="300" cy="436" rx="38" ry="29" fill="{PLUM}"/><path d="M300 462V484M262 480q19 22 38 4 19 18 38-4" fill="none" stroke="{PLUM}" stroke-width="9" stroke-linecap="round" stroke-linejoin="round"/>', "#17141f")

# A bolt across the face
save("bolt", f'<path d="M110 600Q130 486 300 486T490 600Z" fill="#f3d9c8"/><path d="M168 190C96 176 66 292 84 392C94 444 146 444 164 392Z" fill="{BROWN}"/><path d="M432 190C504 176 534 292 516 392C506 444 454 444 436 392Z" fill="{BROWN}"/>'
     f'<path d="M300 104C186 104 148 190 150 284C152 392 196 498 300 498S448 392 450 284C452 190 414 104 300 104Z" fill="#fff4e3"/>'
     f'<path d="M178 176Q160 92 226 96 232 44 292 66 338 24 366 74 436 62 424 176 392 128 352 140 312 118 282 142 222 128 178 176Z" fill="#d9542b"/>'
     f'<path d="M232 132L168 268L220 262L176 412L302 232L246 240L318 128Z" fill="#2f6fc4" stroke="#2f6fc4" stroke-width="16" stroke-linejoin="round"/><path d="M240 138L184 256L236 250L204 364L286 242L230 250L304 136Z" fill="#e8463c"/>'
     f'<path d="M196 298q22 20 46 0M358 298q22 20 46 0M184 246L244 272M416 246L356 272" fill="none" stroke="{PLUM}" stroke-width="11" stroke-linecap="round"/><ellipse cx="300" cy="364" rx="40" ry="31" fill="{PLUM}"/><path d="M300 392V418M256 414q22 24 44 4 22 20 44-4" fill="none" stroke="{PLUM}" stroke-width="10" stroke-linecap="round" stroke-linejoin="round"/>', "#f7efe9")

# Nothing but white lines: calm outside the dog, loud inside it
NIGHT, dice = "#111014", random.Random(5)


def line(y, wild, step):
    jag, points = 0, []
    for x in range(84, 517, step):
        jag = jag * .35 + dice.uniform(-1, 1) * .65
        points.append(f"{x} {y + jag * wild:.1f}")
    return f'<path d="M{"L".join(points)}"/>'


def shape(fur, rest): return dog(288, 478, .66, mouth=1, fur=fur, ear=rest, dark=rest, name="r")


calm, loud = "".join(line(96 + n * 12, .8, 12) for n in range(35)), "".join(line(70 + n * 9.6, 6.5, 6) for n in range(46))
save("ridge", f'<mask id="m" maskUnits="userSpaceOnUse" x="0" y="0" width="600" height="600">{shape("#fff", "#000")}</mask><g fill="none" stroke="#fff" stroke-linejoin="round"><g stroke-width="1.8" opacity=".6">{calm}</g></g>'
     f'{shape(NIGHT, NIGHT)}<g mask="url(#m)" fill="none" stroke="#fff" stroke-width="4.4" stroke-linejoin="round">{loud}</g>', NIGHT)
