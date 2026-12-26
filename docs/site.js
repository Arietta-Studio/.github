// The pages' small helpers: the light's film on the first screen, the film of a call, the voices to hear and a message's
// buttons. A guide has the voices only.
(() => {
  "use strict";
  const here = document.currentScript.src;  // the Lithuanian page is a folder deeper: addresses go from this file
  const file = (name) => new URL(name, here).href;

  // ── The film ──
  const film = document.getElementById("film"), still = matchMedia("(prefers-reduced-motion: reduce)").matches || navigator.connection?.saveData;
  let seen = false;
  const roll = () => (seen && !document.hidden ? film.play()?.catch(() => {}) : film.pause());  // (not allowed: its picture stays)
  const watch = () => new IntersectionObserver(([entry]) => { seen = entry.isIntersecting; roll(); }, { threshold: 0.1 }).observe(film);
  if (film && !still) {
    document.addEventListener("visibilitychange", roll);
    document.readyState === "complete" ? watch() : addEventListener("load", watch, { once: true });  // the page's words first
  }

  // ── The film of a call, over the picture of how it ends: from its start each time it is reached; it stops at its end ──
  const call = document.querySelector("[data-film]");
  const lay = () => {
    const name = matchMedia("(max-width: 700px)").matches ? call.dataset.filmPhone : call.dataset.film, tape = document.createElement("video");
    Object.assign(tape, { muted: true, playsInline: true, preload: "auto", tabIndex: -1 });
    tape.setAttribute("aria-hidden", "true");  // (the picture below has the words for it)
    for (const [kind, type] of [["webm", 'video/webm; codecs="av01.0.08M.10"'], ["mp4", "video/mp4"]]) {
      tape.append(Object.assign(document.createElement("source"), { src: file(`img/${name}.${kind}`), type }));
    }
    tape.lastChild.addEventListener("error", () => tape.remove());
    const play = () => tape.play()?.catch(() => tape.remove());  // (not allowed: the picture stays)
    tape.addEventListener("click", () => { if (tape.ended) play(); else tape.paused ? play() : tape.pause(); });
    call.append(tape);
    new IntersectionObserver(([entry]) => {
      if (!entry.isIntersecting) { tape.pause(); tape.currentTime = 0; }
      else if (entry.intersectionRatio >= 0.4 && tape.paused && !tape.currentTime) play();
    }, { threshold: [0, 0.4] }).observe(call);
  };
  if (call && !still) {
    const near = new IntersectionObserver(([entry]) => { if (entry.isIntersecting) { near.disconnect(); lay(); } }, { rootMargin: "700px 0px" });
    const wait = () => near.observe(call);
    document.readyState === "complete" ? wait() : addEventListener("load", wait, { once: true });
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

  // ── A message's buttons: what the assistant says once one is pressed ──
  for (const button of document.querySelectorAll("[data-reply]")) {
    button.addEventListener("click", () => {
      const told = document.createElement("p"), keys = button.parentElement;
      told.className = "told";
      told.tabIndex = -1;
      told.textContent = button.dataset.reply;
      keys.replaceWith(told);
      told.focus({ preventScroll: true });  // so that a screen reader reads it out
    });
  }
})();
