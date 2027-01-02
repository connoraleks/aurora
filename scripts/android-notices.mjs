#!/usr/bin/env node
/**
 * Writes the open-source notices the Android app shows in Settings → About → Acknowledgements:
 * android/app/src/main/assets/acknowledgements.json.
 *
 *   npm run notices:android   after adding or removing a library, a font or a drawing
 *
 * One entry for each project, because one project comes as dozens of files (Ktor is 32). `modules`
 * says which files are its: the start of a "group:name". AcknowledgementsTest fails when the
 * release build holds a file that no entry has. License texts are downloaded from each project's
 * repository and kept once each, so the file stays small. What isn't a library is also told in
 * android/THIRD-PARTY.md.
 */
import { readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const ROOT = process.cwd();
const OUT = "android/app/src/main/assets/acknowledgements.json";
const APACHE = "Apache-2.0";
const OFL = "SIL Open Font License 1.1";

const tidy = (text) =>
  text
    .replace(/\r\n?/g, "\n")
    .replace(/[ \t]+$/gm, "")
    .trim();

/** `texts`: "owner/repo/branch/file" on GitHub, or a file of ours. */
const LIBRARIES = [
  { name: "AndroidX and Jetpack Compose", modules: ["androidx."], license: APACHE, url: "https://github.com/androidx/androidx", texts: ["androidx/androidx/androidx-main/LICENSE.txt"] },
  { name: "Accompanist", modules: ["com.google.accompanist:"], license: APACHE, url: "https://github.com/google/accompanist", texts: ["google/accompanist/main/LICENSE"] },
  { name: "Coil", modules: ["io.coil-kt.coil3:"], license: APACHE, url: "https://github.com/coil-kt/coil", texts: ["coil-kt/coil/main/LICENSE.txt"] },
  { name: "Compose Multiplatform", modules: ["org.jetbrains.compose.", "org.jetbrains.androidx."], license: APACHE, url: "https://github.com/JetBrains/compose-multiplatform", texts: ["JetBrains/compose-multiplatform/master/LICENSE.txt"] },
  { name: "cryptography-kotlin", modules: ["dev.whyoleg.cryptography:"], license: APACHE, url: "https://github.com/whyoleg/cryptography-kotlin", texts: ["whyoleg/cryptography-kotlin/main/LICENSE"] },
  { name: "Error Prone annotations", modules: ["com.google.errorprone:"], license: APACHE, url: "https://github.com/google/error-prone", texts: ["google/error-prone/master/COPYING"] },
  { name: "Firebase", modules: ["com.google.firebase:", "com.google.android.datatransport:"], license: APACHE, url: "https://github.com/firebase/firebase-android-sdk", texts: ["firebase/firebase-android-sdk/main/LICENSE"] },
  // Google's terms are the ones it hands out with the SDK (dl.google.com/android/repository/repository2-3.xml), the rest is from its own files.
  { name: "Google Play services", modules: ["com.google.android.gms:"], license: "Android Software Development Kit License", url: "https://developers.google.com/android/guides/overview", texts: ["android/licenses/android-sdk.txt", "android/licenses/play-services-parts.txt"] },
  { name: "Guava (ListenableFuture)", modules: ["com.google.guava:"], license: APACHE, url: "https://github.com/google/guava", texts: ["google/guava/master/LICENSE"] },
  { name: "Java annotations", modules: ["org.jetbrains:annotations"], license: APACHE, url: "https://github.com/JetBrains/java-annotations", texts: ["JetBrains/java-annotations/master/LICENSE.txt"] },
  { name: "javax.inject (JSR 330)", modules: ["javax.inject:"], license: APACHE, url: "https://github.com/jakartaee/inject", texts: ["jakartaee/inject/master/LICENSE.txt"] },
  { name: "JSpecify", modules: ["org.jspecify:"], license: APACHE, url: "https://github.com/jspecify/jspecify", texts: ["jspecify/jspecify/main/LICENSE"] },
  { name: "kaml", modules: ["com.charleskorn.kaml:"], license: APACHE, url: "https://github.com/charleskorn/kaml", texts: ["charleskorn/kaml/main/LICENSE"] },
  { name: "Kermit", modules: ["co.touchlab:kermit"], license: APACHE, url: "https://github.com/touchlab/Kermit", texts: ["touchlab/Kermit/main/LICENSE.txt"] },
  // Parts of its math and of its times come from others (license/README.md there).
  { name: "Kotlin", modules: ["org.jetbrains.kotlin:"], license: `${APACHE}, and the Boost and BSD licenses for small parts`, url: "https://github.com/JetBrains/kotlin", texts: ["JetBrains/kotlin/master/license/NOTICE.txt", "JetBrains/kotlin/master/license/LICENSE.txt", "JetBrains/kotlin/master/license/third_party/boost_LICENSE.txt", "JetBrains/kotlin/master/license/third_party/threetenbp_license.txt"] },
  { name: "kotlinx.collections.immutable", modules: ["org.jetbrains.kotlinx:kotlinx-collections-immutable"], license: APACHE, url: "https://github.com/Kotlin/kotlinx.collections.immutable", texts: ["Kotlin/kotlinx.collections.immutable/master/LICENSE.txt"] },
  { name: "kotlinx.coroutines", modules: ["org.jetbrains.kotlinx:kotlinx-coroutines"], license: APACHE, url: "https://github.com/Kotlin/kotlinx.coroutines", texts: ["Kotlin/kotlinx.coroutines/master/LICENSE.txt"] },
  { name: "kotlinx-datetime", modules: ["org.jetbrains.kotlinx:kotlinx-datetime"], license: APACHE, url: "https://github.com/Kotlin/kotlinx-datetime", texts: ["Kotlin/kotlinx-datetime/master/LICENSE.txt"] },
  { name: "kotlinx-io", modules: ["org.jetbrains.kotlinx:kotlinx-io"], license: APACHE, url: "https://github.com/Kotlin/kotlinx-io", texts: ["Kotlin/kotlinx-io/master/LICENSE"] },
  { name: "kotlinx.serialization", modules: ["org.jetbrains.kotlinx:kotlinx-serialization"], license: APACHE, url: "https://github.com/Kotlin/kotlinx.serialization", texts: ["Kotlin/kotlinx.serialization/master/LICENSE.txt"] },
  { name: "Ktor", modules: ["io.ktor:"], license: APACHE, url: "https://github.com/ktorio/ktor", texts: ["ktorio/ktor/main/LICENSE"] },
  { name: "Multiplatform Settings", modules: ["com.russhwolf:"], license: APACHE, url: "https://github.com/russhwolf/multiplatform-settings", texts: ["russhwolf/multiplatform-settings/main/LICENSE.txt"] },
  { name: "OkHttp", modules: ["com.squareup.okhttp3:"], license: APACHE, url: "https://github.com/square/okhttp", texts: ["square/okhttp/master/LICENSE.txt"] },
  { name: "Okio", modules: ["com.squareup.okio:"], license: APACHE, url: "https://github.com/square/okio", texts: ["square/okio/master/LICENSE.txt"] },
  { name: "SLF4J", modules: ["org.slf4j:"], license: "MIT", url: "https://github.com/qos-ch/slf4j", texts: ["qos-ch/slf4j/master/LICENSE.txt"] },
  { name: "SnakeYAML Engine for Kotlin", modules: ["it.krzeminski:"], license: APACHE, url: "https://github.com/krzema12/snakeyaml-engine-kmp", texts: ["krzema12/snakeyaml-engine-kmp/main/LICENSE.txt"] },
  { name: "supabase-kt", modules: ["io.github.jan-tennert.supabase:"], license: "MIT", url: "https://github.com/supabase-community/supabase-kt", texts: ["supabase-community/supabase-kt/master/LICENSE"] },
  { name: "URLEncoder for Kotlin", modules: ["net.thauvin.erik.urlencoder:"], license: APACHE, url: "https://github.com/ethauvin/urlencoder", texts: ["ethauvin/urlencoder/master/LICENSE.txt"] },
  // Inside another library, so no file of the build names them.
  { name: "Public Suffix List (in OkHttp)", modules: [], license: "MPL-2.0", url: "https://publicsuffix.org", texts: ["publicsuffix/list/main/LICENSE"] },
  { name: "Leptonica (in Tesseract)", modules: [], license: "BSD 2-Clause", url: "https://github.com/DanBloomberg/leptonica", texts: ["DanBloomberg/leptonica/master/leptonica-license.txt"] },
  // What reads an Audible screenshot (assets/reader, `readerPackages` in android/app/build.gradle.kts).
  { name: "Tesseract, with its English data", modules: ["npm.tesseract.js-data:eng"], license: APACHE, url: "https://github.com/tesseract-ocr/tesseract", texts: ["tesseract-ocr/tesseract/main/LICENSE"] },
  { name: "tesseract.js", modules: ["npm:tesseract.js", "npm:tesseract.js-core"], license: APACHE, url: "https://github.com/naptha/tesseract.js", texts: ["naptha/tesseract.js/master/LICENSE.md"] },
];

/** `files`: the start of the names in res/font and res/drawable. */
const FONTS = [
  { name: "Anton", files: ["font/anton"], license: OFL, url: "https://github.com/googlefonts/AntonFont", texts: ["src/assets/fonts/OFL-anton.txt"] },
  { name: "Bebas Neue", files: ["font/bebas_neue"], license: OFL, url: "https://github.com/dharmatype/Bebas-Neue", texts: ["src/assets/fonts/OFL-bebasneue.txt"] },
  { name: "Cinzel", files: ["font/cinzel"], license: OFL, url: "https://github.com/NDISCOVER/Cinzel", texts: ["src/assets/fonts/OFL-cinzel.txt"] },
  { name: "Exo 2", files: ["font/exo2"], license: OFL, url: "https://github.com/NDISCOVER/Exo-2.0", texts: ["src/assets/fonts/OFL-exo2.txt"] },
  { name: "Fraunces", files: ["font/fraunces"], license: OFL, url: "https://github.com/undercasetype/Fraunces", texts: ["src/assets/fonts/OFL.txt"] },
  { name: "Fredoka", files: ["font/fredoka"], license: OFL, url: "https://github.com/hafontia/Fredoka-One", texts: ["src/assets/fonts/OFL-fredoka.txt"] },
  { name: "Libre Baskerville", files: ["font/libre_baskerville"], license: OFL, url: "https://github.com/impallari/Libre-Baskerville", texts: ["src/assets/fonts/OFL-librebaskerville.txt"] },
  { name: "Material Symbols (icons)", files: ["drawable/"], license: APACHE, url: "https://github.com/google/material-design-icons", texts: ["google/material-design-icons/master/LICENSE"] },
  { name: "Nunito", files: ["font/nunito"], license: OFL, url: "https://github.com/googlefonts/nunito", texts: ["googlefonts/nunito/main/OFL.txt"] },
  { name: "Oswald", files: ["font/oswald"], license: OFL, url: "https://github.com/googlefonts/OswaldFont", texts: ["src/assets/fonts/OFL-oswald.txt"] },
];

const texts = [];
async function kept(place) {
  let text;
  if (/^(src|android)\/(assets|licenses)\//.test(place)) text = readFileSync(join(ROOT, place), "utf8");
  else {
    const answer = await fetch(`https://raw.githubusercontent.com/${place}`);
    if (!answer.ok) throw new Error(`${place}: ${answer.status}`);
    text = await answer.text();
  }
  const words = tidy(text);
  if (!texts.includes(words)) texts.push(words);
  return texts.indexOf(words);
}

async function filled(entries) {
  const out = [];
  for (const entry of entries) {
    const places = [];
    for (const place of entry.texts) places.push(await kept(place));
    out.push({ ...entry, texts: places });
  }
  return out.sort((a, b) => a.name.localeCompare(b.name, "en"));
}

const libraries = await filled(LIBRARIES);
const fonts = await filled(FONTS);
writeFileSync(join(ROOT, OUT), JSON.stringify({ libraries, fonts, texts }, null, 2) + "\n");
console.log(`Notices written: ${libraries.length} libraries, ${fonts.length} fonts and drawings, ${texts.length} license texts.`);
