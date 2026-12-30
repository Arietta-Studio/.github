// The pages' small helpers: the light's film on the first screen, the film of a call, the voices to hear, how many
// assistants are on now, and a message's buttons. A guide has the voices only.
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
      voice.src = file(`voices/${button.dataset.voice}.mp3?2`);  // (one more when a sound changes: a browser may still have the old one)
      voice.play().catch(() => { if (on === button) quiet(); });
    });
  }

  // ── How many assistants and calls are on now ──
  // Our server counts them (numbers only, never whose). A number shows from SHOW_FROM on, and without enough assistants, or
  // without an answer, there is no line. arietta.studio/#live shows it whatever the numbers are.
  const SHOW_FROM = { studios: 20, calls: 3 }, EVERY = 20;  // (EVERY: seconds)
  const COUNTED = {
    en: { studios: { one: "# assistant online", other: "# assistants online" }, calls: { one: "# call right now", other: "# calls right now" } },
    lt: {
      studios: { one: "Dabar veikia # asistentas", few: "Dabar veikia # asistentai", other: "Dabar veikia # asistentų" },
      calls: { one: "vyksta # skambutis", few: "vyksta # skambučiai", other: "vyksta # skambučių" },
    },
  };
  const live = document.getElementById("live"), language = document.documentElement.lang, always = location.hash === "#live";
  const counted = (name, number) => {
    if (!Number.isInteger(number) || !(always || number >= SHOW_FROM[name])) return "";
    const forms = COUNTED[language][name], form = forms[new Intl.PluralRules(language).select(number)] || forms.other;
    return form.replace("#", new Intl.NumberFormat(language).format(number)).replaceAll(" ", "\u00a0");  // (a narrow phone breaks it at the comma)
  };
  let next = 0;
  const count = async () => {
    clearTimeout(next);
    if (document.hidden) return;  // (asked again once somebody looks)
    let now = null;
    try {
      const answer = await fetch("https://my.arietta.studio/api/health", { credentials: "omit", referrerPolicy: "no-referrer", signal: AbortSignal.timeout(8000) });
      now = answer.ok ? await answer.json() : null;
    } catch { /* no answer: no line */ }
    const studios = counted("studios", now?.studios);
    live.textContent = [studios, counted("calls", now?.calls)].filter(Boolean).join(", ");
    live.hidden = !studios;
    clearTimeout(next);
    if (now && !studios) document.removeEventListener("visibilitychange", count);  // too few: this visit doesn't ask again
    else next = setTimeout(count, (now ? EVERY : 3 * EVERY) * 1000);
  };
  if (live) {
    const begin = () => { document.addEventListener("visibilitychange", count); count(); };
    document.readyState === "complete" ? begin() : addEventListener("load", begin, { once: true });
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
