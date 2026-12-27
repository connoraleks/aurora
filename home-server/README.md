# Book Worms at home

Keeps your books on your own computer. It opens them on your own iPhone and iPad, takes a copy of the
ones in your iCloud, and lets your clubs read the ones you share, as many at a time as you have
copies. When you open a book yourself, a clubmate's closes. Files go straight from this computer to a
phone. Book Worms never has them.

## Start it

1. Install [Node.js](https://nodejs.org/en/download) (version 20 or newer).
2. Double-click **Start on a Mac** or **Start on Windows**. A page opens in your browser.
   - A Mac may say it can't check the file. Open System Settings, Privacy & Security, and choose Open Anyway.
   - Windows may say it protected your PC. Choose More info, then Run anyway. When it asks about the network, allow private networks.
3. In Book Worms on your iPhone, go to Settings, Where your books live, Add your computer. Type the code on the page.
4. Say which folders your books are in, and who can reach them.

The computer has to be on, and awake, for a clubmate to read from it. To start it by itself: on a Mac, add
the start file under System Settings, General, Login Items. On Windows, press Windows and R, type
`shell:startup`, and put a shortcut to the start file there.

## Letting your club in from anywhere

At home, phones on your Wi-Fi reach the computer by themselves. For everyone else there has to be a
way in:

- **Through Cloudflare, with nothing to set up.** Download
  [cloudflared](https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/downloads/),
  put it in this folder (named `cloudflared`, or `cloudflared.exe` on Windows) and pick "My club, from
  anywhere". The address changes each time this starts, and the app finds the new one by itself.
  Cloudflare means these addresses for trying things out, and doesn't promise they stay up.
- **A web address of your own.** Point one at `http://localhost:13380` with a named Cloudflare Tunnel,
  Tailscale Funnel or a web server you run, and type it on the setup page. It must start with
  `https://`. This is steadier.

A phone gets in only with a ticket from the owner's Book Worms account, good for an hour at most and for
the one book somebody has open, or for the owner's own. Without one this program answers nothing about your books.

## On a home server with Docker

```
docker build -t book-worms-at-home .
docker run -d --restart unless-stopped --name book-worms-at-home -p 13380:13380 \
  -v book-worms:/data -v /path/to/your/books:/books:ro \
  -e CODE=ABCD-2345 -e NAME="Home server" -e ADDRESS=https://books.example.com \
  book-worms-at-home
```

`CODE` is the code from the app and is used once. Leave `ADDRESS` out to serve only your own Wi-Fi; in
a container the program can't see that address, so add `-e HOME_ADDRESS=http://192.168.1.20:13380`.

## What it keeps

Everything is in `.book-worms-at-home` in your home folder: its settings, and `From iCloud`, the copies
your phone sent. Your own folders are only read. Books you remove from iCloud stay here until you
delete them.

To stop sharing for good, disconnect the computer in the app (Settings, Where your books live), then
delete this folder and that one.

Settings, for a server: `PORT` (13380), `SETUP_PORT`, `BOOKWORMS_DATA`, `BOOK_FOLDERS` (separated by
`:`), `ADDRESS`, `HOME_ADDRESS`, `CODE`, `NAME`, `NO_SETUP_PAGE`.
