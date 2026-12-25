// The call on the first screen: the film of the assistant's presence (img/orb), and under it a talk whose words come as
// they are said. A round of the film is one talk: you ask, it thinks, it answers. Standing still (the first talk, all
// its words) when the visitor asks for less motion or data, or the browser does not play a film by itself.
(() => {
  "use strict";
  const $ = (id) => document.getElementById(id);
  const film = $("orb"), button = $("pause"), says = $("state").dataset.says.split("|");
  const talks = [...document.querySelectorAll("#talks li")].map((li) => [...li.children].map((p) => p.textContent));
  const YOU = [0.4, 2.8], IT = [5.1, 10.2], THINKS = 3.1, SPEAKS = 4.9, RESTS = 10.6;  // seconds of the film
  if (matchMedia("(prefers-reduced-motion: reduce)").matches || navigator.connection?.saveData) return;

  let talk = 0, before = 0, seconds = 0, wanted = true, seen = false;
  const words = (box, text) => box.replaceChildren(...text.split(" ").flatMap((word, n) => {
    const one = document.createElement("span");
    one.textContent = word;
    one.className = "later";
    return n ? [" ", one] : [one];
  }));
  function begin() {
    words($("you"), talks[talk][0]);
    words($("it"), talks[talk][1]);
  }
  const said = (box, [from, to], now) => [...box.children].forEach((word, n, all) => {
    word.className = now >= from + (to - from) * n / all.length ? "" : "later";
  });
  function show() {
    const now = film.currentTime;
    if (now + 1 < before) {  // the film began again: the next talk
      talk = (talk + 1) % talks.length;
      seconds += film.duration;
      begin();
    }
    before = now;
    said($("you"), YOU, now);
    said($("it"), IT, now);
    $("state").textContent = says[now < THINKS || now >= RESTS ? 0 : now < SPEAKS ? 1 : 2];
    const all = Math.floor(seconds + now);
    $("clock").textContent = `${Math.floor(all / 60)}:${String(all % 60).padStart(2, "0")}`;
  }
  const go = () => (wanted && seen && !document.hidden ? film.play() : film.pause());

  film.addEventListener("playing", () => { if (button.hidden) { begin(); show(); button.hidden = false; setInterval(() => film.paused || show(), 80); } }, { once: true });
  button.addEventListener("click", () => {
    wanted = !wanted;
    button.classList.toggle("paused", !wanted);
    button.setAttribute("aria-label", wanted ? button.dataset.pause : button.dataset.play);
    go()?.catch?.(() => {});
  });
  document.addEventListener("visibilitychange", () => go()?.catch?.(() => {}));
  const watch = () => new IntersectionObserver(([entry]) => {
    seen = entry.isIntersecting;
    go()?.catch?.(() => {});  // (not allowed to play by itself: the still picture and the first talk stay)
  }, { threshold: 0.2 }).observe(film);
  // the page's words and pictures first, then the film
  document.readyState === "complete" ? watch() : addEventListener("load", watch, { once: true });
})();
