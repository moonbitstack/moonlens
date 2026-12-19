// moonlens site shell: colour scheme, four-state theme, timezone, language,
// selection guards and terminal conveniences. Shared by every page.
(function () {
  const root = document.documentElement;
  const THEME_KEY = "moonlens_theme";
  const TZ_KEY = "moonlens_timezone";
  const LANG_KEY = "moonlens_language";
  const SCHEME_KEY = "moonlens_dark_scheme";
  const LOGO_KEY = "moonlens_logo_variant";
  const DARK_SCHEMES = ["cmd", "powershell", "phosphor"];
  const FALLBACK_ZONES = [
    "UTC", "Asia/Shanghai", "Asia/Tokyo", "Asia/Singapore", "Asia/Kolkata",
    "Europe/London", "Europe/Berlin", "Europe/Paris", "America/New_York",
    "America/Chicago", "America/Los_Angeles", "Australia/Sydney"
  ];

  function store(key, value) {
    try {
      if (value === undefined) return sessionStorage.getItem(key);
      sessionStorage.setItem(key, value);
    } catch (_) {
      return null;
    }
    return value;
  }

  function browserZone() {
    try {
      return Intl.DateTimeFormat().resolvedOptions().timeZone || "UTC";
    } catch (_) {
      return "UTC";
    }
  }

  function hourIn(zone) {
    try {
      const parts = new Intl.DateTimeFormat("en-GB", {
        hour: "numeric",
        hour12: false,
        timeZone: zone
      }).formatToParts(new Date());
      const hour = parts.find((part) => part.type === "hour");
      return hour ? Number(hour.value) % 24 : new Date().getHours();
    } catch (_) {
      return new Date().getHours();
    }
  }

  function resolveTheme(mode, zone) {
    if (mode === "light" || mode === "dark") return mode;
    if (mode === "scheduled") {
      const hour = hourIn(zone);
      return hour >= 7 && hour < 19 ? "light" : "dark";
    }
    return matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light";
  }

  function detectLang() {
    const saved = store(LANG_KEY);
    if (saved === "zh" || saved === "en") return saved;
    const first = String(
      (navigator.languages && navigator.languages[0]) || navigator.language || ""
    ).toLowerCase();
    return first.startsWith("zh") ? "zh" : "en";
  }

  let darkScheme = store(SCHEME_KEY);
  if (!DARK_SCHEMES.includes(darkScheme)) darkScheme = "phosphor";
  let themeMode = store(THEME_KEY) || "system";
  if (!["system", "light", "dark", "scheduled"].includes(themeMode)) themeMode = "system";
  let lang = detectLang();
  let zone = store(TZ_KEY) || browserZone();

  const MODE_WORDS = {
    system: ["AUTO", "自动"],
    light: ["DAY", "日光"],
    dark: ["NIGHT", "夜间"],
    scheduled: ["CLOCK", "时钟"]
  };

  function paintTheme(persistMode) {
    if (persistMode) store(THEME_KEY, themeMode);
    const resolved = resolveTheme(themeMode, zone);
    const palette = resolved === "light" ? "paper" : darkScheme;
    root.dataset.themeMode = themeMode;
    root.dataset.resolvedTheme = resolved;
    root.dataset.scheme = palette;
    document.querySelectorAll(".scheme").forEach((btn) => {
      const on = btn.dataset.scheme === palette;
      btn.classList.toggle("active", on);
      btn.setAttribute("aria-pressed", on ? "true" : "false");
    });
    document.querySelectorAll("[data-theme-opt]").forEach((btn) => {
      btn.setAttribute("aria-pressed", btn.dataset.themeOpt === themeMode ? "true" : "false");
    });
    const label = document.getElementById("mode-label");
    if (label) label.textContent = (MODE_WORDS[themeMode] || MODE_WORDS.system)[lang === "zh" ? 1 : 0];
    const picker = document.getElementById("tz-picker");
    if (picker && picker.value !== zone) picker.value = zone;
    paintModeNote(resolved);
    window.dispatchEvent(new CustomEvent("moonlens-theme", { detail: { resolved, palette, zone } }));
  }

  function paintModeNote(resolved) {
    const note = document.getElementById("mode-note");
    if (!note) return;
    let clock = "--:--";
    try {
      const parts = new Intl.DateTimeFormat("en-GB", {
        hour: "2-digit",
        minute: "2-digit",
        hour12: false,
        timeZone: zone
      }).formatToParts(new Date());
      const h = parts.find((p) => p.type === "hour");
      const m = parts.find((p) => p.type === "minute");
      if (h && m) clock = h.value + ":" + m.value;
    } catch (_) {}
    if (lang === "zh") {
      note.textContent = "时区 " + zone + " · 当地 " + clock + " · 07:00–19:00 为日光纸色，当前解析为" + (resolved === "light" ? "浅色" : "深色");
    } else {
      note.textContent = "Zone " + zone + " · local " + clock + " · 07:00–19:00 is paper light, now resolved " + resolved;
    }
  }

  function paintLang(persist) {
    if (persist) store(LANG_KEY, lang);
    root.dataset.lang = lang;
    root.lang = lang === "zh" ? "zh-CN" : "en";
    document.querySelectorAll("[data-en][data-zh]").forEach((node) => {
      node.textContent = lang === "zh" ? node.dataset.zh : node.dataset.en;
    });
    document.querySelectorAll("[data-placeholder-en][data-placeholder-zh]").forEach((node) => {
      node.setAttribute("placeholder", lang === "zh" ? node.dataset.placeholderZh : node.dataset.placeholderEn);
    });
    document.querySelectorAll("[data-aria-en][data-aria-zh]").forEach((node) => {
      node.setAttribute("aria-label", lang === "zh" ? node.dataset.ariaZh : node.dataset.ariaEn);
    });
    const button = document.getElementById("lang-toggle");
    if (button) {
      button.textContent = lang === "zh" ? "EN" : "中文";
      button.setAttribute("aria-label", lang === "zh" ? "Switch to English" : "切换到中文");
    }
    paintTheme(false);
    window.dispatchEvent(new CustomEvent("moonlens-lang", { detail: { lang } }));
  }

  // Easter egg: candidate B and candidate C each appear on a 2% roll, held for
  // the browser session so navigation keeps the same mark. ?logo=a|b|c forces one
  // for testing without consuming the roll.
  function pickLogoVariant() {
    const forced = new URLSearchParams(location.search).get("logo");
    if (forced === "a" || forced === "b" || forced === "c") return forced;
    const saved = store(LOGO_KEY);
    if (saved === "a" || saved === "b" || saved === "c") return saved;
    const roll = Math.random();
    const variant = roll < 0.02 ? "b" : roll < 0.04 ? "c" : "a";
    store(LOGO_KEY, variant);
    return variant;
  }

  function paintLogo(variant) {
    root.dataset.logo = variant;
    if (variant === "a") return;
    const file = variant === "b" ? "./assets/logo-b.svg" : "./assets/logo-c.svg";
    document.querySelectorAll(".app-mark img").forEach((img) => {
      img.setAttribute("src", file);
    });
    document.querySelectorAll('link[rel="icon"]').forEach((link) => {
      link.setAttribute("href", file);
    });
  }

  function fillZones() {
    const picker = document.getElementById("tz-picker");
    if (!picker) return;
    let zones = [];
    try {
      if (typeof Intl.supportedValuesOf === "function") zones = Intl.supportedValuesOf("timeZone");
    } catch (_) {}
    if (!zones.length) zones = FALLBACK_ZONES.slice();
    for (const extra of [browserZone(), zone, "UTC"]) {
      if (!zones.includes(extra)) zones.unshift(extra);
    }
    picker.textContent = "";
    zones.forEach((name) => {
      const option = document.createElement("option");
      option.value = name;
      option.textContent = name;
      picker.appendChild(option);
    });
    picker.value = zone;
  }

  function initShell() {
    // scheme buttons
    document.querySelectorAll(".scheme").forEach((btn) => {
      btn.addEventListener("click", () => {
        const picked = btn.dataset.scheme;
        if (picked === "paper") {
          themeMode = "light";
        } else if (DARK_SCHEMES.includes(picked)) {
          darkScheme = picked;
          store(SCHEME_KEY, darkScheme);
          themeMode = "dark";
        }
        paintTheme(true);
      });
    });

    // mode popover
    const toggle = document.getElementById("mode-toggle");
    const pop = document.getElementById("theme-pop");
    if (toggle && pop) {
      toggle.addEventListener("click", (event) => {
        event.stopPropagation();
        const open = pop.classList.toggle("open");
        toggle.setAttribute("aria-expanded", open ? "true" : "false");
      });
      pop.addEventListener("click", (event) => event.stopPropagation());
      document.addEventListener("click", () => {
        pop.classList.remove("open");
        toggle.setAttribute("aria-expanded", "false");
      });
      document.addEventListener("keydown", (event) => {
        if (event.key === "Escape") {
          pop.classList.remove("open");
          toggle.setAttribute("aria-expanded", "false");
        }
      });
    }
    document.querySelectorAll("[data-theme-opt]").forEach((btn) => {
      btn.addEventListener("click", () => {
        themeMode = btn.dataset.themeOpt;
        paintTheme(true);
        if (pop) pop.classList.remove("open");
        if (toggle) toggle.setAttribute("aria-expanded", "false");
      });
    });
    fillZones();
    const picker = document.getElementById("tz-picker");
    if (picker) {
      picker.addEventListener("change", () => {
        zone = picker.value;
        store(TZ_KEY, zone);
        paintTheme(false);
      });
    }

    // language
    const langButton = document.getElementById("lang-toggle");
    if (langButton) {
      langButton.addEventListener("click", () => {
        lang = lang === "zh" ? "en" : "zh";
        paintLang(true);
      });
    }

    // react to system preference changes in system mode
    const media = matchMedia("(prefers-color-scheme: dark)");
    const onMedia = () => {
      if (themeMode === "system") paintTheme(false);
    };
    if (typeof media.addEventListener === "function") {
      media.addEventListener("change", onMedia);
    } else if (typeof media.addListener === "function") {
      media.addListener(onMedia);
    }
    // keep scheduled mode in step with the clock
    setInterval(() => {
      if (themeMode === "scheduled") paintTheme(false);
      else paintModeNote(resolveTheme(themeMode, zone));
    }, 30000);

    // scroll spy for guide/API sidebars
    const links = Array.from(document.querySelectorAll(".toc a[href^='#'], .api-index a[href^='#']"));
    if (links.length && "IntersectionObserver" in window) {
      const targets = links.map((a) => document.querySelector(a.getAttribute("href"))).filter(Boolean);
      const observer = new IntersectionObserver((entries) => {
        entries.forEach((entry) => {
          if (!entry.isIntersecting) return;
          links.forEach((a) => {
            a.classList.toggle("active", a.getAttribute("href") === "#" + entry.target.id);
          });
        });
      }, { rootMargin: "-18% 0px -68% 0px", threshold: 0 });
      targets.forEach((t) => observer.observe(t));
    }

    // selection and drag guards
    document.addEventListener("dragstart", (event) => event.preventDefault());
    document.addEventListener("keydown", (event) => {
      if (!(event.ctrlKey || event.metaKey) || event.altKey || event.shiftKey) return;
      if (String(event.key).toLowerCase() !== "a") return;
      const target = event.target;
      const inField = target && target.closest && target.closest("input, textarea, select, [contenteditable='true']");
      if (inField) return;
      event.preventDefault();
      const pre = target && target.closest && target.closest("pre, code");
      if (pre) {
        const range = document.createRange();
        range.selectNodeContents(pre);
        const selection = window.getSelection();
        if (selection) {
          selection.removeAllRanges();
          selection.addRange(range);
        }
      }
    });

    paintLogo(pickLogoVariant());
    paintLang(false);
    paintTheme(false);
  }

  if (document.readyState === "loading") {
    // paint early to avoid a palette flash before the body exists
    root.dataset.scheme = resolveTheme(themeMode, zone) === "light" ? "paper" : darkScheme;
    root.dataset.lang = lang;
    document.addEventListener("DOMContentLoaded", initShell);
  } else {
    initShell();
  }
})();
