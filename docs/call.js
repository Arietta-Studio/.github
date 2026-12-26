// The example call (#room in the page): the assistant speaks with the studio's own voice, its light moves with it, its words
// come as they are said, and what it talks about opens beside it. The visitor chooses what to ask, may cut in, says yes or
// no, turns the slides and ticks the list. Nothing is sent anywhere and nothing is listened to.
//   talk/<language>.json   for each thing it says: its text, when each word comes ("at", seconds), when the next window
//                          opens ("cue"), its length, and how its voice moves (20 times a second, five letters: 0 to z)
//   window.Call(room, sound, file)   opens it; `sound` already plays the greeting (site.js: inside the tap)
window.Call = (() => {
  "use strict";
  const $ = (id) => document.getElementById(id);
  const calm = matchMedia("(prefers-reduced-motion: reduce)").matches;
  const NAMES = ["connecting", "listening", "thinking", "speaking", "ended"];
  let room, sound, file, book, light, turn = 0, began = 0, clock = 0, over = 0;
  const did = new Set();
  const windows = () => [...document.querySelectorAll(".win")];

  function state(name) {
    room.dataset.state = name;
    $("state").textContent = room.dataset.says.split("|")[NAMES.indexOf(name)];
    light?.is(name);
  }
  const time = () => { const all = Math.floor((over || performance.now()) / 1000 - began / 1000); return `${Math.floor(all / 60)}:${String(all % 60).padStart(2, "0")}`; };
  const show = (id) => { if (!$(id)) return; $(id).hidden = false; };
  const only = (...keep) => windows().forEach((one) => { if (!keep.includes(one.id)) one.hidden = true; });
  const slide = (to) => {
    const all = [...document.querySelectorAll("[data-slide]")], n = Math.max(1, Math.min(all.length, to));
    all.forEach((one) => { one.hidden = one.dataset.slide !== String(n); });
    $("slide").textContent = `${n} / ${all.length}`;
    return n;
  };

  // A new turn ends the one before: whatever was being said or waited for sees it and stops
  const next = () => { sound.pause(); light?.voice(null); return ++turn; };
  const wait = (ms, mine) => new Promise((go) => setTimeout(() => go(mine === turn), ms));

  // Says one clip and shows its words; true when it was said to its end
  async function say(key, mine, cue) {
    const clip = book[key], words = clip.text.split(" ").map((word) => Object.assign(document.createElement("span"), { textContent: word, className: "later" }));
    let sentence = 0, saying = -1;
    const sentences = clip.text.split(" ").map((word) => (/[.?!]$/.test(word) ? sentence++ : sentence));
    $("it").replaceChildren(...words.flatMap((word) => [word, " "]));
    let since = 0;  // a browser that will not play it: the words come by the clock
    if (key !== "hello" || sound.paused || sound.error) {
      sound.src = file(`${room.dataset.folder}-${key}.mp3`);
      try { await sound.play(); } catch { if (mine === turn) since = performance.now(); }
      if (mine !== turn) return false;
    }
    if (!clip.from) state("speaking");
    return new Promise((go) => {
      const step = () => {
        if (mine !== turn) return go(false);
        if (sound.error) since ||= performance.now();
        const now = since ? (performance.now() - since) / 1000 : sound.currentTime;
        if (clip.from && now >= clip.from && room.dataset.state === "connecting") { state("speaking"); $("ideas").hidden = false; }
        const said = clip.at.filter((from) => now >= from).length, current = sentences[Math.max(0, said - 1)];
        words.forEach((word, n) => { if (n < said) word.classList.remove("later"); });
        if (current !== saying) words.forEach((word, n) => word.classList.toggle("now", sentences[n] === current));  // where there is little room, only these show
        saying = current;
        if (cue && now >= clip.cue) { cue(); cue = null; }
        const at = Math.floor(now * 20) * 5;
        light?.voice([...clip.move.slice(at, at + 5)].map((letter) => parseInt(letter, 36) / 35));
        if (sound.ended || now >= clip.long) { cue?.(); light?.voice(null); state("listening"); return go(true); }
        requestAnimationFrame(step);
      };
      step();
    });
  }

  const answers = {
    async day(mine) {
      only("w-day");
      show("w-day");
      await say("day", mine, () => { if (!did.has("allow")) show("w-ask"); });
    },
    async plan(mine) {
      only("w-plan");
      slide(1);
      show("w-plan");
      await say("plan", mine, () => slide(2));
    },
    async list(mine) {
      only("w-list");
      show("w-list");
      await say("list", mine);
    },
    async speak(mine) {
      only();
      await say("speak", mine);
    },
  };
  async function ask(button) {
    const mine = next();
    button.classList.add("done");
    did.add(button.dataset.ask);
    $("you").textContent = button.textContent;
    $("it").replaceChildren();
    state("thinking");
    if (await wait(800, mine)) answers[button.dataset.ask](mine);
  }
  async function decide(yes) {
    const mine = next();
    did.delete(yes ? "deny" : "allow");
    did.add(yes ? "allow" : "deny");
    $("w-ask").hidden = true;
    $("you").textContent = "";
    if (!(await say(yes ? "allow" : "deny", mine)) || !yes || !(await wait(1300, mine))) return;
    show("w-anna");
    if (!(await wait(700, mine))) return;
    $("anna").classList.add("moved");
    $("anna").firstElementChild.textContent = $("anna").firstElementChild.dataset.then;
    say("anna", mine);
  }
  function tick(box) {
    if (!box.checked || did.has("tick")) return;
    did.add("tick");
    const mine = next();
    $("you").textContent = "";
    say("tick", mine);
  }

  function hangUp() {
    next();
    over = performance.now();
    clearInterval(clock);
    state("ended");
    $("long").textContent = time();
    const kept = [...document.querySelectorAll("[data-if]")].filter((line) => (line.hidden = !did.has(line.dataset.if)) === false);
    if (!kept.length) document.querySelector('[data-if="none"]').hidden = false;
    room.classList.add("over");
    for (const part of [room.querySelector(".floor"), $("ideas"), $("dock")]) part.hidden = true;
    $("after").hidden = false;
    $("after").querySelector("a").focus({ preventScroll: true });
  }

  // Everything as it was before the first word
  function fresh() {
    did.clear();
    only();
    over = 0;
    began = performance.now();
    room.querySelector(".floor").hidden = $("dock").hidden = false;
    $("after").hidden = $("ideas").hidden = true;
    $("you").textContent = $("clock").textContent = "";
    $("it").replaceChildren();
    $("anna").classList.remove("moved");
    const at = $("anna").firstElementChild;
    at.dataset.was ??= at.textContent;
    at.textContent = at.dataset.was;
    room.querySelectorAll("#ideas button").forEach((one) => one.classList.remove("done"));
    room.querySelectorAll("#w-list input").forEach((one) => { one.checked = false; });
    clearInterval(clock);
    clock = setInterval(() => { $("clock").textContent = time(); }, 500);
    $("clock").textContent = "0:00";
    state("connecting");
    say("hello", ++turn);
  }

  function listen() {
    room.addEventListener("click", ({ target }) => {
      const button = target.closest("button");
      if (!button) return;
      if (button.dataset.ask) ask(button);
      if (button.dataset.turn) slide(parseInt($("slide").textContent, 10) + Number(button.dataset.turn));
      if (button.dataset.do === "allow" || button.dataset.do === "deny") decide(button.dataset.do === "allow");
      if (button.dataset.do === "close") room.close();
      if (button.dataset.do === "again") {
        sound.src = file(`${room.dataset.folder}-hello.mp3`);
        sound.play().catch(() => {});
        fresh();
        $("hangup").focus();
      }
      if (button.id === "hangup") hangUp();
      if (button.id === "sound") {  // off: the words go on by themselves, and a screen reader reads them
        sound.muted = !sound.muted;
        button.setAttribute("aria-pressed", String(!sound.muted));
        $("it").setAttribute("aria-live", sound.muted ? "polite" : "off");
      }
    });
    room.addEventListener("change", ({ target }) => tick(target));
    room.addEventListener("close", () => {
      next();
      clearInterval(clock);
      light?.stop();
      light = null;
      document.documentElement.classList.remove("calling");
    });
  }

  return async (room_, sound_, file_) => {
    if (!room) { [room, sound, file] = [room_, sound_, file_]; listen(); }
    book ??= await fetch(file(`${room.dataset.folder}.json`)).then((answer) => answer.json());
    const open = () => { document.documentElement.classList.add("calling"); room.showModal(); };
    if (document.startViewTransition && !calm) await document.startViewTransition(open).updateCallbackDone; else open();
    // one canvas a call: a light that was stopped gives its own back
    const canvas = $("light").cloneNode();
    $("light").replaceWith(canvas);
    light = window.Light(canvas);
    canvas.parentElement.classList.toggle("still", !light);
    fresh();
  };
})();
