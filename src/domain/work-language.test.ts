import { describe, expect, it } from "vitest";
import { inLanguage, looksForeign, workTitle } from "./work-language";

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
