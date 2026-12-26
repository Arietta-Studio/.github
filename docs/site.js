// The pages' small helpers: the light's film on the first screen, and the voices to hear. A guide has the voices only.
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
})();
