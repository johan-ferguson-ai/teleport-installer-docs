"use strict";

const one = selector => document.querySelector(selector);
const all = selector => Array.from(document.querySelectorAll(selector));
const pages = all("article").map(article => {
  const link = one('nav a[href="#' + article.id + '"]');
  return {
    id: article.id, title: link.textContent, icon: link.querySelector("svg"),
    link, article, words: article.textContent.toLowerCase()
  };
});
const roles = new Map([
  ["security", ["Prepare a dedicated host for certificates, key protection and private DNS.", "Key recovery owner identified"]],
  ["application", ["Prepare a Kubernetes host for applications, routing and monitoring.", "Image registry access reviewed"]],
  ["load", ["Prepare an isolated host for controlled performance tests.", "Test scope and limits approved"]]
]);
let role = "security";
const checklist = new Map();
const search = one("#query");
const results = one("#results");
const drawer = one("#navigation");
const menu = one(".menu");
const compact = window.matchMedia("(max-width: 759px)");
const main = one("main");

function announce(text) {
  one("#feedback").textContent = text;
}
function setDrawer(open) {
  drawer.classList.toggle("open", open);
  menu.setAttribute("aria-expanded", String(open));
  menu.querySelector("use").setAttribute("href", open ? "#i-close" : "#i-menu");
  one(".shade").hidden = !open;
  main.inert = open;
  if (open) drawer.querySelector("[aria-current]").focus();
}
menu.addEventListener("click", () => setDrawer(!drawer.classList.contains("open")));
one(".shade").addEventListener("click", () => setDrawer(false));
compact.addEventListener("change", () => setDrawer(false));
document.addEventListener("focusin", event => {
  if (drawer.classList.contains("open") && !drawer.contains(event.target) && event.target !== menu)
    setDrawer(false);
  if (!one(".search").contains(event.target)) closeResults();
});

function refreshChecks() {
  const items = checklist.get(role);
  const count = items.size;
  one("#count").textContent = count + " of 4";
  one("progress").value = count;
  one("#clear").hidden = !count;
}
function changeRole(value) {
  if (!roles.has(value)) value = "security";
  role = value;
  if (!checklist.has(role)) checklist.set(role, new Set());
  const items = checklist.get(role);
  const [note, extra] = roles.get(role);
  one('input[value="' + role + '"]').checked = true;
  one("#role-note").textContent = note;
  one("#role-link").href = "#" + role;
  const steps = ["SSH host key verified", "Recovery console tested", "Second admin login confirmed", extra];
  one("#checks").replaceChildren(...steps.map((item, index) => {
    const label = document.createElement("label");
    const input = document.createElement("input");
    input.type = "checkbox";
    input.checked = items.has(index);
    input.addEventListener("change", () => {
      if (input.checked) items.add(index);
      else items.delete(index);
      refreshChecks();
      announce(one("#count").textContent + " confirmed");
    });
    label.append(input, document.createTextNode(item));
    return label;
  }));
  refreshChecks();
}
one("#clear").addEventListener("click", () => {
  checklist.get(role).clear();
  changeRole(role);
  one("#checks input").focus();
  announce("Checklist cleared");
});
function route(moveFocus = true) {
  const [id, query] = location.hash.slice(1).split("?");
  const current = pages.find(page => page.id === id) || pages[0];
  const chosen = new URLSearchParams(query).get("role");
  changeRole(roles.has(current.id) ? current.id : roles.has(chosen) ? chosen : "security");
  setDrawer(false);
  closeResults();
  for (const page of pages) {
    page.article.hidden = current !== page;
    if (current === page) page.link.setAttribute("aria-current", "page");
    else page.link.removeAttribute("aria-current");
  }
  one("h1 svg").replaceWith(current.icon.cloneNode(true));
  one("h1 span").textContent = current.title;
  one("#location").textContent = current.title;
  document.title = current.title + " · Teleport Installer";
  if (moveFocus) main.focus({preventScroll:true});
  window.scrollTo(0, 0);
}
function navigate(href) {
  const [id, query] = href.slice(1).split("?");
  let dest = roles.has(id) ? id : !query && role !== "security" ? id + "?role=" + role : href.slice(1);
  if (location.hash === "#" + dest) route();
  else location.hash = dest;
}
document.addEventListener("click", event => {
  const link = event.target.closest('a[href^="#"]');
  if (!link || event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) return;
  event.preventDefault();
  if (link.classList.contains("skip")) {
    main.focus();
    return;
  }
  navigate(link.getAttribute("href"));
});
all('input[name="role"]').forEach(input => input.addEventListener("change", () => {
  changeRole(input.value);
  history.pushState(null, "", "#start?role=" + role);
  announce(one("#role-note").textContent);
}));
window.addEventListener("hashchange", () => route());

let hits = [];
let selected = 0;
function closeResults() {
  results.hidden = true;
  search.setAttribute("aria-expanded", "false");
  search.removeAttribute("aria-activedescendant");
}
function highlight() {
  Array.from(results.children).forEach((entry, i) => {
    if (entry.role === "option") entry.setAttribute("aria-selected", String(i === selected));
  });
  if (hits.length) {
    search.setAttribute("aria-activedescendant", "hit-" + selected);
    results.children[selected].scrollIntoView({block:"nearest"});
  } else search.removeAttribute("aria-activedescendant");
}
function choose(index) {
  const hit = hits[index];
  if (!hit) return;
  search.value = "";
  closeResults();
  navigate("#" + hit.id);
}
function renderResults() {
  const query = search.value.trim().toLowerCase();
  const words = query.split(/\s+/);
  hits = pages.filter(p => words.every(w => (p.title.toLowerCase()+" "+p.words).includes(w)))
    .sort((a,b) => Number(b.title.toLowerCase().includes(query)) - Number(a.title.toLowerCase().includes(query)));
  selected = 0;
  results.replaceChildren(...hits.map((hit,index) => {
    const item = document.createElement("div");
    item.id = "hit-" + index;
    item.setAttribute("role","option");
    item.append(hit.icon.cloneNode(true),document.createTextNode(hit.title));
    item.addEventListener("mousedown", event => event.preventDefault());
    item.addEventListener("click", () => choose(index));
    return item;
  }));
  if (!hits.length) {
    const message = document.createElement("p");
    message.textContent = "No matching guides";
    results.append(message);
    announce(message.textContent);
  }
  results.hidden = false;
  search.setAttribute("aria-expanded","true");
  highlight();
}
search.addEventListener("input",renderResults);
search.addEventListener("focus",renderResults);
search.addEventListener("click",renderResults);
document.addEventListener("click", event => {
  if (!one(".search").contains(event.target)) closeResults();
});
document.addEventListener("keydown", event => {
  if (event.key === "Escape") {
    if (drawer.classList.contains("open")) {
      setDrawer(false);
      menu.focus();
    }
    if (!results.hidden) {
      event.preventDefault();
      closeResults();
      search.blur();
    }
  } else if (event.key === "/" && event.target !== search && !event.ctrlKey && !event.metaKey) {
    event.preventDefault();
    search.focus();
    search.select();
  } else if (event.target === search && ["ArrowUp","ArrowDown"].includes(event.key)) {
    event.preventDefault();
    if (results.hidden) renderResults();
    else if (hits.length) selected = (selected + hits.length + (event.key === "ArrowUp" ? -1 : 1)) % hits.length;
    highlight();
  } else if (event.target === search && event.key === "Enter" && !results.hidden) {
    event.preventDefault();
    choose(selected);
  }
});
const timers = new WeakMap();
async function copy(button, value) {
  const label = button.querySelector("span");
  button.dataset.label ||= label.textContent;
  const icon = button.querySelector("use");
  button.dataset.icon ||= icon.getAttribute("href");
  try {
    await navigator.clipboard.writeText(value);
    label.textContent = "Copied";
    icon.setAttribute("href","#i-tick");
    announce("Copied to clipboard");
  } catch {
    const code = button.closest(".command")?.querySelector("code");
    if (code) {
      const range = document.createRange();
      range.selectNodeContents(code);
      window.getSelection().removeAllRanges();
      window.getSelection().addRange(range);
    }
    const notice = one("#feedback");
    notice.className = "toast";
    announce(code ? "Command selected. Copy it from your browser." : "Copy the link from your address bar.");
    setTimeout(() => notice.className = "sr", 4500);
  }
  clearTimeout(timers.get(button));
  timers.set(button,setTimeout(() => {
    label.textContent = button.dataset.label;
    icon.setAttribute("href",button.dataset.icon);
  },1700));
}
all(".copy").forEach(button => button.addEventListener("click",
  () => copy(button, button.closest(".command").querySelector("code").textContent)));
one("#permalink").addEventListener("click",event => copy(event.currentTarget, location.href));
one("#print").addEventListener("click",() => window.print());
route(false);
