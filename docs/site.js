// The pages' small helpers: the light's film on the first screen, the voices to hear, and the example call, whose parts
// (call.css, light.js, call.js) come only when somebody wants to try it. A guide has the voices only.
(() => {
  "use strict";
  const $ = (id) => document.getElementById(id), room = $("room");
  const here = document.currentScript.src;  // the Lithuanian page is a folder deeper: addresses go from this file
  const file = (name) => new URL(name, here).href;

  // ── The film ──
  const film = $("film"), still = matchMedia("(prefers-reduced-motion: reduce)").matches || navigator.connection?.saveData;
  let seen = false;
  const roll = () => (seen && !document.hidden && !room.open ? film.play()?.catch(() => {}) : film.pause());  // (not allowed: its picture stays)
  const watch = () => new IntersectionObserver(([entry]) => { seen = entry.isIntersecting; roll(); }, { threshold: 0.1 }).observe(film);
  if (film && !still) {
    document.addEventListener("visibilitychange", roll);
    document.readyState === "complete" ? watch() : addEventListener("load", watch, { once: true });  // the page's words first
  }

  // ── The voices ──
  const voice = new Audio();
  let on = null;
  const quiet = () => { on?.classList.remove("on"); on?.setAttribute("aria-pressed", "false"); on = null; };
  voice.addEventListener("ended", quiet);
  for (const button of document.querySelectorAll("[data-voice]")) {
    button.setAttribute("aria-pressed", "false");
    button.addEventListener("click", () => {
      const again = on === button;
      voice.pause();
      quiet();
      if (again) return;
      on = button;
      button.classList.add("on");
      button.setAttribute("aria-pressed", "true");
      voice.src = file(`voices/${button.dataset.voice}.mp3`);
      voice.play().catch(() => { if (on === button) quiet(); });
    });
  }

  // ── The example call ──
  if (!room) return;
  let parts = null;
  const load = (tag, set) => new Promise((done, fail) => document.head.append(Object.assign(document.createElement(tag), set, { onload: done, onerror: fail })));
  const fetchParts = () => parts ??= Promise.all([load("link", { rel: "stylesheet", href: file("call.css") }), load("script", { src: file("light.js") }), load("script", { src: file("call.js") })])
    .catch((error) => { parts = null; throw error; });
  const sound = new Audio();
  sound.preload = "auto";
  function call() {
    voice.pause();
    quiet();
    // at once, while the tap still counts: a browser lets no page speak by itself. The clip begins with a soft ring
    sound.src = file(`${room.dataset.folder}-hello.mp3`);
    sound.play().catch(() => {});
    fetchParts().then(() => { film.pause(); window.Call(room, sound, file); }, () => sound.pause());
  }
  for (const button of [$("try"), $("tap")]) {
    button.addEventListener("click", call);
    for (const near of ["pointerenter", "touchstart", "focus"]) button.addEventListener(near, () => fetchParts().catch(() => {}), { once: true, passive: true });
  }
  room.addEventListener("close", roll);
})();
