# Contextcrew brand

Orbital Loom has three identical modules orbiting a shared center. The modules represent agents or accounts taking successive turns. The staggered cuts suggest a handoff, and the open center represents the task that continues through those turns.

Use the [wordmark](logo.svg) when the product name needs to appear with the symbol. The [app icon source](icon.svg) is used for the [macOS icon](Contextcrew.icns). The [menu bar design](menu.svg) uses the same silhouette. macOS tints its [template image](MenuMark.pdf) to match the menu bar.

The app icon pairs a deep green tile with warm ivory, sage and jade. The outlined wordmark and its symbol share a single color on light and dark backgrounds.

The [GitHub banner](github-banner.webp) places four color-coded groups of pixel-art robot icons in orbit around a Working Sessions card. Each color identifies an agent. The repeated icons within each color represent that agent’s separate accounts. White corner brackets identify the active account.

After editing `icon.svg` or `menu.svg`, run `sh docs/brand/render-icons.sh` on macOS with `rsvg-convert` from librsvg and the system `iconutil`. The normal app build uses the checked-in exports.
