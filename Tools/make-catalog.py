#!/usr/bin/env python3
"""Builds the filament list inside the app from the Open Filament Database (MIT license).

Usage: make-catalog.py <clone of OpenFilamentCollective/open-filament-database> <output folder>

One line per item, tab separated:
  B  brand
  F  material, product name, density, print temperature low, high, bed low, high
  V  color, hex, sizes, shop link.  A size is grams|diameter|empty spool grams|barcodes
"""
import json, os, re, sys, zlib, subprocess

source, out = sys.argv[1], sys.argv[2]
data = os.path.join(source, "data")

def load(*parts):
    path = os.path.join(*parts)
    return json.load(open(path, encoding="utf-8")) if os.path.exists(path) else None

def folders(*parts):
    path = os.path.join(*parts)
    return [name for name in sorted(os.listdir(path)) if os.path.isdir(os.path.join(path, name))]

def text(value):
    return re.sub(r"\s+", " ", str(value if value is not None else "")).strip()

def number(value):
    return "" if value is None else f"{value:g}"

def valid(code):
    """Checks the last digit, so that typing mistakes in the source are left out."""
    if not code.isdigit() or len(code) not in (8, 12, 13, 14) or int(code) == 0:
        return False
    digits = [int(c) for c in code.zfill(14)]
    return (10 - sum(d * (3 if i % 2 == 0 else 1) for i, d in enumerate(digits[:13])) % 10) % 10 == digits[13]

stores = {}
for name in folders(source, "stores"):
    store = load(source, "stores", name, "store.json")
    if store:
        stores[store["id"]] = store

def shop(sizes, brand):
    """The best link to buy it again: a shop that ships to the US first, without discontinued items."""
    best = (0, "")
    for size in sizes:
        for link in size.get("purchase_links") or []:
            url = link.get("url", "")
            if not url.startswith("https://") or len(url) > 220 or size.get("discontinued"):
                continue
            store = stores.get(link.get("store_id"), {})
            ships = store.get("ships_to") or []
            ships = [ships] if isinstance(ships, str) else ships
            score = 1 + 2 * ("US" in ships) + (size.get("diameter") == 1.75) + (brand.lower().replace(" ", "") in url.lower())
            if score > best[0]:
                best = (score, url)
    return best[1]

lines, counts = [], dict(brands=0, colors=0, sizes=0, barcodes=0, links=0)
for brand_folder in folders(data):
    brand = load(data, brand_folder, "brand.json")
    block = []
    for material_folder in folders(data, brand_folder):
        for product_folder in folders(data, brand_folder, material_folder):
            base = (data, brand_folder, material_folder, product_folder)
            product = load(*base, "filament.json")
            if not product:
                continue
            colors = []
            for color_folder in folders(*base):
                color, sizes = load(*base, color_folder, "variant.json"), load(*base, color_folder, "sizes.json")
                if not color or not sizes:
                    continue
                hexes = color.get("color_hex") or ""
                hexes = hexes if isinstance(hexes, str) else (hexes[0] if hexes else "")
                packed = []
                for size in sizes:
                    codes = {str(size.get(k)) for k in ("gtin", "ean", "barcode_identifier") if size.get(k)}
                    codes = sorted({c.lstrip("0") for c in codes if valid(c)})
                    counts["barcodes"] += len(codes)
                    packed.append("|".join([number(size.get("filament_weight")), number(size.get("diameter")), number(size.get("empty_spool_weight")), ",".join(codes)]))
                counts["colors"] += 1
                counts["sizes"] += len(packed)
                link = shop(sizes, brand["name"])
                counts["links"] += bool(link)
                colors.append("\t".join(["V", text(color["name"]), hexes.lstrip("#").upper()[:6], ";".join(packed), link]))
            if colors:
                low = lambda key: number(product.get("min_" + key) or product.get("max_" + key))
                high = lambda key: number(product.get("max_" + key) or product.get("min_" + key))
                block.append("\t".join(["F", material_folder, text(product["name"]), number(product.get("density")), low("print_temperature"), high("print_temperature"), low("bed_temperature"), high("bed_temperature")]))
                block += colors
    if block:
        counts["brands"] += 1
        lines += ["B\t" + text(brand["name"])] + block

raw = "\n".join(lines).encode()
packer = zlib.compressobj(9, zlib.DEFLATED, -15)
packed = packer.compress(raw) + packer.flush()
open(os.path.join(out, "filament-catalog.bin"), "wb").write(packed)
version = subprocess.check_output(["git", "-C", source, "log", "-1", "--format=%cs"], text=True).strip()
print(version, counts, f"{len(raw)} bytes, {len(packed)} packed")
