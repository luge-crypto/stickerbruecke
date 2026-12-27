// Läuft in der TikTok-Webansicht und meldet jede Sticker-Adresse, die die Seite lädt.
// Es wird nichts verschickt: Die Adressen gehen nur an die App.
(() => {
  if (window.__sammler) return;

  const gemeldet = new Set();
  const KEIN_BILD = /\.(js|mjs|css|json|svg|ico|woff2?|map|html?)$/i;
  const OBERFLAECHE = /(^|\.)ttwstatic\.com$/i; // Symbole der TikTok-Seite selbst

  const senden = (nachricht) => {
    try { window.webkit.messageHandlers.sticker.postMessage(nachricht); } catch (_) { /* ohne App */ }
  };

  const adresse = (text) => {
    try {
      const url = new URL(text, location.href);
      return url.protocol === "https:" ? url : null;
    } catch (_) { return null; }
  };

  // TikTok liefert dasselbe Bild in mehreren Größen, der Teil vor "~" bleibt gleich.
  const schluessel = (url) => url.pathname.split("~")[0];

  const istSticker = (url) =>
    /sticker/i.test(url.hostname + url.pathname) &&
    !KEIN_BILD.test(url.pathname) &&
    !OBERFLAECHE.test(url.hostname);

  const melden = (texte, erzwingen = false) => {
    const neu = [];
    for (const text of texte) {
      const url = text && adresse(text);
      if (!url || !(erzwingen || istSticker(url))) continue;
      const id = schluessel(url);
      if (gemeldet.has(id)) continue;
      gemeldet.add(id);
      neu.push({ id, url: url.href });
    }
    if (neu.length) senden({ typ: "funde", funde: neu });
    return neu.length;
  };

  const adressenVon = (el) => {
    const liste = [];
    if (el.currentSrc) liste.push(el.currentSrc);
    for (const name of ["src", "data-src", "poster"]) {
      const wert = el.getAttribute && el.getAttribute(name);
      if (wert) liste.push(wert);
    }
    const srcset = el.getAttribute && el.getAttribute("srcset");
    if (srcset) for (const teil of srcset.split(/,\s+/)) liste.push(teil.trim().split(/\s+/)[0]);
    const hintergrund = el.style && el.style.backgroundImage;
    const treffer = hintergrund && hintergrund.match(/url\(["']?(.*?)["']?\)/);
    if (treffer) liste.push(treffer[1]);
    return liste;
  };

  const AUSWAHL = "img, video, source, [style*='background']";
  const durchsuchen = (wurzel) => {
    const elemente = wurzel.querySelectorAll ? [...wurzel.querySelectorAll(AUSWAHL)] : [];
    if (wurzel.matches && wurzel.matches(AUSWAHL)) elemente.push(wurzel);
    melden(elemente.flatMap(adressenVon));
  };

  // Weg 1: alles, was die Seite über das Netz lädt. Unabhängig vom Seitenaufbau.
  try {
    new PerformanceObserver((liste) => melden(liste.getEntries().map((e) => e.name)))
      .observe({ type: "resource", buffered: true });
  } catch (_) { /* Weg 2 reicht */ }

  // Weg 2: Bilder im Seitenaufbau, auch solche aus dem Zwischenspeicher.
  const beobachten = () => {
    durchsuchen(document);
    new MutationObserver((aenderungen) => {
      for (const a of aenderungen) {
        if (a.type === "attributes") melden(adressenVon(a.target));
        for (const knoten of a.addedNodes) if (knoten.nodeType === 1) durchsuchen(knoten);
      }
    }).observe(document.documentElement, {
      childList: true, subtree: true, attributes: true, attributeFilter: ["src", "srcset", "style"],
    });
  };
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", beobachten);
  else beobachten();

  // MARK: Seitenbreite

  // Die Desktop-Seite passt nicht auf 400 Punkte. Mit fester Breite verkleinert iOS sie,
  // hineinzoomen geht mit zwei Fingern. Die Anmeldung bleibt größer, damit man sie lesen kann.
  const breiteSetzen = () => {
    if (!document.head) return;
    let meta = document.querySelector("meta[name=viewport]");
    if (!meta) {
      meta = document.createElement("meta");
      meta.name = "viewport";
      document.head.append(meta);
    }
    const soll = "width=" + (location.pathname.startsWith("/login") ? 600 : 1024);
    if (meta.content !== soll) meta.content = soll;
  };
  document.addEventListener("DOMContentLoaded", breiteSetzen);
  setInterval(breiteSetzen, 800); // TikTok wechselt Seiten ohne neu zu laden

  // MARK: Hochscrollen

  const scrollbar = (el) => {
    if (el.scrollHeight <= el.clientHeight + 40) return false;
    return /auto|scroll|overlay/.test(getComputedStyle(el).overflowY);
  };

  // Der Nachrichtenbereich ist der scrollbare Kasten um einen sichtbaren Sticker.
  // Ohne sichtbaren Sticker: der größte scrollbare Kasten der Seite.
  const nachrichtenbereich = () => {
    for (const el of document.querySelectorAll(AUSWAHL)) {
      const passt = adressenVon(el).some((t) => { const u = adresse(t); return u && istSticker(u); });
      if (!passt) continue;
      for (let eltern = el.parentElement; eltern; eltern = eltern.parentElement) {
        if (scrollbar(eltern)) return eltern;
      }
    }
    return [...document.querySelectorAll("div, main, section, ul")]
      .filter(scrollbar)
      .sort((a, b) => b.clientWidth * b.clientHeight - a.clientWidth * a.clientHeight)[0] || null;
  };

  const warten = (ms) => new Promise((fertig) => setTimeout(fertig, ms));
  let laeuft = false;

  const start = async () => {
    if (laeuft) return;
    laeuft = true;
    durchsuchen(document);
    const kasten = nachrichtenbereich();
    if (!kasten) {
      laeuft = false;
      senden({ typ: "ende", grund: "kein_chat" });
      return;
    }
    let ohneFortschritt = 0;
    while (laeuft && ohneFortschritt < 4) {
      const vorher = kasten.scrollTop;
      const hoehe = kasten.scrollHeight;
      kasten.scrollBy(0, -Math.max(200, kasten.clientHeight * 0.8));
      await warten(ohneFortschritt ? 900 : 450);
      durchsuchen(kasten);
      const bewegt = Math.abs(kasten.scrollTop - vorher) > 2 || kasten.scrollHeight !== hoehe;
      ohneFortschritt = bewegt ? 0 : ohneFortschritt + 1;
    }
    const grund = laeuft ? "fertig" : "gestoppt";
    laeuft = false;
    senden({ typ: "ende", grund });
  };

  // MARK: Antippen, falls TikTok die Adressen einmal umbenennt

  let antippen = false;
  const base64 = async (url) => {
    const blob = await (await fetch(url)).blob();
    return new Promise((fertig, fehler) => {
      const leser = new FileReader();
      leser.onload = () => fertig(String(leser.result).split(",")[1] || "");
      leser.onerror = fehler;
      leser.readAsDataURL(blob);
    });
  };

  document.addEventListener("click", async (ereignis) => {
    if (!antippen) return;
    ereignis.preventDefault();
    ereignis.stopImmediatePropagation();
    for (const el of document.elementsFromPoint(ereignis.clientX, ereignis.clientY)) {
      for (const text of adressenVon(el)) {
        if (/^(blob|data):/.test(text)) {
          try { senden({ typ: "daten", id: text.slice(0, 200), base64: await base64(text) }); }
          catch (_) { senden({ typ: "ende", grund: "nicht_lesbar" }); }
          return;
        }
        if (adresse(text)) {
          if (!melden([text], true)) senden({ typ: "ende", grund: "schon_da" });
          return;
        }
      }
    }
    senden({ typ: "ende", grund: "kein_bild" });
  }, true);

  window.__sammler = {
    start,
    stopp: () => { laeuft = false; },
    antippen: (an) => { antippen = !!an; },
    leeren: () => { gemeldet.clear(); durchsuchen(document); },
  };
})();
