"""Подготавливает начальный набор или сверку штрихкодов по этикеткам организаторов."""

import argparse
import csv
import io
import json
import re
import subprocess
from collections import Counter
from pathlib import Path


def load_rows(dataset, name):
    with (dataset / "data" / f"{name}.csv").open(encoding="utf-8-sig", newline="") as source:
        return list(csv.DictReader(source))


def require(condition, message):
    if not condition:
        raise ValueError(message)


def unique(values, field):
    counts = Counter(values)
    require(all(value and count == 1 for value, count in counts.items()), f"Пустое или повторное поле {field}")
    return counts.keys()


def read_label_codes(dataset):
    try:
        from PIL import Image
        import zxingcpp
    except ImportError as error:
        raise ValueError("Для чтения PDF установите Pillow и zxing-cpp") from error

    pdf = dataset / "labels" / "product_EAN13_labels.pdf"
    info = subprocess.check_output(["pdfinfo", str(pdf)], stderr=subprocess.PIPE)
    pages = re.search(rb"^Pages:\s+(\d+)", info, re.MULTILINE)
    require(pages, "Не удалось определить число страниц с этикетками")
    codes = []
    for page in range(1, int(pages[1]) + 1):
        png = subprocess.check_output(
            ["pdftoppm", "-f", str(page), "-l", str(page), "-r", "240", "-png", "-singlefile", str(pdf)],
            stderr=subprocess.PIPE,
        )
        with Image.open(io.BytesIO(png)) as image:
            codes.extend(barcode.text for barcode in zxingcpp.read_barcodes(image, formats=zxingcpp.BarcodeFormat.EAN13))
    unique(codes, "EAN-13 на этикетках")
    return codes


def match_label_codes(products, codes):
    for row in products:
        require(re.fullmatch(r"[0-9]{13}", row["barcode"]), f"Некорректный код CSV для {row['sku']}")
    prefixes = set(unique((row["barcode"][:12] for row in products), "первые 12 цифр EAN-13 в CSV"))
    unique((code[:12] for code in codes), "первые 12 цифр EAN-13 на этикетках")
    by_prefix = {code[:12]: code for code in codes}
    missing, extra = prefixes - by_prefix.keys(), by_prefix.keys() - prefixes
    require(not missing and not extra,
            f"Не удалось сопоставить CSV с этикетками. Нет на этикетках: {sorted(missing)}. Лишние: {sorted(extra)}")
    return {row["sku"]: by_prefix[row["barcode"][:12]] for row in products}


def prepare(dataset, other_product_sku):
    products = load_rows(dataset, "products")
    locations = load_rows(dataset, "locations")
    inventory = load_rows(dataset, "inventory_initial")
    scenario = load_rows(dataset, "demo_scenario")

    unique((row["product_id"] for row in products), "product_id")
    skus = unique((row["sku"] for row in products), "sku")
    addresses = unique((row["location_id"] for row in locations), "location_id")
    product_by_id = {row["product_id"]: row for row in products}
    names = Counter(row["product_name"].casefold() for row in products)
    label_codes = match_label_codes(products, read_label_codes(dataset))
    catalog = []
    for row in products:
        sku, name = row["sku"], row["product_name"]
        if names[name.casefold()] > 1:
            name = f"{name} ({sku})"
        catalog.append({"sku": sku, "name": name, "code": label_codes[sku], "category": row.get("category") or None})

    cells = []
    for row in locations:
        address, zone = row["location_id"], row["zone"]
        aisle, rack, level = int(row["aisle"]), int(row["rack"]), int(row["level"])
        require(level == 1 and aisle > 0 and rack > 0 and address == f"{zone}-{aisle}-{rack}",
                f"Адрес не соответствует плоской схеме склада: {address}")
        require(row["initial_status"] in {"AVAILABLE", "EMPTY"},
                f"Неизвестный статус ячейки {address}: {row['initial_status']}")
        cells.append({"address": address, "zone": zone, "row": aisle, "column": rack})

    stock = Counter()
    for row in inventory:
        product = product_by_id[row["product_id"]]
        address, quantity = row["location_id"], int(row["quantity"])
        require(row["sku"] == product["sku"] and address in addresses and quantity > 0,
                f"Некорректный начальный остаток для {row['product_id']} в {address}")
        stock[product["sku"], address] += quantity

    move = next(row for row in scenario if row["task_type"] == "Перемещение")
    control = product_by_id[move["product_id"]]
    first, second = move["source_location_id"], move["target_location_id"]
    require(first in addresses and second in addresses and first != second, "Некорректные адреса сценария")
    require(not any(address in (first, second) for _, address in stock), "Ячейки сценария должны быть пустыми")
    require(other_product_sku in skus and other_product_sku != control["sku"], "Укажите другой SKU для проверки отказа")
    require(all(row["sku"] == control["sku"] for row in scenario), "SKU в сценарии не совпадает с каталогом")

    return {
        "warehouse": {"code": "HACKATHON", "name": "Склад Hack iN Home 2026"},
        "zones": [{"code": zone, "name": f"Зона {zone}"} for zone in sorted({cell["zone"] for cell in cells})],
        "cells": cells,
        "products": catalog,
        "openingStock": [{"sku": sku, "address": address, "quantity": quantity}
                         for (sku, address), quantity in stock.items()],
        "scenario": {"productSku": control["sku"], "otherProductSku": other_product_sku,
                     "fromAddress": first, "toAddress": second},
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("dataset", type=Path, help="Каталог набора организаторов с подкаталогом data")
    parser.add_argument("output", type=Path, help="Путь к новому JSON-файлу")
    parser.add_argument("--other-product-sku", default="SKU-0002", help="Товар для проверки неподходящего штрихкода")
    parser.add_argument("--barcodes-only", action="store_true", help="Подготовить тело POST /admin/barcodes")
    args = parser.parse_args()
    try:
        if args.barcodes_only:
            products = load_rows(args.dataset, "products")
            unique((row["sku"] for row in products), "sku")
            codes = match_label_codes(products, read_label_codes(args.dataset))
            fixture = {"products": [{"sku": sku, "code": code} for sku, code in codes.items()]}
        else:
            fixture = prepare(args.dataset, args.other_product_sku)
        with args.output.open("x", encoding="utf-8") as target:
            json.dump(fixture, target, ensure_ascii=False, indent=2)
            target.write("\n")
    except (OSError, KeyError, ValueError, StopIteration, subprocess.CalledProcessError) as error:
        parser.exit(1, f"Не удалось подготовить набор: {error}\n")


if __name__ == "__main__":
    main()
