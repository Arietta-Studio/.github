// Opens a recipe from its link: https://arietta.studio/r/#1.<JSON, deflated, base64url>, as a studio makes it (studio/recipelink.py there;
// keep SHORT and ASK in step with it). All of it happens on this page: a browser never sends what is after the #, and nothing here does.
// A recipe is somebody's own words: they are put in as text, never as HTML, and no address in them becomes a link.
(() => {
  "use strict";
  const SHORT = { n: "name", a: "about", w: "words", d: "does", s: "sample", i: "icon", e: "every", m: "day", t: "at", h: "how", q: "quiet", x: "needs", b: "better", k: "asks" };
  const ASK = { i: "id", l: "label", p: "placeholder", o: "otherwise", r: "required" };
  const DAYS = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"], MOST = 12000;  // letters of a recipe unpacked
  const WORDS = {
    en: {
      other: "Lietuviškai", home: "../", title: "A recipe for your assistant", unnamed: "A recipe for your assistant", when: "When", what: "What the assistant does", sample: "What you get",
      asks: "It asks you first", blank: "If you leave it empty:", needs: "It needs", services: { mail: "your mail", calendar: "your calendar", payments: "your payments", code: "your code" }, how: { message: "a message", voice: "a voice note", call: "a call" },
      day: "Every day", weekday: "Monday to Friday", month: (n) => (n === 31 ? "Every month, on its last day" : `Every month, on day ${n}`), days: ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"], at: "at", as: "as",
      send: "Send it to my assistant", copy: "Copy the link", copied: "Copied", then: "Choose your assistant's chat in Telegram. It shows you this recipe, with a button to add it. You can change the days and the time.",
      safe: "This recipe came inside the link and was opened on your screen. We do not see it, and nothing is kept on a server. It was written by whoever sent it: read it first, as you would any advice.",
      none: "No assistant yet?", see: "See what one does", empty: "There is no recipe in this link", emptyWhy: "Copy the whole link, also what comes after the #, or ask for it once more.",
      newer: "This one is newer than this page", newerWhy: "Reload the page. If it does not help, send the link to your assistant.", old: "This browser can't open it", oldWhy: "Send the link to your assistant: it can.",
    },
    lt: {
      other: "English", home: "../lt/", title: "Receptas tavo asistentui", unnamed: "Receptas tavo asistentui", when: "Kada", what: "Ką asistentas daro", sample: "Ką gauni",
      asks: "Pirmiausia tavęs paklaus", blank: "Jei paliksi tuščią:", needs: "Reikia prijungti", services: { mail: "paštą", calendar: "kalendorių", payments: "mokėjimus", code: "kodą" }, how: { message: "žinutė", voice: "balso žinutė", call: "skambutis" },
      day: "Kasdien", weekday: "Pirmadieniais–penktadieniais", month: (n) => (n === 31 ? "Kas mėnesį, paskutinę dieną" : `Kas mėnesį, ${n} dieną`), days: ["Pr", "An", "Tr", "Kt", "Pn", "Št", "Sk"], at: "", as: "",
      send: "Siųsti mano asistentui", copy: "Kopijuoti nuorodą", copied: "Nukopijuota", then: "Telegrame pasirink pokalbį su savo asistentu. Jis parodys šį receptą ir mygtuką jam pridėti. Dienas ir laiką galėsi pakeisti.",
      safe: "Šis receptas atkeliavo pačioje nuorodoje ir atsidarė tavo ekrane. Mes jo nematome, serveryje nieko nelieka. Jį parašė tas, kas atsiuntė, todėl pirma perskaityk, kaip bet kurį patarimą.",
      none: "Dar neturi asistento?", see: "Pažiūrėk, ką jis moka", empty: "Šioje nuorodoje recepto nėra", emptyWhy: "Nukopijuok visą nuorodą, ir tai, kas po #, arba paprašyk jos dar kartą.",
      newer: "Šis receptas naujesnis už šį puslapį", newerWhy: "Perkrauk puslapį. Jei nepadeda, nusiųsk nuorodą savo asistentui.", old: "Ši naršyklė jo neatidaro", oldWhy: "Nusiųsk nuorodą savo asistentui: jis moka.",
    },
  };
  const $ = (id) => document.getElementById(id);
  let language = (navigator.languages || [navigator.language || "en"]).some((one) => /^lt\b/i.test(one)) ? "lt" : "en";
  let recipe = null, trouble = "empty", icons = {};

  // ── Opening it ─────────────────────────────────────────────────────────────────────────────────
  const text = (value, most) => (typeof value === "string" ? value.replace(/[\u0000-\u0009\u000b-\u001f\u007f\u200b-\u200f\u202a-\u202e\u2060-\u2069\ufeff]/g, " ").trim().slice(0, most) : "");
  const list = (value, most) => (Array.isArray(value) ? value.slice(0, most) : []);
  const long = (given, names) => Object.fromEntries(Object.entries(given || {}).filter(([key]) => Object.hasOwn(names, key)).map(([key, value]) => [names[key], value]));
  async function unpacked(code) {  // never more than MOST: a small link could unfold into gigabytes
    const bytes = Uint8Array.from(atob(code.replaceAll("-", "+").replaceAll("_", "/")), (letter) => letter.charCodeAt(0));
    const reader = new Blob([bytes]).stream().pipeThrough(new DecompressionStream("deflate")).getReader();
    const parts = [];
    for (let size = 0; ;) {
      const { done, value } = await reader.read();
      if (done) break;
      size += value.length;
      if (size > MOST) { reader.cancel().catch(() => {}); throw new Error("too long"); }
      parts.push(value);
    }
    return JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(await new Blob(parts).arrayBuffer()));
  }
  function checked(raw) {
    const it = long(raw, SHORT), every = String(it.every || "");
    const whole = {
      name: text(it.name, 40), about: text(it.about, 120), words: text(it.words, 1200), sample: text(it.sample, 400), icon: text(it.icon, 20),
      does: list(it.does, 4).map((one) => text(one, 120)).filter(Boolean), needs: list(it.needs, 4).filter((one) => Object.hasOwn(WORDS.en.services, one)),
      asks: list(it.asks, 4).map((one) => long(one, ASK)).map((one) => ({ id: text(one.id, 20), label: text(one.label, 120), otherwise: one.required ? "" : text(one.otherwise, 300) })).filter((one) => one.label),
      every: every.split(","), day: Math.min(31, Math.max(1, Number(it.day) || 1)), at: /^\d\d:\d\d$/.test(it.at) ? it.at : "", how: Object.hasOwn(WORDS.en.how, it.how) ? it.how : "message",
    };
    if (!whole.name || !whole.words || !whole.every.every((one) => ["day", "weekday", "month", ...DAYS].includes(one))) throw new Error("not whole");
    return whole;
  }
  async function open() {
    recipe = null;
    const [, version, code] = location.hash.match(/^#(\d{1,2})\.([A-Za-z0-9_-]{20,4000})/) || [];
    trouble = !code ? "empty" : version !== "1" ? "newer" : !window.DecompressionStream ? "old" : "";
    try {
      if (!trouble) recipe = checked(await unpacked(code));
    } catch {
      trouble = "empty";
    }
    draw();
  }

  // ── Showing it ─────────────────────────────────────────────────────────────────────────────────
  function el(tag, attributes = {}, ...children) {
    const it = document.createElement(tag);
    for (const [name, value] of Object.entries(attributes)) {
      if (name === "text") it.textContent = value;
      else if (name.startsWith("on")) it.addEventListener(name.slice(2), value);
      else it.setAttribute(name, value);
    }
    it.append(...children.filter(Boolean));
    return it;
  }
  function icon(name) {  // ours only: a name, and what it looks like is this site's own (icons.json)
    const look = Object.hasOwn(icons, name) ? icons[name] : icons.loop, box = el("span", { class: "icon", "aria-hidden": "true" });
    if (!look) return null;
    const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg"), path = document.createElementNS("http://www.w3.org/2000/svg", "path");
    svg.setAttribute("viewBox", "0 0 24 24");
    path.setAttribute("d", look.path);
    path.setAttribute("fill-rule", "evenodd");
    svg.append(path);
    box.append(svg);
    box.style.background = `linear-gradient(160deg, ${look.colors[0]}, ${look.colors[1]})`;
    return box;
  }
  function when(it, say) {
    const [first] = it.every;
    const days = first === "month" ? say.month(it.day) : ["day", "weekday"].includes(first) ? say[first] : it.every.map((one) => say.days[DAYS.indexOf(one)]).join(", ");
    return [days, say.at, it.at].filter(Boolean).join(" ");
  }
  // its words, each {name} in them as the place of an answer
  const told = (words) => el("p", { class: "told" }, ...words.split(/(\{[a-z][a-z0-9_]*\})/).filter(Boolean).map((part) => (/^\{.*\}$/.test(part) ? el("mark", { text: part.slice(1, -1).replaceAll("_", " ") }) : new Text(part))));
  const part = (title, ...inside) => el("div", { class: "part" }, el("h2", { text: title }), ...inside);
  async function copy(button, say) {
    try {
      await navigator.clipboard.writeText(location.href);
      button.textContent = say.copied;
    } catch {
      prompt(say.copy, location.href);
    }
    setTimeout(() => { button.textContent = say.copy; }, 1800);
  }
  function draw() {
    const say = WORDS[language];
    document.documentElement.lang = language;
    document.title = `${say.title} | Arietta Studio`;
    $("lang").textContent = say.other;
    $("lang").lang = language === "lt" ? "en" : "lt";
    $("lang").hidden = false;
    document.querySelector(".logo").href = say.home;
    $("name").textContent = recipe ? recipe.name : trouble ? say[trouble] : say.unnamed;
    $("about").textContent = recipe ? recipe.about : say[`${trouble}Why`] || "";
    $("about").hidden = !$("about").textContent;
    const share = `https://t.me/share/url?url=${encodeURIComponent(location.href)}`;
    const send = el("div", { class: "send" }, el("p", { class: "act" }, el("a", { class: "go", href: share, target: "_blank", rel: "noopener noreferrer", text: say.send }),
      el("button", { class: "try", type: "button", text: say.copy, onclick: (event) => copy(event.currentTarget, say) })), el("p", { class: "then", text: say.then }));
    const studio = el("p", { class: "studio" }, el("span", { text: `${say.none} ` }), el("a", { href: say.home, text: say.see }));
    if (!recipe) {
      $("recipe").replaceChildren(...(trouble === "empty" ? [] : [send]), studio);
      return;
    }
    const it = recipe;
    $("recipe").replaceChildren(el("div", { class: "card" },
      el("p", { class: "when" }, icon(it.icon), el("span", {}, el("b", { text: when(it, say) }), el("small", { text: `${say.as} ${say.how[it.how]}`.trim() }))),
      part(say.what, told(it.words)),
      it.sample ? part(say.sample, el("p", { class: "msg", text: it.sample })) : null,
      it.asks.length ? part(say.asks, el("ul", {}, ...it.asks.map((one) => el("li", {}, one.label, one.otherwise ? el("small", { text: `${say.blank} ${one.otherwise}` }) : null)))) : null,
      it.needs.length ? part(say.needs, el("p", { text: it.needs.map((one) => say.services[one]).join(", ") })) : null), send, el("p", { class: "safe", text: say.safe }), studio);
  }
  $("lang").addEventListener("click", () => { language = language === "lt" ? "en" : "lt"; draw(); });
  addEventListener("hashchange", open);
  fetch("icons.json").then((answer) => answer.json()).then((found) => { icons = found; draw(); }).catch(() => {});
  open();
})();
