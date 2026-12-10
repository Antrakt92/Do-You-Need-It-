# Do You Need It? — Forever Beta

## 2.0.0 - 10-Dec-2026 — Shared fonts and a smaller download

- Do You Need It? now requires Antrakt Fonts to be enabled. For manual installation, install both packages for the same WoW client. Use Antrakt Fonts 1.3.0 or later for Antrakt UI Sans.
- Use WoW's standard font by default and load additional fonts from Antrakt Fonts. Existing custom selections and favorites are preserved.
- Use a fallback when a font cannot be loaded or lacks the required characters, including in loot names and the whisper editor.

## 1.2.3 - 10-Dec-2026 — Loot history and Demo reliability

- Keep delayed drops with the correct encounter. Merge duplicate loot messages while keeping identical drops from different attempts separate.
- Keep equipment comparisons and whispers tied to the correct player when the group changes or players share a name across realms.
- Cancel pending requests when their loot becomes hidden or ineligible, or when you leave the instance.
- Use only complete item links in Demo, improve font fallback, and make `/dyni selftest` preserve an open Demo.

## 1.2.2 - 05-Nov-2026 — Shared font delivery correction

- Correct the shared-font dependency metadata so CurseForge can accept the upload and obtain Antrakt Fonts alongside this addon.
- Include the download guidance prepared for 1.2.1; that release attempt was not published.

## 1.2.1 - 05-Nov-2026 — Shared font installation

- Declare [Antrakt Fonts](https://github.com/Antrakt92/AntraktFonts) as a required dependency in new CurseForge files so the app can obtain the matching font collection. Keep the readable fallback and saved font choices when the collection is unavailable.
- Add the collection's published download link to font-package guidance.

## 1.2.0 - 05-Nov-2026 — Shared fonts and localized whispers

- Keep a compact multilingual baseline and support the optional [Antrakt Fonts](https://github.com/Antrakt92/AntraktFonts) collection when its packaged release becomes available. The addon works without it and preserves selected fonts and favorites.
- Explain the font-package move once to existing users and show its status in Settings. Enable an installed disabled package and reload the UI with one click.
- Preview hovered fonts throughout Settings, then restore readable menu typography. Keep font and language menus stable while hovering.
- Translate the standard whisper into the selected addon language while preserving custom messages. Reset restores the localized default; language previews do not change outgoing messages.
- Group the addon under **Antrakt92** in the AddOns list.
- Keep gray close controls visible and clickable above their window backgrounds, independently of fonts.
- Recover from malformed saved settings instead of failing at startup.
- Update the original-code license to 1.4: authors choose a positive CurseForge reward share for covered substantial reuse instead of a fixed minimum.
- Thanks to [chenrylee](https://github.com/chenrylee) for suggesting a separate font package ([StatsPro #10](https://github.com/Antrakt92/StatsPro/issues/10)).

## 1.1.0 - 18-Oct-2026 — Settings layout refinement

- Refines compact Settings: Auto whisper and Delay sit side by side, Appearance fields clear the heading, and the quality column moves right without increasing window height.

## 1.0.1 - 18-Oct-2026 — Fonts, filters and window resizing

- Adds the same quality checkboxes on the right of Settings as Retail, with saved
  settings and reversible filtering of current loot, history and Demo.
- Fits Settings into the same compact window as loot, with whispers and appearance
  on the left. Switching views keeps the same dimensions.
- Adds lower-right corner resizing, adapting comparison widths and visible rows.
  Window size is saved across reloads.
- Disabled qualities do not open the window or start automatic whispers; queued
  sends are cancelled, and showing old rows does not send retroactive requests.
- Restores the full compatible bundled and SharedMedia font list when the
  client applies a font without returning `true`. Font previews and selection
  verify the applied face, size and style, allowing tiny client size-rounding
  differences; unavailable faces remain excluded.
- Loads cold font assets through a separate attached font object, so the whole
  compatible catalogue is available without manually warming individual faces.
- Adds `/dyni fontdiag` to record a small font-loading report for troubleshooting.
- Uses the shared “Do You Need It?” window title without a client suffix.
- Fixes Demo rows remaining labelled `Item #…` when the beta client cannot
  resolve an old example item. Unavailable examples are now omitted.
- Uses complete item hyperlinks returned by the client, preserving localized
  names, quality colors and the correct tooltip target.
- Uses loaded character equipment as additional beta examples. Demo can contain
  fewer than twelve items when the catalogue is incomplete.
- Builds paired comparisons only from resolved items; a missing second ring or
  trinket no longer creates a placeholder link.
- Refreshes the preview when item data arrives, with a bounded loading state and
  localized guidance when no examples are available. Late callbacks cannot reopen
  a dismissed demo.
- Item names and tooltips were confirmed in the Forever client after reload.
  Real group loot, inspection timing, combat and whisper delivery remain beta
  coverage. Automatic whispers remain off by default.

## 1.0.0 - 18-Oct-2026 — First Forever beta

### Loot and equipment

- Adds a separate build for WoW Forever beta 1.60.1 (Interface 16001).
- Tracks group gear drops using the client's localized loot messages, item
  catalogue, instance names and encounter events. No Retail dungeon list is used.
- Compares bows, guns, crossbows, wands, thrown weapons and relics against the
  ranged slot, while preserving separate main-hand and off-hand comparisons.
- Uses the beta client's item usability result for learned proficiencies and
  level requirements, including leveling characters without a specialization.
- Keeps both rings, trinkets and compared weapons on separate tooltip targets.
- Does not apply Retail's personal-loot item-level trade estimate to Forever.
  BoP drops remain “Check with looter” unless a trade timer is detected; unbound,
  BoE and bind-on-use items retain their binding-based estimate.
- Preserves delayed item loading, inspect retries, cached equipment labels,
  group departure cancellation and encounter history.

### Shared interface

- Includes the stable loot window, encounter selector, saved position, Settings,
  optional whispers, configurable delay and message, and all `/dyni` commands.
- Automatic whispers remain off by default. Demo rows never send whispers or
  enter saved history.
- Includes the same 46 bundled fonts, favorites, previews, language selection
  and non-Latin fallback as Retail.
- The title, addon list and diagnostics identify Forever Beta. Demo equipment
  uses Classic-era item IDs with names resolved from the beta client; examples
  do not claim to represent a beta dungeon's actual loot table.

### Distribution and beta limits

- Forever has its own version, changelog, `forever-v` tags and beta ZIP. Retail
  remains on its independent stable channel.
- Install only in the Forever beta client's AddOns directory. Other Classic
  branches and Retail are not targets of this package.
- Client self-check confirms startup after reload, command registration, saved
  settings, window geometry and demo rendering on Interface 16001.
- Offline regressions and archive checks cover both flavors. Native group loot,
  inspection timing, combat, font rendering and whisper delivery remain beta checks.
- Another player's final trade eligibility is not exposed to the addon. Ask the
  looter to confirm; beta client changes may affect API availability and behavior.
