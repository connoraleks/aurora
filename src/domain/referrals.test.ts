import { describe, expect, it } from "vitest";
import { getACopy, NO_SOURCES, PURCHASE_FOOTNOTE } from "./get-a-copy";
import { AMAZON_DISCLOSURE, AUDIBLE_SIGN_UP, NO_REFERRALS, REFERRAL_DISCLOSURE, referralIdsFrom, referralUrl, type ReferralContext } from "./referrals";

const IDS = referralIdsFrom({
  REFERRAL_BOOKSHOP_ID: "12345",
  REFERRAL_KOBO_RAKUTEN_ID: "AbCdEfGh123",
  REFERRAL_KOBO_RAKUTEN_MID: "37217",
  REFERRAL_LIBRO_FM_AWIN_ID: "987654",
  REFERRAL_APPLE_BOOKS_TOKEN: "1l3vabc",
  REFERRAL_AMAZON_TAG: "bookworms-20",
});
const web: ReferralContext = { ids: IDS, surface: "web" };
const appUS: ReferralContext = { ids: IDS, surface: "app_us" };
const appElsewhere: ReferralContext = { ids: IDS, surface: "app" };

const BOOK = { title: "Project Hail Mary", authors: ["Andy Weir"], isbn13: "9780593135204" };
const APPLE = { ...NO_SOURCES, appleBooksId: "1501291148" };
const urls = (card: ReturnType<typeof getACopy>) => Object.fromEntries(card!.groups.flatMap((g) => g.links.map((l) => [l.id, l.url])));

describe("referralIdsFrom", () => {
  it("reads each code and ignores ones that don't look like the program's ids", () => {
    expect(IDS).toEqual({
      bookshop: "12345",
      koboRakutenId: "AbCdEfGh123",
      koboRakutenMid: "37217",
      libroFmAwin: "987654",
      appleBooks: "1l3vabc",
      amazon: "bookworms-20",
      amazonInApp: false,
    });
    expect(referralIdsFrom({ REFERRAL_BOOKSHOP_ID: "abc", REFERRAL_AMAZON_TAG: "a b", REFERRAL_KOBO_RAKUTEN_MID: "x" })).toEqual(NO_REFERRALS);
    expect(referralIdsFrom({ REFERRAL_AMAZON_IN_APP: "TRUE" }).amazonInApp).toBe(true);
  });
});

describe("referral links", () => {
  it("leaves every link alone with no codes set", () => {
    const plain = getACopy(BOOK, APPLE);
    const withNone = getACopy(BOOK, APPLE, { ids: NO_REFERRALS, surface: "web" });
    expect(withNone).toEqual(plain);
    expect(withNone!.purchaseFootnote).toBe(PURCHASE_FOOTNOTE);
  });

  it("tags each store on the website and says so under the shops", () => {
    const card = getACopy(BOOK, APPLE, web)!;
    const u = urls(card);
    const q = "Project%20Hail%20Mary%20Andy%20Weir";
    expect(u.bookshop).toBe("https://bookshop.org/a/12345/9780593135204");
    expect(u.kobo).toBe(
      `https://click.linksynergy.com/deeplink?id=AbCdEfGh123&mid=37217&murl=${encodeURIComponent(`https://www.kobo.com/search?query=${q}`)}`,
    );
    expect(u.libro_fm).toBe(
      `https://www.awin1.com/cread.php?awinmid=25361&awinaffid=987654&ued=${encodeURIComponent(`https://libro.fm/search?q=${q}`)}`,
    );
    expect(u.apple_books).toBe("https://books.apple.com/us/book/id1501291148?at=1l3vabc");
    expect(u.kindle).toBe(`https://www.amazon.com/s?k=${q}&i=digital-text&tag=bookworms-20`);
    expect(u.audible).toBe(`https://www.amazon.com/s?k=${q}&i=audible&tag=bookworms-20`);
    expect(u.ebooks_com).toBe(`https://www.ebooks.com/en-us/searchapp/searchresults.net?term=${q}`);
    expect(card.purchaseFootnote).toBe(`${PURCHASE_FOOTNOTE} ${REFERRAL_DISCLOSURE} ${AMAZON_DISCLOSURE}`);
  });

  it("adds Amazon's own sentence only when an Amazon link carries a code", () => {
    expect(getACopy(BOOK, APPLE, appUS)!.purchaseFootnote).toBe(`${PURCHASE_FOOTNOTE} ${REFERRAL_DISCLOSURE}`);
    const amazonOnly = getACopy(BOOK, APPLE, { ids: { ...NO_REFERRALS, amazon: "bookworms-20" }, surface: "web" })!;
    expect(amazonOnly.purchaseFootnote).toContain(AMAZON_DISCLOSURE);
  });

  it("marks exactly the links that carry a code", () => {
    const marked = (c: ReturnType<typeof getACopy>) => c!.groups.flatMap((g) => g.links.filter((l) => l.referral).map((l) => l.id)).sort();
    expect(marked(getACopy(BOOK, APPLE, web))).toEqual(["apple_books", "audible", "bookshop", "kindle", "kobo", "libro_fm"]);
    expect(marked(getACopy(BOOK, APPLE, appUS))).toEqual(["apple_books", "bookshop", "kobo", "libro_fm"]);
    expect(marked(getACopy(BOOK, APPLE))).toEqual([]);
  });

  it("offers an Audible sign-up under Audible's row only, and only where Amazon pays", () => {
    const offers = (c: ReturnType<typeof getACopy>) => c!.groups.flatMap((g) => g.links.flatMap((l) => (l.offer ? [[l.id, l.offer.url]] : [])));
    const signUp = [["audible", `${AUDIBLE_SIGN_UP}?tag=bookworms-20`]];
    expect(offers(getACopy(BOOK, APPLE, web))).toEqual(signUp);
    expect(offers(getACopy(BOOK, APPLE, appUS))).toEqual([]);
    expect(offers(getACopy(BOOK, APPLE, appElsewhere))).toEqual([]);
    expect(offers(getACopy(BOOK, APPLE))).toEqual([]);
    expect(offers(getACopy(BOOK, APPLE, { ids: { ...IDS, amazon: null }, surface: "web" }))).toEqual([]);
    expect(offers(getACopy(BOOK, APPLE, { ids: { ...IDS, amazonInApp: true }, surface: "app_us" }))).toEqual(signUp);
  });

  it("never changes the order or the labels", () => {
    const plain = getACopy(BOOK, APPLE)!;
    const tagged = getACopy(BOOK, APPLE, web)!;
    const shape = (c: typeof plain) => c.groups.map((g) => [g.key, g.links.map((l) => [l.id, l.tag, l.detail])]);
    expect(shape(tagged)).toEqual(shape(plain));
  });

  it("keeps Bookshop's search when the book has no ISBN", () => {
    expect(urls(getACopy({ ...BOOK, isbn13: null }, APPLE, web)).bookshop).toBe(
      "https://bookshop.org/search?keywords=Project%20Hail%20Mary%20Andy%20Weir",
    );
  });

  it("keeps Amazon plain in the app until Amazon approves the app", () => {
    const u = urls(getACopy(BOOK, APPLE, appUS));
    expect(u.kindle).not.toContain("tag=");
    expect(u.audible).toBe("https://www.audible.com/search?keywords=Project%20Hail%20Mary%20Andy%20Weir");
    expect(u.kobo).toContain("linksynergy");
    const approved = urls(getACopy(BOOK, APPLE, { ids: { ...IDS, amazonInApp: true }, surface: "app_us" }));
    expect(approved.kindle).toContain("tag=bookworms-20");
  });

  it("adds no codes to the app outside the US App Store, where the disclosure is hidden", () => {
    const card = getACopy(BOOK, APPLE, appElsewhere)!;
    expect(card).toEqual(getACopy(BOOK, APPLE));
  });

  it("never tags free editions", () => {
    expect(referralUrl("gutenberg", "https://www.gutenberg.org/ebooks/1342", web, { query: "x" })).toBeNull();
  });
});
