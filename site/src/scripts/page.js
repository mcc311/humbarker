import { Dog } from "../shared/dog.js"

// The language menu. The choice is remembered for the next visit.
{
  const menu = document.querySelector(".language select")
  menu.addEventListener("change", () => { try { localStorage.setItem("language", menu.selectedOptions[0].lang) } catch {} location.href = menu.value })
  addEventListener("pageshow", () => { menu.value = menu.querySelector("[selected]").value })
}

// The big dog: press it and it stops, press it again and it goes on
{
  const button = document.querySelector(".dog"), hero = document.querySelector(".hero"), draw = Dog.make(button.querySelector("svg")), notes = document.querySelector(".notes")
  let playing = true, start = performance.now(), seen = true, running = false, sung = -1
  const sing = () => {
    const note = document.createElement("i"); note.textContent = Math.random() < .5 ? "♪" : "♫"
    note.style.setProperty("--x", Math.random() * 90 - 10 + "%"); note.style.setProperty("--r", Math.random() * 50 - 25 + "deg"); note.style.setProperty("--s", .7 + Math.random() * .7)
    note.addEventListener("animationend", () => note.remove()); notes.append(note)
  }
  function frame(now) {
    if (!playing || !seen) { running = false; if (!playing) draw(Dog.quiet); return }
    const time = now - start, round = Math.floor((time - 480) / Dog.round)
    draw(Dog.at(time, true)); if (round > sung) { sung = round; sing() }
    requestAnimationFrame(frame)
  }
  const go = () => { if (!running && !Dog.still) { running = true; requestAnimationFrame(frame) } }
  const say = () => { hero.classList.toggle("paused", !playing); button.setAttribute("aria-pressed", playing) }
  button.addEventListener("click", () => { playing = !playing; start = performance.now(); sung = -1; say(); if (Dog.still) draw(playing ? Dog.loud : Dog.quiet); go() })
  new IntersectionObserver(entries => { seen = entries.at(-1).isIntersecting; go() }).observe(button)
  say(); draw(Dog.still ? Dog.loud : Dog.at(0, true)); go()
}
Dog.make(document.querySelector(".asleep"))(Dog.quiet); Dog.make(document.querySelector(".mark"))(Dog.loud)
Dog.make(document.querySelector(".speaker .shut"))(Dog.quiet); Dog.make(document.querySelector(".speaker .open"))(Dog.loud)

// A title that is too long passes by, and again when the pointer comes over it
{
  const bar = document.querySelector(".long"), draw = Dog.make(bar.querySelector("svg")), title = bar.querySelector(".slide"), text = title.firstElementChild
  draw(Dog.loud)
  let pass, here = false
  function play() {
    if (Dog.still || pass?.playState === "running") return
    const far = text.offsetWidth - title.offsetWidth + 20
    if (far <= 20) return
    const there = 900 + far * 22, whole = there + 1500
    pass = text.animate([{ transform: "none" }, { transform: "none", offset: 900 / whole }, { transform: `translateX(${-far}px)`, offset: there / whole }, { transform: `translateX(${-far}px)`, offset: (there + 1000) / whole, easing: "ease-in-out" }, { transform: "none" }], whole)
  }
  bar.addEventListener("pointerenter", play)
  new IntersectionObserver(entries => { here = entries.at(-1).isIntersecting; if (here) play() }, { threshold: .9 }).observe(bar)
  if (!Dog.still) setInterval(() => { if (here && !document.hidden) draw(Dog.at(performance.now())) }, 160)
}

// On phones the features are cards side by side, with a dot for each
{
  const cards = document.querySelector(".tiles"), dots = [...document.querySelectorAll(".dots i")]
  cards.addEventListener("scroll", () => { const now = Math.round(cards.scrollLeft / (cards.scrollWidth - cards.clientWidth) * (dots.length - 1)); dots.forEach((dot, index) => dot.classList.toggle("on", index === now)) }, { passive: true })
}

// A page is "here" while most of it can be seen: its cards come in then
{
  const seen = new IntersectionObserver(entries => entries.forEach(entry => entry.target.classList.toggle("here", entry.isIntersecting)), { threshold: .5 })
  document.querySelectorAll(".page").forEach(page => seen.observe(page))
}
