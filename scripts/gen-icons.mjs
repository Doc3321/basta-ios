// The website's icons (Lucide, ISC licence) as template images for the app, and the table that
// maps the SF Symbol names used in code to them (`App/DesignSystem/BrandIcons.generated.swift`).
//   node apps/ios/scripts/gen-icons.mjs        (after `pnpm install`)
import { mkdirSync, readFileSync, readdirSync, rmSync, writeFileSync } from "node:fs";
import { createRequire } from "node:module";
import { dirname, join } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const web = createRequire(join(here, "../../web/package.json"));
const icons = join(dirname(web.resolve("lucide-react")), "../esm/icons");
const MAP = {
  heart: "heart",
  repeat: "repeat",
  "list.bullet.clipboard": "clipboard-list",
  "chevron.up": "chevron-up",
  "calendar.badge.heart": "calendar-heart",
  "circle.lefthalf.filled": "sun-moon",
  xmark: "x",
  plus: "plus",
  minus: "minus",
  trash: "trash-2",
  checkmark: "check",
  "checkmark.circle": "circle-check",
  storefront: "store",
  "arrow.left.arrow.right": "arrow-left-right",
  shippingbox: "package",
  "shippingbox.fill": "package-open",
  shuffle: "shuffle",
  clock: "clock",
  "arrow.uturn.backward": "undo-2",
  "square.and.arrow.up": "share-2",
  "exclamationmark.triangle": "triangle-alert",
  banknote: "banknote",
  sparkles: "sparkles",
  paperplane: "send",
  "mappin.and.ellipse": "map-pin",
  mappin: "map-pin",
  "mappin.slash": "map-pin-off",
  "checkmark.seal": "clipboard-check",
  archivebox: "archive",
  "person.2": "users",
  person: "user",
  "person.crop.circle": "circle-user-round",
  "person.3": "users-round",
  "exclamationmark.circle": "circle-alert",
  camera: "camera",
  tag: "tag",
  "slider.horizontal.3": "sliders-horizontal",
  message: "message-circle",
  "icloud.and.arrow.up": "cloud-upload",
  eye: "eye",
  "eye.slash": "eye-off",
  "xmark.circle": "circle-x",
  pencil: "pencil",
  "pencil.line": "pencil-line",
  lightbulb: "lightbulb",
  cart: "shopping-cart",
  "arrow.triangle.2.circlepath": "refresh-cw",
  "arrow.clockwise": "refresh-cw",
  tray: "inbox",
  "tray.full": "inbox",
  "shippingbox.and.arrow.backward": "package-plus",
  photo: "image",
  "photo.on.rectangle": "images",
  "list.bullet.rectangle": "receipt-text",
  link: "link",
  hourglass: "hourglass",
  "calendar.badge.clock": "calendar-clock",
  "calendar.badge.plus": "calendar-plus",
  calendar: "calendar",
  "square.and.pencil": "square-pen",
  "plus.square.on.square": "copy-plus",
  "plus.circle": "circle-plus",
  "person.badge.plus": "user-plus",
  "person.badge.minus": "user-minus",
  percent: "percent",
  "moon.stars": "moon",
  "lock.open": "lock-open",
  lock: "lock",
  ellipsis: "ellipsis",
  "arrow.up": "arrow-up",
  "arrow.down": "arrow-down",
  "square.grid.2x2": "layout-grid",
  qrcode: "qr-code",
  "info.circle": "info",
  gift: "gift",
  giftcard: "gift",
  flask: "flask-conical",
  envelope: "mail",
  "envelope.open": "mail-open",
  "ellipsis.circle": "circle-ellipsis",
  "clock.arrow.circlepath": "history",
  "checkmark.shield": "shield-check",
  "chart.line.uptrend.xyaxis": "trending-up",
  "chart.line.downtrend.xyaxis": "trending-down",
  "truck.box": "truck",
  trophy: "trophy",
  "tray.and.arrow.down": "download",
  "text.bubble": "message-square-text",
  target: "target",
  "sun.max": "sun",
  sunrise: "sunrise",
  phone: "phone",
  "person.2.badge.gearshape": "user-cog",
  "person.2.badge.key": "handshake",
  magnifyingglass: "search",
  gearshape: "settings",
  "exclamationmark.bubble": "message-square-warning",
  checklist: "list-checks",
  "chart.bar": "chart-column",
  "chart.bar.xaxis": "chart-column",
  bell: "bell",
  "bell.badge": "bell",
  "bell.slash": "bell-off",
  "barcode.viewfinder": "scan-line",
  "square.stack.3d.up": "layers",
  medal: "medal",
  flame: "flame",
  "plus.bubble": "message-square-plus",
  "shippingbox.badge.xmark": "package-x",
  "list.number": "list-ordered",
  "wallet.pass": "wallet",
  "arrow.counterclockwise": "rotate-ccw",
  "piggy.bank": "piggy-bank",
  "list.bullet": "list",
  "wallet.bifold": "wallet",
  timer: "timer",
  tablecells: "table",
  map: "map",
  graduationcap: "graduation-cap",
  globe: "globe",
  flag: "flag",
  "doc.text": "file-text",
  creditcard: "credit-card",
  "building.2": "building-2",
  bag: "shopping-bag",
  "arrow.up.arrow.down": "arrow-up-down",
  "camera.macro": "flower-2",
  house: "house",
  "rectangle.portrait.and.arrow.right": "log-out",
  megaphone: "megaphone",
  paintpalette: "palette",
  receipt: "receipt",
  mic: "mic",
  star: "star",
  key: "key-round",
  "chevron.down": "chevron-down",
  "chevron.up.chevron.down": "chevrons-up-down",
  "bubble.left.and.bubble.right": "messages-square",
  "iphone.gen3": "smartphone",
  "cloud.rain": "cloud-rain",
  "cloud.sun": "cloud-sun",
  folder: "folder",
  "questionmark.bubble": "circle-question-mark",
  crown: "crown",
  "fork.knife": "utensils",
  "arrow.triangle.swap": "arrow-left-right",
  "figure.walk": "map-pin-off",
  "speaker.wave.2": "volume-2",
  "camera.badge.ellipsis": "circle-alert",
  play: "play",
  pause: "pause",
  scissors: "scissors",
};

const out = join(here, "../App/Resources/Assets.xcassets/Lucide");
rmSync(out, { recursive: true, force: true });
mkdirSync(out, { recursive: true });
const json = (o) => JSON.stringify(o, null, 2) + "\n";
const info = { author: "xcode", version: 1 };
writeFileSync(
  join(out, "Contents.json"),
  json({ info, properties: { "provides-namespace": true } }),
);
const known = new Set(readdirSync(icons));
for (const name of new Set(Object.values(MAP))) {
  if (!known.has(`${name}.mjs`)) throw new Error(`Lucide has no "${name}"`);
  // Renamed icons are one-line files that point at the new name.
  const alias = /from ['"]\.\/([a-z0-9-]+)\.mjs['"]/.exec(
    readFileSync(join(icons, `${name}.mjs`), "utf8"),
  );
  const mod = await import(pathToFileURL(join(icons, `${alias?.[1] ?? name}.mjs`)));
  const node = mod.__iconData?.node;
  if (!node) throw new Error(`no paths for ${name}`);
  const body = node
    .map(
      ([tag, a]) =>
        `<${tag} ${Object.entries(a)
          .filter(([k]) => k !== "key")
          .map(([k, v]) => `${k}="${v}"`)
          .join(" ")}/>`,
    )
    .join("");
  const dir = join(out, `${name}.imageset`);
  mkdirSync(dir);
  writeFileSync(
    join(dir, `${name}.svg`),
    `<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="#000000" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round">${body}</svg>\n`,
  );
  writeFileSync(
    join(dir, "Contents.json"),
    json({
      images: [{ filename: `${name}.svg`, idiom: "universal" }],
      info,
      properties: {
        "preserves-vector-representation": true,
        "template-rendering-intent": "template",
      },
    }),
  );
}
writeFileSync(
  join(here, "../App/DesignSystem/BrandIcons.generated.swift"),
  `// Made by scripts/gen-icons.mjs. SF Symbol names in code → the website's icons (Lucide).
enum BrandIconMap {
    static let lucide: [String: String] = [
${Object.entries(MAP)
  .map(([k, v]) => `        "${k}": "${v}",`)
  .join("\n")}
    ]
}
`,
);
console.log(`${new Set(Object.values(MAP)).size} icons`);
