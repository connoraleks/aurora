// The page for whoever is sitting at this computer. It only answers this computer.
const text = (value) => String(value ?? "").replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);

export function setupPage(state, message = "") {
  const { connected, folders, name, reach, address, count, suggestions, isOpen } = state;
  const say = (words) => `<p class="note" role="status">${text(words)}</p>`;
  return `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>Book Worms at home</title><style>
:root{color-scheme:light dark}body{font:17px/1.5 system-ui,sans-serif;max-width:36rem;margin:3rem auto;padding:0 1.25rem}h1{font:600 2rem/1.2 Georgia,serif}
label{display:block;font-weight:600;margin:1.25rem 0 .35rem}small{display:block;font-weight:400;opacity:.8}input[type=text],textarea{width:100%;box-sizing:border-box;font:inherit;padding:.6rem;border:1px solid #888;border-radius:.6rem}
button{font:600 1rem system-ui;padding:.7rem 1.3rem;border:0;border-radius:2rem;background:#6b4a2b;color:#fff;margin-top:1.5rem;cursor:pointer}.quiet{background:none;color:inherit;border:1px solid #888}
.note{padding:.75rem 1rem;border:1px solid #888;border-radius:.6rem}.row{display:flex;gap:.6rem;align-items:baseline;font-weight:400;margin:.5rem 0}</style></head><body>
<h1>Book Worms at home</h1>${message ? say(message) : ""}
${connected ? say(`Connected as “${name}”. ${count === 1 ? "1 book" : `${count} books`} found. ${isOpen ? `Your club can reach it at ${isOpen}.` : "Only phones on this Wi-Fi can reach it."}`) : "<p>This keeps your books on this computer and hands them to your own phone and to clubmates who borrow one.</p>"}
<form method="post" action="/save">
${connected ? "" : `<label>Code from the app<small>In Book Worms on your iPhone: Settings, Where your books live, Add your computer.</small><input type="text" name="code" required autocomplete="off" autocapitalize="characters" placeholder="ABCD-2345"></label>
<label>What to call this computer<input type="text" name="name" maxlength="60" value="${text(name)}"></label>`}
<label>Folders with your books, one on each line<small>Everything inside is included. Nothing in them is changed.</small><textarea name="folders" rows="4">${text((folders.length ? folders : suggestions).join("\n"))}</textarea></label>
<label>Who can reach it</label>
${[["tunnel", "My club, from anywhere, through Cloudflare (needs the free cloudflared program)"], ["address", "My club, at a web address I set up myself"], ["home", "Only phones on this Wi-Fi"]].map(([value, words]) => `<label class="row"><input type="radio" name="reach" value="${value}"${reach === value ? " checked" : ""}> ${words}</label>`).join("")}
<label>Your web address, if you have one<input type="text" name="address" value="${text(address)}" placeholder="https://books.example.com"></label>
<button>${connected ? "Save" : "Connect"}</button></form>
${connected ? `<form method="post" action="/look"><button class="quiet">Look for new books</button></form>` : ""}
</body></html>`;
}

/** "books.example.com" as the app may use it: https, and nothing after the name. */
export function webAddress(typed) {
  try {
    const url = new URL(typed.includes("://") ? typed : `https://${typed}`);
    return url.protocol === "https:" && !url.username && !url.password && url.pathname === "/" ? url.origin : null;
  } catch {
    return null;
  }
}
