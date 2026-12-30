import { describe, expect, it } from "vitest";
import { parseOpenLibrary } from "./book-search";
import { parseOpenLibraryWorks } from "./discovery";
import { inLanguage, looksForeign, workSubtitle, workTitle } from "./work-language";

describe("workTitle", () => {
  it("takes the English edition's title for a work filed in another language", () => {
    expect(workTitle("A Torre Negra", "The Waste Lands", "eng")).toBe("The Waste Lands");
    expect(workTitle("Пикник на обочине", "Roadside Picnic", "eng")).toBe("Roadside Picnic");
  });
  it("keeps an English work's own title when the edition is named after the series or cut short", () => {
    expect(workTitle("The Gunslinger", "The Dark Tower", "eng")).toBe("The Gunslinger");
    expect(workTitle("The Final Empire", "Mistborn", "eng")).toBe("The Final Empire");
    expect(workTitle("Danse Macabre", "Stephen King's Danse Macabre", "eng")).toBe("Danse Macabre");
    expect(workTitle("Arcanum Unbounded", "Bezkres magii", "eng")).toBe("Arcanum Unbounded");
  });
  it("gives other readers the edition in their language", () => {
    expect(workTitle("The Shining", "Shining", "ger")).toBe("Shining");
  });
});

describe("looksForeign", () => {
  it("knows the translations the catalog files as books of their own", () => {
    for (const title of ["Carl el Mazmorrero", "Der gefräßige Grinder", "El portal de los dioses ferales", "El juicio final de Carl", "Пикник на обочине"])
      expect(looksForeign(title), title).toBe(true);
  });
  it("leaves English titles alone, borrowed words and all", () => {
    for (const title of ["Kaiju", "Die Trying", "Con Man", "Marquis de Sade", "The Count of Monte Cristo", "Van Helsing", "Jane Eyre", "Under the Banner of El Cid", "Pokémon"])
      expect(looksForeign(title), title).toBe(false);
  });
});

describe("inLanguage", () => {
  const doc = (title: string, language?: string[]) => ({ title, editions: { docs: [{ title, language }] } });
  it("believes the edition when it says", () => {
    expect(inLanguage(doc("La Belle Sauvage", ["eng"]), "eng")).toBe(true);
    expect(inLanguage(doc("Carl", ["spa"]), "eng")).toBe(false);
    expect(inLanguage(doc("Carl", ["spa"]), "spa")).toBe(true);
  });
  it("goes by the title when it doesn't", () => {
    expect(inLanguage(doc("Carl el Mazmorrero"), "eng")).toBe(false);
    expect(inLanguage(doc("Carl el Mazmorrero"), "spa")).toBe(true);
    expect(inLanguage({ title: "Kaiju" }, "eng")).toBe(true);
  });
});

describe("workSubtitle", () => {
  // As Open Library answers, 2026-12-30.
  const work = (title: string, subtitle: string | null, edition: Record<string, unknown>) => ({
    key: "/works/OL81625W",
    title,
    subtitle,
    author_name: ["Stephen King"],
    editions: { docs: [{ language: ["eng"], ...edition }] },
  });
  const wasteLands = work("A Torre Negra", "As Terras Devastadas", { title: "The Waste Lands", subtitle: "The Dark Tower III" });

  it("goes with the title: a translation's leaves with the translated title", () => {
    expect(parseOpenLibrary({ docs: [wasteLands] })[0]).toMatchObject({ title: "The Waste Lands", subtitle: "The Dark Tower III" });
    expect(parseOpenLibraryWorks({ docs: [wasteLands] })[0].candidate).toMatchObject({ title: "The Waste Lands", subtitle: "The Dark Tower III" });
    expect(workSubtitle(work("Temps zéro", "récits", { title: "t zero" }), "t zero", "eng")).toBeNull();
  });

  it("drops one in another language under an English title", () => {
    for (const [title, subtitle] of [
      ["Kingdom of the Wicked", "Die Königin der Hölle"],
      ["Steve Jobs", "Lecciones de liderazgo"],
      ["Frankenstein", "ou O Prometeu Moderno"],
    ]) {
      expect(workSubtitle(work(title, subtitle, { title }), title, "eng")).toBeNull();
    }
  });

  it("keeps an English one, whatever the edition is called", () => {
    expect(workSubtitle(work("Wild Swans", "Three Daughters of China", { title: "cisnes salvajes" }), "cisnes salvajes", "eng")).toBe("Three Daughters of China");
    expect(workSubtitle(work("Dark Matter", "A Novel", { title: "Dark Matter", subtitle: "Large type" }), "Dark Matter", "eng")).toBe("A Novel");
    expect(workSubtitle(work("Blink", "The Power of Thinking Without Thinking", { title: "Blink: The Power" }), "Blink: The Power", "eng")).toBe("The Power of Thinking Without Thinking");
  });

  it("keeps a foreign book's own, and never adds one", () => {
    const german = work("Die Saat des goldenen Löwen", "Das Lied von Eis und Feuer 4", { title: "Die Saat des goldenen Löwen", language: ["ger"] });
    expect(workSubtitle(german, "Die Saat des goldenen Löwen", "eng")).toBe("Das Lied von Eis und Feuer 4");
    expect(workSubtitle(work("Das Parfum", "Die Geschichte eines Mörders", { title: "Das Parfum", language: ["ger"] }), "Das Parfum", "ger")).toBe("Die Geschichte eines Mörders");
    expect(workSubtitle(work("It", null, { title: "It", subtitle: "a novel" }), "It", "eng")).toBeNull();
  });
});
