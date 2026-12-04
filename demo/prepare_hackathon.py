"""Преобразует CSV организаторов в начальный набор для POST /admin/seed."""

import argparse
import csv
import json
import re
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


def label_ean13(code):
    require(re.fullmatch(r"[0-9]{13}", code), f"Некорректный формат EAN-13: {code}")
    payload = code[:12]
    checksum = -sum(int(digit) * (1 if index % 2 == 0 else 3) for index, digit in enumerate(payload)) % 10
    return f"{payload}{checksum}"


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
    catalog = []
    for row in products:
        sku, name, code = row["sku"], row["product_name"], row["barcode"]
        if names[name.casefold()] > 1:
            name = f"{name} ({sku})"
        catalog.append({"sku": sku, "name": name, "code": label_ean13(code)})
    unique((row["code"] for row in catalog), "EAN-13 на этикетках")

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
    require(all(row["sku"] == control["sku"] and row["expected_barcode"] == control["barcode"] for row in scenario),
            "Код или SKU в сценарии не совпадает с каталогом")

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
    args = parser.parse_args()
    try:
        fixture = prepare(args.dataset, args.other_product_sku)
        with args.output.open("x", encoding="utf-8") as target:
            json.dump(fixture, target, ensure_ascii=False, indent=2)
            target.write("\n")
    except (OSError, KeyError, ValueError, StopIteration) as error:
        parser.exit(1, f"Не удалось подготовить набор: {error}\n")


if __name__ == "__main__":
    main()
