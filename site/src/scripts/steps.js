import { Dog } from "../shared/dog.js"

// A song starts, a click opens the player, and the search finds the next one. It also runs backwards.
(() => {
  const section = document.getElementById("steps"), $ = selector => section.querySelector(selector), all = selector => [...section.querySelectorAll(selector)]
  const drawDog = Dog.make($(".bar .mini"))
  if (Dog.still) { drawDog(Dog.loud); return }
  section.classList.add("live"); document.documentElement.classList.add("snap")
  const shell = $(".shell"), stage = $(".stage"), desk = $(".desk"), words = $(".words"), steps = all("li")
  const small = $(".bar .mini"), titles = all(".bar .title"), panel = $(".panel"), covers = all(".now .cover"), artists = all(".now .name"), fill = $(".fill"), line = $(".line")
  const moving = { ".cover": [[10, 8], [16, 372]], ".name": [[60, 11], [66, 375]], ".prev": [[193, 15], [227, 381]], ".play": [[226, 10], [259, 375]], ".next": [[266, 15], [299, 381]], ".line": [[26, 54], [18, 431]] }
  const pause = $(".pause"), play = $(".go"), more = $(".more"), head = $(".head"), tools = $(".tools"), recent = $(".recent"), found = $(".found"), typed = $(".typed"), hint = $(".hint"), caret = $(".caret"), first = $(".found .row"), key = $(".key"), cursor = $(".cursor"), ring = $(".click")

  // When things happen, on a scale of 0 to 10
  const begins = .9, opened = 3.5, skipped = 4.6, stopped = 5.5, resumed = 6.3, widened = 7.5, types = 8.2, finds = 8.5, chosen = 9.4
  const starts = [-1, 2.8, 6.95, 99], ends = [2.6, 6.8, 10]

  const clamp = x => Math.min(1, Math.max(0, x)), mix = (a, b, x) => a + (b - a) * x
  const ease = (t, a, b) => { const x = clamp((t - a) / (b - a)); return x * x * (3 - 2 * x) }
  const bump = (t, at) => clamp(1 - Math.abs(t - at) / .16)
  const pop = (t, a, b) => { const x = clamp((t - a) / (b - a)) - 1; return 1 + 2 * x * x * x + x * x }
  const show = (element, alpha) => { element.style.opacity = alpha; element.style.visibility = alpha > 0 ? "visible" : "hidden" }

  const WIDE = 380, TALL = 30 + 10 + 489, RIGHT = 276
  let sharp, W, H, tall, size, zoom, side, widths = [], CUT, end
  function measure() {
    W = stage.clientWidth; H = stage.clientHeight
    tall = W < 760 || W < H * .9; section.classList.toggle("tall", tall)
    const edge = tall ? 24 : Math.max(W * .06, (W - 1240) / 2)
    zoom = tall ? Math.min((H * .675 - 84) / TALL, (W - 32) / WIDE) : Math.min(H * .84 / TALL, W * .42 / WIDE)
    const middle = tall ? W / 2 : Math.min(W * .74, edge + 1240 * .76)
    side = middle + WIDE / 2 * zoom
    words.style.fontSize = "100px"
    const widest = Math.max(...steps.map(step => step.querySelector("h3").getBoundingClientRect().width)), room = tall ? W - 48 : middle - WIDE / 2 * zoom - edge - 40
    size = Math.min(tall ? H * .075 : H * .125, tall ? W * .15 : W * .064, 100 * room / widest)
    words.style.fontSize = size + "px"; words.style.left = edge + "px"
    words.style.transform = `translateY(${tall ? H * .325 / 2 - size * .62 : H * .5 - size * 1.86}px)`
    for (const part of desk.children) part.style.zoom = 1
    widths = titles.map(title => title.offsetWidth)
    CUT = Math.min(162, RIGHT - 44 - widths[0] - 24)   // the bar starts a little left of the dog and its first song
    typed.textContent = typed.dataset.text; end = 42 + typed.offsetWidth
    // Everything is laid out at its largest size and only ever made smaller: Safari blurs what a transform makes larger
    sharp = Math.max(1, zoom * WIDE / (WIDE - CUT))
    for (const part of desk.children) part.style.zoom = sharp
  }

  let barks = false
  function draw(t) {
    steps.forEach((step, index) => {
      const word = step.querySelector("h3"), next = starts[index + 1]
      const arrives = index ? ease(t, starts[index] - .12, starts[index] + .1) : 1
      const leaves = tall ? ease(t, next - .14, next - .02) : ease(t, next - .15, next + .1)
      show(word, arrives * (tall ? 1 - leaves : 1)); word.style.transform = `translateY(${(1 - arrives) * .3 - (tall ? leaves * .3 : 0)}em)`
      word.style.color = tall ? "" : `color-mix(in srgb, var(--ink), var(--pale) ${leaves * 100}%)`
    })

    // Close to the dog at first, then back for the player, and up for the search
    const back = ease(t, 2.65, 3.2), near = zoom * mix(WIDE / (WIDE - CUT), 1, back), up = ease(t, widened, widened + .45), top = tall ? H * .325 : (H - TALL * zoom) / 2, room = tall ? top + TALL * zoom * .36 : H / 2
    desk.style.transform = `translate(${side - WIDE * near}px,${mix(room - mix(15, 52, back) * near, top, up)}px) scale(${near / sharp})`
    shell.style.left = CUT * (1 - back) + "px"

    // The dog slides to the left and its song comes out on the right
    const song = t > chosen ? 2 : t > skipped ? 1 : 0, second = ease(t, skipped, skipped + .25), third = ease(t, chosen, chosen + .25)
    barks = t > begins && !(t > stopped && t < resumed)
    const out = t < stopped ? ease(t, begins, begins + .4) : 1 - ease(t, stopped + .05, stopped + .4) + ease(t, resumed, resumed + .4)
    const wide = mix(mix(widths[0], widths[1], second), widths[2], third), x = mix(RIGHT - 27, RIGHT - 44 - wide, out)
    small.style.transform = `translate(${x}px,5px)`; small.style.opacity = barks ? 1 : .42; if (!barks) drawDog(Dog.quiet)
    titles.forEach((title, index) => { title.style.transform = `translateX(${x + 35}px)`; show(title, index === song ? ease(out, .55, 1) : 0) })

    // The player
    const open = ease(t, opened, opened + .28), e = ease(t, widened, widened + .45)
    show(panel, open); panel.style.transform = `translateY(${(1 - pop(t, opened, opened + .4)) * -10}px) scale(${mix(.94, 1, open)})`; panel.style.height = mix(64, 489, e) + "px"
    for (const name in moving) { const [from, to] = moving[name]; all(name === ".cover" || name === ".name" ? ".now " + name : name).forEach(part => part.style.translate = `${mix(from[0], to[0], e)}px ${mix(from[1], to[1], e)}px`) }
    line.style.width = mix(288, 304, e) + "px"
    covers.forEach((cover, index) => show(cover, [1, second, third][index])); artists.forEach((name, index) => show(name, index === song ? 1 : 0))
    const since = [.34 + t * .012, .02 + (t - skipped) * .014 - (t > stopped ? (Math.min(t, resumed) - stopped) * .014 : 0), .015 + (t - chosen) * .02][song]
    fill.style.width = clamp(since) * 100 + "%"; panel.style.setProperty("--tone", ["#33734c", "#7a45b5", "#1f6fa3"][song])
    const silent = t > stopped && t < resumed; show(pause, silent ? 0 : 1); show(play, silent ? 1 : 0)
    $(".play").style.scale = 1 - .1 * Math.max(bump(t, stopped), bump(t, resumed)); $(".next").style.scale = 1 - .18 * bump(t, skipped)
    show(more, 1 - ease(t, widened, widened + .15)); show(head, ease(t, widened + .2, widened + .45)); show(tools, ease(t, widened + .2, widened + .45))

    // The search
    const search = t > types; typed.textContent = search ? typed.dataset.text : ""; show(hint, search ? 0 : 1); caret.style.left = (search ? end : 40) + "px"
    const list = ease(t, widened + .2, widened + .5), swap = ease(t, finds - .1, finds + .1); show(recent, list * (1 - swap)); show(found, swap)
    first.style.background = `rgb(0 0 0 / ${.09 * ease(t, finds + .15, finds + .3)})`; first.classList.toggle("on", t > chosen)
    show(key, ease(t, finds + .3, finds + .5) * (1 - ease(t, chosen + .25, chosen + .45))); key.style.scale = 1 - .16 * bump(t, chosen)

    // The pointer: open, next, pause, play, search
    const at = RIGHT - 44 - widths[0] + 14, path = [[2.7, at + 70, 150], [opened - .12, at, 16], [opened + .35, at, 16], [skipped - .15, 299, 67], [stopped - .35, 299, 67], [stopped - .1, 263, 68], [resumed + .25, 263, 68], [widened - .15, 334, 68], [widened + .2, 334, 68], [widened + .6, 372, 150]]
    let px = path[0][1], py = path[0][2]
    for (let i = 1; i < path.length; i++) { const go = ease(t, path[i - 1][0], path[i][0]); px = mix(px, path[i][1], go); py = mix(py, path[i][2], go) }
    cursor.style.transform = `translate(${px}px,${py}px)`; show(cursor, ease(t, 2.75, 2.95) * (1 - ease(t, widened + .3, widened + .55)))
    const hit = [opened, skipped, stopped, resumed, widened].map(at => t >= at - .05 ? clamp((t - at + .05) / .35) : 1).find(x => x < 1) ?? 1
    ring.style.transform = `translate(${px}px,${py}px) scale(${.3 + hit})`; show(ring, 1 - hit)
  }

  // It plays by itself from the first step to the last. The dots, the arrow and a sideways swipe are for going at one's own pace.
  const HOLD = 1.2, last = ends.length - 1, begin = index => index ? ends[index - 1] : 0
  const top = () => section.getBoundingClientRect().top
  let now = 0, step = 0, auto = true, rewind = false, held = 0, before = 0, running = false
  const controls = document.createElement("div"), named = element => (element.querySelector(`[lang="${document.documentElement.lang}"]`) || element).textContent, names = index => named(steps[index].querySelector("h3"))
  controls.className = "controls"; controls.setAttribute("role", "group");
  controls.innerHTML = steps.map(() => '<button type="button" class="dot"><i><b></b></i></button>').join("") + '<button type="button" class="onward"><svg viewBox="0 0 24 24" aria-hidden="true"><path class="on" d="M5 12h14M13 6l6 6-6 6"/><path class="down" d="M12 5v14M6 13l6 6 6-6"/></svg></button>'
  stage.append(controls)
  const dots = [...controls.querySelectorAll(".dot")], onward = controls.querySelector(".onward")
  function label() {
    controls.setAttribute("aria-label", named(section.querySelector("h2"))); onward.setAttribute("aria-label", step === last ? named(section.nextElementSibling.querySelector("h2")) : names(step + 1))
    dots.forEach((dot, index) => dot.setAttribute("aria-label", names(index)))
  }
  let labelled = -1
  function mark() {
    if (labelled !== step) { labelled = step; label() }
    dots.forEach((dot, index) => {
      dot.classList.toggle("here", index === step)
      dot.querySelector("b").style.transform = `scaleX(${index === step ? clamp((now - begin(index)) / (ends[index] - begin(index))) : 0})`
    })
    onward.classList.toggle("done", step === last)
  }
  function playStep(index) { step = Math.min(last, Math.max(0, index)); auto = false; held = 0; rewind = now > begin(step) + .01; wake() }
  dots.forEach((dot, index) => { dot.onclick = () => playStep(index) })
  const next = () => step === last ? turn(pages.scrollTop, true) : playStep(step + 1)   // after the last step, the next page
  onward.onclick = next

  function frame(time) {
    const seconds = Math.min(.05, (time - before) / 1000), away = Math.abs(top()) / H; before = time
    if (away > .98 && now) { now = step = held = 0; auto = true; rewind = false; draw(0); mark() }   // ready for the next visit
    let busy = away < .15
    if (busy && rewind) { now = Math.max(begin(step), now - 8 * seconds); rewind = now > begin(step) }
    else if (busy && now < ends[step]) now = Math.min(ends[step], now + (now < begin(step) - .01 ? 5 : 1.15) * seconds)
    else if (busy && auto && step < last) { held += seconds; if (held > HOLD) { step++; held = 0 } }
    else busy = false
    if (busy) { draw(now); mark(); requestAnimationFrame(frame) } else running = false
  }
  setInterval(() => { if (barks && !document.hidden && Math.abs(top()) < H) drawDog(Dog.at(performance.now())) }, 160)
  // Nothing is shown until the section before it has almost left the screen
  function arrive() { desk.style.opacity = words.style.opacity = controls.style.opacity = 1 - ease(top() / H, .04, .3) }
  function wake() { arrive(); if (!running) { running = true; before = performance.now(); requestAnimationFrame(frame) } }
  new MutationObserver(label).observe(document.documentElement, { attributeFilter: ["lang"] })
  function reset() { measure(); arrive(); draw(now); mark(); wake() }
  reset(); document.fonts?.ready.then(reset)
  addEventListener("scroll", wake, { passive: true, capture: true }); addEventListener("resize", reset)

  let finger
  stage.addEventListener("touchstart", event => { finger = event.touches.length === 1 ? event.touches[0] : null }, { passive: true })
  stage.addEventListener("touchend", event => {
    if (!finger) return
    const x = event.changedTouches[0].clientX - finger.clientX, y = event.changedTouches[0].clientY - finger.clientY; finger = null
    if (Math.abs(x) > 40 && Math.abs(x) > Math.abs(y) * 1.5) { if (x < 0) next(); else playStep(step - 1) }
  }, { passive: true })
  addEventListener("keydown", event => {
    if (Math.abs(top()) > H / 2 || event.metaKey || event.ctrlKey || event.altKey || event.target.closest?.("select, input")) return
    if (event.key === "ArrowRight") next(); else if (event.key === "ArrowLeft") playStep(step - 1)
  })
  if (location.hash) document.querySelector(location.hash)?.scrollIntoView()

  // One notch of a mouse wheel is too short to reach the next page by itself, so it gets a push
  const pages = document.body
  let start, turned = 0, quiet
  function turn(from, down) {
    const stops = [...document.querySelectorAll(".page, .stop")].map(stop => stop.getBoundingClientRect().top + pages.scrollTop)
    const next = down ? stops.find(top => top > from + 5) : stops.findLast(top => top < from - 5)
    if (next !== undefined) pages.scrollTo({ top: next, behavior: "smooth" })
  }
  addEventListener("wheel", event => {
    if (event.ctrlKey) return
    if (!quiet) { start = pages.scrollTop; turned = 0 }
    turned += event.deltaY; clearTimeout(quiet)
    quiet = setTimeout(() => {
      quiet = 0
      if (Math.abs(turned) < 4 || Math.abs(pages.scrollTop - start) > H / 3) return
      turn(start, turned > 0)
    }, 90)
  }, { passive: true })
  addEventListener("keydown", event => {
    if (event.target !== document.body || event.metaKey || event.ctrlKey || event.altKey) return
    const down = ["PageDown", "ArrowDown"].includes(event.key) || event.key === " " && !event.shiftKey
    if (!down && !["PageUp", "ArrowUp", " "].includes(event.key)) return
    event.preventDefault(); if (!event.repeat) turn(pages.scrollTop, down)
  })
})()
