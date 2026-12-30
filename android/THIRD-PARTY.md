# Other people's work in the Android app

What's here, and every library of the app, is shown in the app under Settings → About → Acknowledgements. A new one goes in
[`scripts/android-notices.mjs`](../scripts/android-notices.mjs) too: `npm run notices:android` (AcknowledgementsTest fails without it).

- **Fraunces** (`app/src/main/res/font/fraunces_*.ttf`): Copyright 2018 The Fraunces Project Authors
  (https://github.com/undercasetype/Fraunces), SIL Open Font License 1.1. The license is in
  [`src/assets/fonts/OFL.txt`](../src/assets/fonts/OFL.txt); these are the same files the website draws its pictures with.
- **Nunito** (`app/src/main/res/font/nunito_semibold.ttf`): Copyright 2014 The Nunito Project Authors
  (https://github.com/googlefonts/nunito), SIL Open Font License 1.1, the same license text as Fraunces's above. Made
  from the `@fontsource-variable/nunito` 6.0.1 files at weight 600 (Latin, Vietnamese and Cyrillic in one file).
- **The lettering on spines** (`app/src/main/res/font`): all SIL Open Font License 1.1, and the same files the website draws them with.
  - Anton (`anton.ttf`): Copyright 2020 The Anton Project Authors (https://github.com/googlefonts/AntonFont.git). License: [`OFL-anton.txt`](../src/assets/fonts/OFL-anton.txt)
  - Bebas Neue (`bebas_neue.ttf`): Copyright © 2010 by Dharma Type. License: [`OFL-bebasneue.txt`](../src/assets/fonts/OFL-bebasneue.txt)
  - Cinzel (`cinzel_bold.ttf`): Copyright 2020 The Cinzel Project Authors (https://github.com/NDISCOVER/Cinzel). License: [`OFL-cinzel.txt`](../src/assets/fonts/OFL-cinzel.txt)
  - Exo 2 (`exo2_bold.ttf`): Copyright 2013 The Exo 2 Project Authors (https://github.com/googlefonts/Exo-2.0). License: [`OFL-exo2.txt`](../src/assets/fonts/OFL-exo2.txt)
  - Fredoka (`fredoka_semibold.ttf`): Copyright 2016 The Fredoka Project Authors (https://github.com/hafontia/Fredoka-One). License: [`OFL-fredoka.txt`](../src/assets/fonts/OFL-fredoka.txt)
  - Libre Baskerville (`libre_baskerville_bold.ttf`): Copyright 2012 The Libre Baskerville Project Authors (https://github.com/impallari/Libre-Baskerville) with Reserved Font Name Libre Baskerville. License: [`OFL-librebaskerville.txt`](../src/assets/fonts/OFL-librebaskerville.txt)
  - Oswald (`oswald_semibold.ttf`): Copyright 2016 The Oswald Project Authors (https://github.com/googlefonts/OswaldFont). License: [`OFL-oswald.txt`](../src/assets/fonts/OFL-oswald.txt)
- **The Apple and Google logos** (`app/src/main/res/drawable/apple.xml`, `google.xml`) belong to Apple and Google and are
  only on their sign-in buttons.
- **Material Symbols** (`tab_*.xml` and `star*.xml` in `app/src/main/res/drawable`): Google's icons (https://github.com/google/material-design-icons),
  Apache License 2.0. Made from the rounded ones, weight 400, in `@material-symbols/svg-400` 0.51.0.
