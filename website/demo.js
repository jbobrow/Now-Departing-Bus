// The app on a loop, with a finger: Nearby, a countdown, Wait for bus, a favorite, I'm on this bus,
// Routes and Favorites. Screens are drawn after the app's own SwiftUI views, in points.
(() => {
  const root = document.getElementById("demo");
  if (!root) return;
  const calm = matchMedia("(prefers-reduced-motion: reduce)").matches;

  // ---------- Icons, after the SF Symbols the app uses ----------
  const svg = (w, h, body, extra = "") => `<svg width="${w}" height="${h}" viewBox="0 0 24 24" ${extra}>${body}</svg>`;
  const I = {
    arrow: (s = 26) => svg(s, s, `<path d="M20.6 3.4 3.5 10.6c-.6.3-.5 1.1.1 1.3l7 2.1 2.2 7c.2.6 1 .7 1.3.1l7.2-17.1c.2-.5-.3-.9-.7-.6Z" fill="currentColor"/>`),
    bus: (s = 26, w = 2) => svg(s, s, `<g fill="none" stroke="currentColor" stroke-width="${w}" stroke-linejoin="round" stroke-linecap="round"><rect x="4.5" y="2.5" width="15" height="16" rx="3"/><path d="M4.5 12.5h15M4.5 6.5h15M7 18.5v2.5M17 18.5v2.5"/></g><circle cx="8" cy="15.5" r="1.2" fill="currentColor"/><circle cx="16" cy="15.5" r="1.2" fill="currentColor"/>`),
    heart: (s = 26, c = "currentColor") => svg(s, s, `<path d="M12 21.2s-8.6-5.1-10-10.7C1 6.3 3.6 3.2 7 3.2c2.2 0 3.8 1.3 5 3 1.2-1.7 2.8-3 5-3 3.4 0 6 3.1 5 7.3-1.4 5.6-10 10.7-10 10.7Z" fill="${c}"/>`),
    heartOut: (s = 20) => svg(s, s, `<path d="M12 20s-8-4.8-9.3-10C1.8 6.3 4.1 3.8 7 3.8c2 0 3.6 1.2 5 3.1 1.4-1.9 3-3.1 5-3.1 2.9 0 5.2 2.5 4.3 6.2C20 15.2 12 20 12 20Z" fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round"/>`),
    pink: (s) => svg(s, s, `<path d="M12 21.2s-8.6-5.1-10-10.7C1 6.3 3.6 3.2 7 3.2c2.2 0 3.8 1.3 5 3 1.2-1.7 2.8-3 5-3 3.4 0 6 3.1 5 7.3-1.4 5.6-10 10.7-10 10.7Z" fill="#FF4F8B" stroke="#000" stroke-width="2.4" paint-order="stroke"/>`, `class="heart" style="overflow:visible"`),
    walk: (s = 16) => svg(s, s, `<g fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="m10.5 8-2.5 3.5 1 1M10.5 8l3.2 2.6 2.8.6M10.5 8l-.8 6.4L7.5 21M9.7 14.4l3.6 2.9.5 3.7"/></g><circle cx="12.3" cy="4.2" r="2" fill="currentColor"/>`),
    sign: (s = 20, fill = false) => svg(s, s, `<g fill="${fill ? "currentColor" : "none"}" stroke="currentColor" stroke-width="2" stroke-linejoin="round"><path d="M4 5h13l3 3.5-3 3.5H4z"/></g><path d="M11 12v9M8 21h6" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>`),
    back: () => svg(22, 22, `<path d="m15 4-8 8 8 8" fill="none" stroke="#fff" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/>`),
    down: (s = 14) => svg(s, s, `<path d="m5 9 7 7 7-7" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/>`),
    right: () => svg(14, 14, `<path d="m9 4 8 8-8 8" fill="none" stroke="#5c5c60" stroke-width="2.8" stroke-linecap="round" stroke-linejoin="round"/>`),
    check: () => svg(18, 18, `<path d="m4.5 12.5 5 5 10-11" fill="none" stroke="#2F6FE4" stroke-width="2.8" stroke-linecap="round" stroke-linejoin="round"/>`),
    search: () => svg(18, 18, `<circle cx="10" cy="10" r="6.5" fill="none" stroke="currentColor" stroke-width="2.4"/><path d="m15 15 5.5 5.5" stroke="currentColor" stroke-width="2.6" stroke-linecap="round"/>`),
    signal: `<svg width="18" height="12" viewBox="0 0 18 12"><rect x="0" y="8" width="3" height="4" rx="1" fill="#fff"/><rect x="5" y="5.5" width="3" height="6.5" rx="1" fill="#fff"/><rect x="10" y="3" width="3" height="9" rx="1" fill="#fff"/><rect x="15" y="0" width="3" height="12" rx="1" fill="#fff"/></svg>`,
    wifi: `<svg width="17" height="12" viewBox="0 0 17 12"><path d="M8.5 2.3c2.4 0 4.6.9 6.3 2.5l1.3-1.3A10.6 10.6 0 0 0 8.5.4 10.6 10.6 0 0 0 .9 3.5l1.3 1.3a9 9 0 0 1 6.3-2.5Zm0 3.7c1.4 0 2.7.5 3.7 1.4l1.3-1.3a7.2 7.2 0 0 0-10 0l1.3 1.3c1-.9 2.3-1.4 3.7-1.4Zm0 3.6c.5 0 1 .2 1.3.5L8.5 11.4 7.2 10.1c.3-.3.8-.5 1.3-.5Z" fill="#fff"/></svg>`,
    battery: `<svg width="27" height="13" viewBox="0 0 27 13"><rect x=".5" y=".5" width="23" height="12" rx="3.8" fill="none" stroke="#fff" stroke-opacity=".4"/><rect x="2" y="2" width="20" height="9" rx="2.5" fill="#fff"/><path d="M25 4.5v4c.8-.3 1.3-1.1 1.3-2s-.5-1.7-1.3-2Z" fill="#fff" fill-opacity=".45"/></svg>`,
  };

  // ---------- Route badges ----------
  const kinds = { "+": "sbs", L: "ltd", R: "rush" };
  const badge = (name, size = "", heart = false, extra = "") => {
    let id = name, tag = "";
    if (name.endsWith("+")) { id = name.slice(0, -1); tag = "+"; }
    else if (/ [LR]$/.test(name)) { id = name.slice(0, -2); tag = name.slice(-1); }
    const kind = extra || (tag ? kinds[tag] : "");
    return `<span class="rb ${size} ${kind || ""} ${heart ? "fav" : ""}">${id}${tag ? `<i>${tag}</i>` : ""}${size === "xs" ? "" : I.pink(size === "lg" ? 22 : 17)}</span>`;
  };
  const bars = (n) => `<span class="bars">${[0, 1, 2].map(i => `<u class="${i < n ? "on" : ""}"></u>`).join("")}</span>`;

  // ---------- Data: real stops and routes, made-up times ----------
  const nearby = [
    { stop: "1 Av / E 14 St", dir: "Uptown", walk: 1, rows: [
      { r: "M15", to: "To East Harlem 125 St", sub: "2 stops away", t: "4 min", later: "18m", crowd: 1, id: "m15" } ] },
    { stop: "E 14 St / 1 Av", dir: "Westbound", walk: 2, rows: [
      { r: "M14A+", to: "To Abingdon Sq", sub: "2 stops away · pay at the pole", t: "2 min", later: "21m", crowd: 3 },
      { r: "M14D+", to: "To Chelsea Piers 11 Av", sub: "9 stops away · pay at the pole", t: "21 min", crowd: 2, fav: true } ] },
    { stop: "E 14 St / 1 Av", dir: "Eastbound", walk: 2, rows: [
      { r: "M14D+", to: "To LES Delancey-FDR", sub: "10 stops away · pay at the pole", t: "11 min", later: "24m" } ] },
    { stop: "2 Av / E 14 St", dir: "Downtown", walk: 3, rows: [
      { r: "M15+", to: "To South Ferry", sub: "3 stops away · pay at the pole", t: "6 min", later: "14m", crowd: 2 },
      { r: "M15", to: "To South Ferry", sub: "5 stops away", t: "9 min" } ] },
    { stop: "E 14 St / Avenue A", dir: "Westbound", walk: 4, rows: [
      { r: "M14A+", to: "To Abingdon Sq", sub: "1 stop away · pay at the pole", t: "1 min", later: "20m", crowd: 3 },
      { r: "M14D+", to: "To Chelsea Piers 11 Av", sub: "8 stops away · pay at the pole", t: "20 min", crowd: 2 } ] },
  ];
  const later = ["1 Av / E 17 St", "1 Av / E 20 St", "1 Av / E 23 St", "1 Av / E 26 St", "1 Av / E 29 St", "1 Av / E 31 St",
    "1 Av / E 34 St", "1 Av / E 37 St", "1 Av / E 42 St", "1 Av / E 45 St", "1 Av / E 49 St", "1 Av / E 53 St", "1 Av / E 57 St"];
  const DEST = 8; // 1 Av / E 42 St
  const boroughs = {
    Manhattan: [
      ["Select Bus Service", ["M14A+", "M14D+", "M15+", "M23+", "M34+", "M34A+", "M60+", "M79+", "M86+"]],
      ["Limited", ["M98 L"]],
      ["Local", ["M1", "M2", "M3", "M4", "M5", "M7", "M8", "M9", "M10", "M11", "M12", "M15", "M20", "M21", "M22", "M31", "M35", "M42", "M50", "M55", "M57", "M66", "M72", "M96", "M100", "M101", "M102", "M103"]],
    ],
    Brooklyn: [
      ["Select Bus Service", ["B44+", "B46+", "B82+"]],
      ["Limited", ["B103 L"]],
      ["Local", ["B1", "B2", "B3", "B4", "B6", "B7", "B8", "B9", "B11", "B12", "B13", "B14", "B15", "B16", "B17", "B20", "B24", "B25", "B26", "B31", "B35", "B36", "B37", "B38", "B39", "B41", "B42", "B43", "B44", "B45", "B46", "B47"]],
    ],
  };
  const hearts = new Set(["M14D+", "M15"]);

  // ---------- The phone ----------
  root.innerHTML = `
    <div class="demo-fit"><div class="iphone" aria-hidden="true">
      <i class="btn a"></i><i class="btn v1"></i><i class="btn v2"></i><i class="btn p"></i>
      <div class="screen">
        <div class="status"><span class="time">9:41</span><span class="icons">${I.signal}${I.wifi}${I.battery}</span></div>
        <div class="island" data-k="island">
          <div class="c">${badge("M15", "xs")}<b data-k="islandText">4 min</b></div>
          <div class="x">${badge("M15", "")}<div class="t"><strong>1 Av / E 14 St</strong><span>To East Harlem 125 St</span></div><span class="n" data-k="islandBig">4 min</span></div>
        </div>
        <div class="app" data-k="app">
          <div class="view" data-k="nearby"><div class="scroll" data-k="nearbyScroll">
            <div class="big-title"><h3>Nearby</h3></div>
            <p class="updated">Updated <span data-k="ago">2</span>s ago</p>
            <div style="height:16px"></div>
            ${nearby.map(c => `<section class="card"><header><b>${c.stop}</b><span>${c.dir} · ${I.walk(15)}${c.walk} min</span></header>
              ${c.rows.map(r => `<div class="row" ${r.id ? `data-k="${r.id}"` : ""}>${badge(r.r, "", r.fav)}<div class="t"><b>${r.to}</b><span>${r.sub}</span></div>
                <div class="m"><b>${r.t}</b><span>${r.later || ""}${r.crowd ? bars(r.crowd) : ""}</span></div></div>`).join("")}
            </section>`).join("")}
          </div></div>

          <div class="view right hidden" data-k="countdown">
            <a class="back" data-k="back">${I.back()}</a>
            <div class="scroll"><div class="cd">
              <div class="ttl">${badge("M15", "lg")}<div><b>1 Av / E 14 St</b><span>To East Harlem 125 St · Uptown</span></div></div>
              <div class="num" data-k="num">4 min</div>
              <div class="sub" data-k="sub">2 stops away</div>
              <div class="trail">then 18m, 37m · updated <span data-k="ago2">2</span>s ago</div>
              <div class="strip">${badge("M15", "xs")}<span data-k="strip">Next bus is 2 stops away</span><small>Stops ${I.down(13)}</small></div>
              <div class="btns" data-k="btns">
                <div class="live">
                  <a class="cbtn half" data-k="wait">${I.sign(20)}<span>Wait for bus</span></a>
                  <a class="cbtn half" data-k="ride">${I.bus(20, 2.2)}<span>I'm on this bus</span></a>
                </div>
                <div class="ride">
                  <div class="rtop"><div><span>Riding to</span><strong>${later[DEST]}</strong></div><b data-k="left">9 stops</b></div>
                  <div class="pbar"><u data-k="pbar"></u></div>
                  <div class="bot"><span data-k="next">Next: ${later[0]}</span><a data-k="end">End ride</a></div>
                </div>
                <a class="cbtn">${I.walk(20)}<span>Get directions to stop</span></a>
                <a class="cbtn" data-k="fav">${I.heartOut(20)}<span>Add to Favorites</span></a>
              </div>
            </div></div>
          </div>

          <div class="view hidden" data-k="routes"><div class="scroll">
            <div class="big-title"><h3>Routes</h3></div>
            <div class="search">${I.search()}<span>Route, street or stop code</span></div>
            <div class="chips" data-k="chips">${["Brooklyn", "Queens", "Manhattan", "The Bronx", "Staten Island"].map(b => `<span data-b="${b}">${b}</span>`).join("")}</div>
            <div class="grid" data-k="grid"></div>
          </div></div>

          <div class="view hidden" data-k="favorites"><div class="scroll">
            <div class="big-title"><h3>Favorites</h3><a>Edit</a></div>
            <p class="updated">Updated 4s ago</p>
            <div class="favs" data-k="favs"></div>
          </div></div>

          <div class="tabs">
            <i class="tabpill" data-k="pill"></i>
            <span data-tab="nearby">${I.arrow(26)}Nearby</span>
            <span data-tab="routes">${I.bus(26, 2)}Routes</span>
            <span data-tab="favorites">${I.heart(26)}Favorites</span>
          </div>
        </div>

        <div class="sheet" data-k="sheet">
          <div class="grab"></div>
          <nav><a>Cancel</a>Where are you getting off?</nav>
          <ul>${later.map((s, i) => `<li data-i="${i}">${s}${I.check()}</li>`).join("")}</ul>
          <a class="go" data-k="go">Choose a stop</a>
        </div>

        <i class="finger" data-k="finger"></i>
      </div>
    </div></div>`;

  const $ = {};
  root.querySelectorAll("[data-k]").forEach(el => { $[el.dataset.k] = el; });
  const screen = root.querySelector(".screen");
  const fit = root.querySelector(".demo-fit");
  const phone = root.querySelector(".iphone");
  const tabEl = name => root.querySelector(`[data-tab="${name}"]`);
  const chip = name => root.querySelector(`[data-b="${name}"]`);

  // Actual size where it fits; smaller on a phone
  let scale = 1;
  function resize() {
    // Actual size when the window has room for it; otherwise as big as fits the width and the height
    scale = Math.max(.5, Math.min(1, root.clientWidth / 438, (innerHeight - 120) / 898));
    phone.style.transform = `translateX(${6 * scale}px) scale(${scale})`;
    fit.style.width = `${438 * scale}px`;
    fit.style.height = `${898 * scale}px`;
  }
  addEventListener("resize", resize);
  resize();

  // ---------- Clock: paused while the phone is off screen or the tab is hidden ----------
  let visible = false;
  new IntersectionObserver(([e]) => { visible = e.isIntersecting; }, { threshold: .25 }).observe(root);
  const sleep = ms => new Promise(done => {
    let last = performance.now();
    const step = now => {
      if (visible && !document.hidden) ms -= now - last;
      last = now;
      ms <= 0 ? done() : setTimeout(() => step(performance.now()), 50);
    };
    setTimeout(() => step(performance.now()), 50);
  });

  // ---------- The finger ----------
  const finger = $.finger;
  const at = (x, y) => { finger.style.left = `${x}px`; finger.style.top = `${y}px`; };
  function center(el) {
    const s = screen.getBoundingClientRect(), r = el.getBoundingClientRect();
    return [(r.left + r.width / 2 - s.left) / scale, (r.top + r.height / 2 - s.top) / scale];
  }
  async function tap(el, hold = 150) {
    const [x, y] = center(el);
    if (!finger.classList.contains("show")) { at(x + 40, y + 90); await sleep(30); finger.classList.add("show"); }
    at(x, y);
    await sleep(700);
    finger.classList.add("down"); el.classList.add("pressed");
    await sleep(hold);
    finger.classList.remove("down"); el.classList.remove("pressed");
    const ring = document.createElement("i");
    ring.className = "ripple"; ring.style.left = `${x}px`; ring.style.top = `${y}px`;
    screen.appendChild(ring); setTimeout(() => ring.remove(), 600);
    await sleep(90);
  }
  async function swipe(el, x, y, dy, to) {
    finger.classList.remove("slow");
    if (!finger.classList.contains("show")) { at(x + 30, y + 60); await sleep(30); finger.classList.add("show"); }
    at(x, y);
    await sleep(700);
    finger.classList.add("down", "slow");
    await sleep(120);
    at(x, y + dy);
    el.style.transform = `translateY(${to}px)`;
    await sleep(520);
    finger.classList.remove("down");
    await sleep(260);
    finger.classList.remove("slow");
  }
  const lift = () => finger.classList.remove("show");

  // ---------- App state ----------
  let tab = "nearby";
  function showTab(name) {
    tab = name;
    ["nearby", "routes", "favorites"].forEach(v => $[v].classList.toggle("hidden", v !== name));
    root.querySelectorAll("[data-tab]").forEach((t, i) => {
      t.classList.toggle("on", t.dataset.tab === name);
      if (t.dataset.tab === name) $.pill.style.transform = `translateX(${i * 89}px)`;
    });
  }
  function island(state) {
    $.island.classList.toggle("compact", state === "compact");
    screen.classList.toggle("live", state !== "off");
    $.island.classList.toggle("expanded", state === "expanded");
  }
  function setIsland(text, gold = false) {
    $.islandText.textContent = text; $.islandBig.textContent = text;
    $.islandText.classList.toggle("gold", gold);
  }
  function setFav(on) {
    $.m15.querySelector(".rb").classList.toggle("fav", on);
    $.countdown.querySelector(".rb.lg").classList.toggle("fav", on);
    $.fav.innerHTML = on ? `${I.heart(20)}<span>Remove from Favorites</span>` : `${I.heartOut(20)}<span>Add to Favorites</span>`;
    renderFavs(on);
  }
  function setWait(on) {
    $.wait.innerHTML = `${I.sign(20, on)}<span>${on ? "Stop waiting" : "Wait for bus"}</span>`;
  }
  function renderGrid(borough) {
    root.querySelectorAll("[data-b]").forEach(c => c.classList.toggle("on", c.dataset.b === borough));
    $.chips.style.transform = borough === "Manhattan" ? "translateX(-128px)" : "translateX(0)";
    $.grid.innerHTML = boroughs[borough].map(([h, routes]) =>
      `<h4>${h}</h4><div>${routes.map(r => badge(r, "md", hearts.has(r))).join("")}</div>`).join("");
  }
  function renderFavs(withM15) {
    const rows = [
      withM15 && { r: "M15", stop: "1 Av / E 14 St", to: "To East Harlem 125 St", t: "17 min", fav: true },
      { r: "M14D+", stop: "E 14 St / 1 Av", to: "To Chelsea Piers 11 Av", t: "20 min", crowd: 2 },
      { r: "B44+", stop: "Nostrand Av / Fulton St", to: "To Sheepshead Bay Knapp St", t: "—", sched: true },
    ].filter(Boolean);
    $.favs.innerHTML = rows.map(f => `<div class="row">${badge(f.r, "", false, f.sched ? "sched" : "")}
      <div class="t"><b>${f.stop}</b><span>${f.to}</span></div>
      <div class="m"><div><b${f.sched ? ' style="color:#8e8e93"' : ""}>${f.t}</b>${f.crowd ? `<span>${bars(f.crowd)}</span>` : ""}</div>${I.right()}</div></div>`).join("");
  }
  function setCountdown(num, sub, strip) {
    $.num.textContent = num; $.sub.textContent = sub; $.strip.textContent = strip;
  }
  function setRide(left) {
    const reached = DEST + 1 - left;
    $.left.textContent = left <= 1 ? "Get off next stop" : `${left} stops`;
    $.left.classList.toggle("gold", left <= 1);
    $.pbar.style.width = `${(reached / DEST) * 100}%`;
    $.next.textContent = `Next: ${later[Math.min(reached, DEST)]}`;
  }
  function reset() {
    showTab("nearby");
    $.countdown.classList.add("right", "hidden"); $.nearby.classList.remove("under");
    $.nearbyScroll.style.transform = "";
    island("off"); setWait(false); setFav(false); setCountdown("4 min", "2 stops away", "Next bus is 2 stops away");
    $.btns.classList.remove("riding"); setRide(DEST + 1);
    $.sheet.classList.remove("up"); $.app.classList.remove("away");
    root.querySelectorAll(".sheet li").forEach(li => li.classList.remove("sel"));
    $.go.classList.remove("on"); $.go.textContent = "Choose a stop";
    renderGrid("Manhattan");
    ago = 2;
  }

  // "Updated 2s ago", counting
  let ago = 2;
  setInterval(() => { if (visible && !document.hidden) { ago = ago >= 9 ? 1 : ago + 1; $.ago.textContent = ago; $.ago2.textContent = ago; } }, 1000);

  // ---------- The loop ----------
  async function push() {
    $.countdown.classList.remove("hidden");
    await sleep(20);
    $.countdown.classList.remove("right"); $.nearby.classList.add("under");
    await sleep(550);
  }
  async function pop() {
    $.countdown.classList.add("right"); $.nearby.classList.remove("under");
    await sleep(520);
    $.countdown.classList.add("hidden");
  }

  async function loop() {
    for (;;) {
      reset();
      $.app.classList.remove("blank");
      await sleep(1800);

      // Nearby: a look down the list, then back to the M15
      await swipe($.nearbyScroll, 250, 640, -260, -300);
      await sleep(900);
      await swipe($.nearbyScroll, 250, 360, 260, 0);
      await sleep(500);
      await tap($.m15);
      await push();
      await sleep(900);

      // Wait for bus: the Live Activity opens in the Dynamic Island, then tucks in
      await tap($.wait);
      setWait(true);
      island("expanded");
      await sleep(2000);
      island("compact");
      await sleep(700);

      // A favorite, with its heart
      await tap($.fav);
      setFav(true);
      await sleep(900);
      lift();

      // The bus comes
      const steps = [["3 min", "1 stop away", "Next bus is 1 stop away"], ["2 min", "1 stop away", "Next bus is 1 stop away"],
        ["1 min", "Approaching", "Next bus is approaching"], ["Now", "At the stop", "Next bus is at your stop"]];
      for (const [n, s, st] of steps) { await sleep(1000); setCountdown(n, s, st); setIsland(n === "Now" ? "Now" : n); }
      await sleep(1200);

      // I'm on this bus: pick where you're getting off
      await tap($.ride);
      $.sheet.classList.add("up"); $.app.classList.add("away"); island("off");
      await sleep(800);
      const li = root.querySelector(`.sheet li[data-i="${DEST}"]`);
      await tap(li);
      li.classList.add("sel"); $.go.classList.add("on"); $.go.textContent = `Ride to ${later[DEST]}`;
      await sleep(500);
      await tap($.go);
      $.sheet.classList.remove("up"); $.app.classList.remove("away");
      $.btns.classList.add("riding"); setWait(false);
      await sleep(350);
      lift();
      setIsland(`${DEST + 1} stops`); island("compact");
      await sleep(900);

      // Riding: the stops count down, and the one before yours turns gold
      for (let left = DEST; left >= 1; left--) {
        await sleep(left <= 2 ? 1100 : 700);
        setRide(left);
        setIsland(left <= 1 ? "Next" : `${left} stops`, left <= 1);
      }
      await sleep(2000);
      await tap($.end);
      $.btns.classList.remove("riding"); island("off"); setIsland("17 min");
      await sleep(900);

      // Back, then Routes and Favorites
      await tap($.back);
      await pop();
      await sleep(700);
      await tap(tabEl("routes"));
      showTab("routes");
      await sleep(1500);
      await tap(chip("Brooklyn"));
      $.grid.style.opacity = 0; await sleep(150); renderGrid("Brooklyn"); $.grid.style.opacity = 1;
      await sleep(1700);
      await tap(tabEl("favorites"));
      showTab("favorites");
      $.favs.firstElementChild.classList.add("new");
      await sleep(600);
      lift();
      await sleep(2600);

      // And around again
      $.app.classList.add("blank");
      await sleep(500);
    }
  }

  reset();
  if (!calm) loop();
})();
