# The library card in Apple Wallet

`GET /api/v1/wallet-card?tz=<zone>` makes the signed-in reader's library card as a `.pkpass`:
`src/domain/wallet-card.ts` says what is on it, `src/lib/wallet-pass.ts` signs and packs it,
`src/lib/wallet-strip.tsx` draws the shelf across it. `HEAD` on the same address answers 204
when cards can be made and 404 when the certificate below isn't set, and the apps only offer
the card on a 204.

The card is a copy. Nothing on it changes after it is added, so it says when it was made and
leaves off what goes out of date in a day. Adding it again replaces the old one, because the
serial number is the reader's id.

## The certificate

Apple only accepts passes signed with a Pass Type ID certificate. The Account Holder or an
Admin makes one, at [Certificates, Identifiers & Profiles](https://developer.apple.com/account/resources/):

1. Identifiers > + > Pass Type IDs. Use `pass.com.connoraleks.aurora.librarycard`.
2. Make a private key and a signing request, on a Mac or anywhere with openssl:

   ```sh
   openssl req -new -newkey rsa:2048 -nodes -keyout pass.key -out pass.csr -subj "/CN=Book Worms library card"
   ```

3. Certificates > + > Pass Type ID Certificate, pick the identifier, upload `pass.csr`, download
   `pass.cer`.
4. Get Apple's intermediate that issued it, "Worldwide Developer Relations - G4", from
   [Apple PKI](https://www.apple.com/certificateauthority/). Turn both into PEM, the pass's first:

   ```sh
   (openssl x509 -inform DER -in pass.cer; openssl x509 -inform DER -in AppleWWDRCAG4.cer) > certificates.pem
   ```

5. In Vercel, set `WALLET_PASS_CERTIFICATES` to `certificates.pem` and `WALLET_PASS_KEY` to
   `pass.key`, both sensitive, Production only. Redeploy. Delete the files afterwards.

The pass type and the team are read from the certificate, so there is nothing else to set.
Never commit any of these files.

## Renewing

The certificate's end date is on the same Apple page. Cards already in Wallet keep working
after it; new ones can't be made. Repeat steps 2 to 5 with the same identifier before then.

## The website's button

Apple asks websites to use its own "Add to Apple Wallet" badge, which comes with a license to
accept on the [guidelines page](https://developer.apple.com/wallet/add-to-apple-wallet-guidelines/).
Until the SVG is in `public/`, the website has no button; the iPhone app uses the system's own
`PKAddPassButton`.
