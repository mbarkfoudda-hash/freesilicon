/**
 * FREESILICON - site config
 * --------------------------------------------------
 * EDIT THIS SECTION when you publish on GitHub.
 */
const SITE_CONFIG = {
  githubUsername: "YOUR_GITHUB_USERNAME", // <-- بدل هادي ب username ديالك فـ GitHub
  repoName: "freesilicon",                  // <-- اسم الريبو لي غادي تحط فيه الموقع
  author: "mbark foudda"
};

/**
 * Add your apps here.
 * - downloadUrl: direct .zip/.dmg link (GitHub Releases is best)
 * - repoUrl: source code repo (or same repo)
 * - tags: used for filtering + display
 */
const APPS = [
  {
    name: "CamOps",
    version: "v1.2",
    platform: "macOS 13+",
    arch: "Apple Silicon (arm64)",
    category: ["utility", "network", "camera"],
    badge: "NEW",
    featured: true,
    icon: "camera",
    description: "IP camera operations toolkit for Mac. Scan your local network, find devices, pick or enter camera IP manually, test ports, auto-detect RTSP paths, and open streams with ffplay/VLC. Includes snapshot and a built-in terminal/log.",
    tags: ["RTSP", "ONVIF", "ffplay", "Scanner", "Network"],
    // Local download works now. After GitHub release, you can switch to the release URL.
    downloadUrl: "./downloads/CamOps-macOS-arm64.zip",
    repoUrl: "https://github.com/YOUR_GITHUB_USERNAME/camops",
    releaseUrl: "https://github.com/YOUR_GITHUB_USERNAME/camops/releases/latest",
    size: "240 KB",
    updated: "2026"
  }
  // زيد app جديد هنا (copy/paste هاد البلوك)
];

/* ----------------- rendering ----------------- */
function iconSvg(type) {
  if (type === "camera") {
    return `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
      <path d="M14.5 4h-5L7 7H4a2 2 0 0 0-2 2v8a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2V9a2 2 0 0 0-2-2h-3l-2.5-3z"/>
      <circle cx="12" cy="13" r="3.2"/>
    </svg>`;
  }
  return `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" aria-hidden="true"><rect x="3" y="4" width="18" height="16" rx="2"/><path d="M7 8h10M7 12h6"/></svg>`;
}

function esc(str) {
  return String(str)
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;");
}

function renderApps(filter = "all") {
  const grid = document.getElementById("appsGrid");
  const items = APPS.filter(app => filter === "all" ? true : app.category.includes(filter));

  if (!items.length) {
    grid.innerHTML = `<div class="app-card"><h3 class="app-name">No apps in this category</h3><p class="app-desc">More apps coming soon.</p></div>`;
    return;
  }

  grid.innerHTML = items.map(app => {
    const download = app.downloadUrl || "#";
    const repo = app.repoUrl || "#";
    const tags = (app.tags || []).map(t => `<span class="tag">${esc(t)}</span>`).join("");
    const badge = app.badge ? `<span class="badge badge-red">${esc(app.badge)}</span>` : "";
    const feat = app.featured ? "featured" : "";

    return `
      <article class="app-card ${feat}" data-category="${esc(app.category.join(" "))}">
        <div class="card-top">
          <div class="app-icon">${iconSvg(app.icon)}</div>
          <div class="card-badges">
            ${badge}
            <span class="badge badge-green">${esc(app.arch || "Apple Silicon")}</span>
          </div>
        </div>

        <h3 class="app-name">${esc(app.name)}</h3>
        <div class="app-meta">
          <span>${esc(app.version)}</span>
          <span>${esc(app.platform)}</span>
          <span>${esc(app.size || "")}</span>
        </div>

        <p class="app-desc">${esc(app.description)}</p>

        <div class="app-tags">${tags}</div>

        <div class="card-actions">
          <a class="btn btn-download" href="${esc(download)}" target="_blank" rel="noopener">
            <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" aria-hidden="true"><path d="M12 3v12"/><path d="m7 11 5 5 5-5"/><path d="M5 19h14"/></svg>
            Download for Mac
          </a>
          <div class="btn-row">
            <a class="btn btn-ghost" href="${esc(repo)}" target="_blank" rel="noopener">GitHub</a>
            <a class="btn btn-ghost" href="${esc(app.releaseUrl || repo)}" target="_blank" rel="noopener">Releases</a>
          </div>
        </div>

        <div class="card-foot">
          <span>by ${esc(SITE_CONFIG.author)}</span>
          <span>${esc(app.updated || "")}</span>
        </div>
      </article>
    `;
  }).join("");
}

/* ----------------- interactions ----------------- */
function setupFilters() {
  const chips = document.querySelectorAll(".chip[data-filter]");
  chips.forEach(chip => {
    chip.addEventListener("click", () => {
      chips.forEach(c => c.classList.remove("active"));
      chip.classList.add("active");
      renderApps(chip.dataset.filter);
    });
  });
}

function setupCopy() {
  document.querySelectorAll(".copy-btn[data-copy]").forEach(btn => {
    btn.addEventListener("click", async () => {
      const text = btn.getAttribute("data-copy").replaceAll("\\n", "\n");
      try {
        await navigator.clipboard.writeText(text);
        const old = btn.textContent;
        btn.textContent = "Copied";
        setTimeout(() => (btn.textContent = old), 1200);
      } catch (e) {
        // fallback
        const ta = document.createElement("textarea");
        ta.value = text; document.body.appendChild(ta); ta.select(); document.execCommand("copy"); ta.remove();
        btn.textContent = "Copied";
        setTimeout(() => (btn.textContent = "Copy"), 1200);
      }
    });
  });
}

function setupMenu() {
  const btn = document.getElementById("menuToggle");
  const links = document.querySelector(".nav-links");
  if (!btn || !links) return;
  btn.addEventListener("click", () => links.classList.toggle("open"));
  links.querySelectorAll("a").forEach(a => a.addEventListener("click", () => links.classList.remove("open")));
}

function applyConfig() {
  const profile = `https://github.com/${SITE_CONFIG.githubUsername}`;
  ["githubProfileLink", "githubProfileLink2", "githubProfileLink3"].forEach(id => {
    const el = document.getElementById(id);
    if (el) el.href = profile;
  });
  document.getElementById("statApps").textContent = String(APPS.length);
  document.getElementById("year").textContent = String(new Date().getFullYear());
}

applyConfig();
renderApps("all");
setupFilters();
setupCopy();
setupMenu();
