// Kevin, the phone menu on the front page: what his screen says after each button, and the sounds he makes. Nothing is
// sent anywhere and nobody is called: it is a small game about every phone menu there ever was.
(() => {
  "use strict";
  const $ = (id) => document.getElementById(id);
  const lt = document.documentElement.lang === "lt", calm = matchMedia("(prefers-reduced-motion: reduce)").matches;
  const say = (en, lithuanian) => (lt ? lithuanian : en);

  // ── What he says ── keys: where a button leads (other buttons: "wrong"); any: where every button leads; then: where it
  // goes by itself, after so many seconds
  const MENU = {
    hello: { mood: "flat", keys: { 1: "pain" }, text: say("Your call is very important to us.\nTo continue, press 1.", "Jūsų skambutis mums labai svarbus.\nJei norite tęsti, spauskite\u00a01.") },
    pain: { mood: "glad", keys: { 1: "bird", 2: "bird", 3: "bird" }, text: say("If it hurts, press 1.\nIf it doesn’t hurt yet, press 2.\nIf it will hurt when you see the bill, press 3.", "Jei dantį skauda, spauskite\u00a01.\nJei dar neskauda –\u00a02.\nJei suskaus pamačius sąskaitą –\u00a03.") },
    bird: { mood: "bird", then: ["queue", 5], tune: true, text: say("I heard: penguin.\nTransferring you to the penguin department.", "Supratau: pingvinas.\nJungiu su pingvinų skyriumi.") },
    queue: { mood: "flat", keys: { 1: "longer", 2: "longer" }, text: say("All penguins are busy. You are number 941 in the queue.\nTo wait, press 1.\nTo wait longer, press 2.", "Visi pingvinai užimti.\nEilėje esate 941-as.\nJei norite laukti, spauskite\u00a01.\nJei norite laukti ilgiau –\u00a02.") },
    longer: { mood: "glad", any: "power", text: say("Thank you for waiting.\nYou are now number 942.\nTo hear this again, press any button.", "Ačiū, kad laukiate.\nDabar esate 942-as.\nJei norite tai išgirsti dar kartą, spauskite bet\u00a0ką.") },
    power: { mood: "glad", keys: { 1: "bye", 2: "bye" }, text: say("Your electricity has been cancelled.\nDid we solve your problem?\n1 – yes, 2 – yes", "Jūsų elektra sėkmingai atjungta.\nAr išsprendėme jūsų problemą?\n1 – taip, 2 – taip") },
    bye: { mood: "glad", then: ["over", 3.4], text: say("Glad we could help.\nGoodbye!", "Džiaugiamės, kad padėjome.\nViso gero!") },
    over: { mood: "off", any: "hello", over: true, text: say("Call ended.\nTo call again, press any button.", "Skambutis baigtas.\nJei norite skambinti dar kartą, spauskite bet\u00a0ką.") },
    wrong: { mood: "cross", back: true, then: ["", 2.2], text: say("Sorry, that is not a valid finger.", "Atsiprašome, šis pirštas netinka.") },
  };
  const BUTTONS = say({ one: "button", other: "buttons" }, { one: "mygtukas", few: "mygtukai", other: "mygtukų" });

  // ── His sounds, once a button is pressed ──
  let sound, loud = true, tune = 0;
  const beep = (tones, from, long, volume, type = "sine") => {
    if (!loud || !sound) return;
    for (const tone of tones) {
      const wave = sound.createOscillator(), gain = sound.createGain(), at = sound.currentTime + from;
      wave.type = type;
      wave.frequency.value = tone;
      gain.gain.setValueAtTime(volume, at);
      gain.gain.setTargetAtTime(0, at + long, 0.015);
      wave.connect(gain).connect(sound.destination);
      wave.start(at);
      wave.stop(at + long + 0.12);
    }
  };
  const ROWS = [697, 770, 852, 941], COLUMNS = [1209, 1336, 1477], PAD = "123456789*0#";
  const press = (key) => { const n = PAD.indexOf(key); beep([ROWS[Math.floor(n / 3)], COLUMNS[n % 3]], 0, 0.11, 0.05); };
  const WAIT = [523, 659, 784, 659, 587, 698, 880, 698, 523, 659, 784, 1047];  // his hold music
  const play = () => { let n = 0; tune = setInterval(() => beep([WAIT[n++ % WAIT.length]], 0, 0.16, 0.018, "square"), 250); };

  // ── The call ──
  const lcd = $("lcd"), screen = $("screen"), told = $("told"), pad = [...document.querySelectorAll(".pad button")];
  let now = "hello", pressed = 0, began = 0, clock = 0, typing = 0, later = 0;
  const count = () => {
    $("keys").textContent = pressed;
    $("keys-word").textContent = BUTTONS[new Intl.PluralRules(lt ? "lt" : "en").select(pressed)] || BUTTONS.other;
    const seconds = began ? Math.round((Date.now() - began) / 1000) : 0;
    $("time").textContent = `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, "0")}`;
  };
  const write = (text) => {
    clearInterval(typing);
    told.textContent = text;
    if (calm) return void (screen.textContent = text);
    let n = 0;
    lcd.classList.add("says");
    typing = setInterval(() => {
      n += 1;
      screen.textContent = text.slice(0, n);
      if (n % 3 === 0) beep([190 + (n * 37) % 90], 0, 0.03, 0.02, "square");
      if (n >= text.length) { clearInterval(typing); lcd.classList.remove("says"); }
    }, 24);
  };
  const go = (name) => {
    const step = MENU[name];
    clearTimeout(later);
    clearInterval(tune);
    if (!step.back) now = name;
    lcd.dataset.mood = step.mood;
    write(step.text);
    if (step.tune) play();
    if (step.over) { clearInterval(clock); $("enough").className = "go"; }  // the way out lights up
    for (const button of pad) button.classList.toggle("next", button.value in (step.keys || {}));
    if (step.then) later = setTimeout(() => go(step.then[0] || now), step.then[1] * 1000);
  };
  for (const button of pad) {
    button.addEventListener("click", () => {
      sound ||= window.AudioContext ? new AudioContext() : null;
      press(button.value);
      const step = MENU[now];
      if (step.over) { pressed = 0; began = 0; count(); return go("hello"); }
      if (!began) { began = Date.now(); clearInterval(clock); clock = setInterval(count, 1000); }
      pressed += 1;
      count();
      if (!step.any && !step.keys) return;  // he is busy with himself
      go(step.any || step.keys[button.value] || "wrong");
    });
  }
  $("loud").addEventListener("click", (event) => {
    loud = !loud;
    event.currentTarget.setAttribute("aria-pressed", String(!loud));
    if (!loud) clearInterval(tune);
  });
  document.addEventListener("visibilitychange", () => { if (document.hidden) clearInterval(tune); });
})();
