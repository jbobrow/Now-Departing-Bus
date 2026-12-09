# App Store listing

Copy for App Store Connect, one field per file in `en-US/`, in the layout fastlane `deliver` expects if we ever automate it. Screenshots are built in `../screenshots/`.

| Field | File | Limit |
| --- | --- | --- |
| Name | `name.txt` | 30 |
| Subtitle | `subtitle.txt` | 30 |
| Promotional text | `promotional_text.txt` | 170 |
| Description | `description.txt` | 4000 |
| Keywords | `keywords.txt` | 100, comma separated |
| Support URL | `support_url.txt` | |
| Marketing URL | `marketing_url.txt` | |
| Privacy policy URL | `privacy_url.txt` | |

## Other answers App Store Connect asks for

- **Category:** Navigation (secondary: Travel), as the subway app.
- **Age rating:** 4+, no objectionable content.
- **Price:** Free, no in-app purchases.
- **App Privacy:** Data Not Collected. Location is used only on the device; the server sees stop codes and keeps nothing (see the privacy page).
- **Copyright:** 2026 Jonathan Bobrow.
- **Export compliance:** uses only standard HTTPS, so exempt (`ITSAppUsesNonExemptEncryption` = NO).
- **Sign-in for review:** none needed. Review notes: "Live bus times are for New York City. To try it elsewhere, use the Routes tab or search for stop code 401687 (1 Av / E 14 St)."
