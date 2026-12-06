"""Проверяет API склада на чистой копии демонстрационной инфобазы."""

import argparse
import base64
import json
import os
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime
from pathlib import Path
from threading import Barrier
from urllib.error import HTTPError
from urllib.parse import quote, urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener
from uuid import uuid4


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


class Api:
    def __init__(self, base_url, two_workers=False):
        self.base_url = base_url.rstrip("/")
        self.auth = {}
        roles = ["OPERATOR", "WORKER", "ADMIN"]
        if two_workers:
            roles.append("WORKER2")
        for role in roles:
            user = os.environ.get(f"WMS_{role}_USER")
            password = os.environ.get(f"WMS_{role}_PASSWORD")
            if not user or not password:
                raise ValueError(f"Задайте WMS_{role}_USER и WMS_{role}_PASSWORD")
            token = base64.b64encode(f"{user}:{password}".encode()).decode("ascii")
            self.auth[role] = f"Basic {token}"

    def call(self, role, path, *, body=None, raw=None, key=None, status=200, error=None):
        headers = {"Accept": "application/json"}
        if role:
            headers["Authorization"] = self.auth[role]
        if body is not None:
            raw = json.dumps(body, ensure_ascii=False).encode()
        if raw is not None:
            headers["Content-Type"] = "application/json"
        if key is not None:
            headers["Idempotency-Key"] = key
        request = Request(self.base_url + path, headers=headers, data=raw)
        try:
            response = build_opener(NoRedirect()).open(request, timeout=30)
        except HTTPError as exc:
            response = exc
        with response:
            content = response.read()
            check(
                response.status in status if isinstance(status, tuple) else response.status == status,
                f"{request.get_method()} {path}: ожидался статус {status}, получен {response.status}: {content[:240]!r}",
            )
            if not role:
                return response.status
            check(
                response.headers.get_content_type() == "application/json",
                f"{path}: ожидался application/json, получено {response.headers.get_content_type()}: {content[:240]!r}",
            )
        result = json.loads(content)
        if error:
            check(result["code"] == error and result["message"], f"{path}: ожидалась ошибка {error}, получено {result}")
        return result


def check(condition, message):
    if not condition:
        raise AssertionError(message)


def task(api, operation, product, quantity, source=None, target=None):
    return api.call(
        "OPERATOR", "/tasks", status=201,
        body={"type": operation, "productId": product, "plannedQty": quantity, "from": source, "to": target},
    )


def confirm(api, assignment, quantity, *, role="WORKER", code=None, key=None, status=200, error=None):
    body = {"actualQty": quantity, "from": assignment["from"], "to": assignment["to"]}
    if code is not None:
        body["code"] = code
    return api.call(role, f"/tasks/{assignment['id']}/confirm", body=body,
                    key=key or str(uuid4()), status=status, error=error)


def quantity_at(api, address, product):
    result = api.call("OPERATOR", f"/cells/{address}")
    check(result["address"] == address, "Ответ содержит неверный адрес ячейки")
    return sum(row["quantity"] for row in result["items"] if row["productId"] == product)


def snapshot(api, first, second, product):
    return (quantity_at(api, first, product), quantity_at(api, second, product), len(api.call("OPERATOR", "/operations")))


def concurrent_calls(first, second):
    start = Barrier(2)

    def synchronized(call):
        start.wait(timeout=10)
        return call()

    with ThreadPoolExecutor(max_workers=2) as pool:
        futures = [pool.submit(synchronized, call) for call in (first, second)]
        return [future.result() for future in futures]


def employee(row):
    return tuple(row[field] for field in ("employeeId", "employeeLastName", "employeeFirstName"))


def check_concurrent_start(api, assignment):
    start_path = f"/tasks/{assignment['id']}/start"
    workers = ("WORKER", "WORKER2")
    for role in workers:
        check(assignment in api.call(role, "/tasks?status=OPEN"), "Кладовщику не видно свободное задание")
        check(assignment not in api.call(role, "/tasks?mine=true"), "Свободное задание попало в личный список")
    api.call("OPERATOR", start_path, body={}, status=403, error="FORBIDDEN")
    api.call("WORKER", start_path, body={"employeeId": str(uuid4())}, status=400, error="INVALID_FIELD")
    first, second = concurrent_calls(
        lambda: api.call(workers[0], start_path, body={}, status=(200, 404)),
        lambda: api.call(workers[1], start_path, body={}, status=(200, 404)),
    )
    if first.get("id") == assignment["id"]:
        owner, other, started, rejected = workers[0], workers[1], first, second
    else:
        owner, other, started, rejected = workers[1], workers[0], second, first
    check(started.get("status") == "OPEN" and rejected.get("code") == "TASK_NOT_FOUND",
          "Ровно один кладовщик должен получить задание")
    check(all(employee(started)) and started["actualQty"] is None, "Исполнитель или план записан неверно")
    check(api.call(owner, start_path, body={}) == started, "Повторный старт изменил задание")
    check(started in api.call(owner, "/tasks?mine=true&status=OPEN"), "В личном списке отсутствует начатое задание")
    check(started in api.call("OPERATOR", "/tasks?status=OPEN"), "Оператору не виден исполнитель задания")
    check(all(row["id"] != assignment["id"] for row in api.call(other, "/tasks")), "Чужое задание видно в списке")
    api.call(other, f"/tasks/{assignment['id']}/scan", body={"code": "unknown"}, status=404, error="TASK_NOT_FOUND")
    confirm(api, assignment, assignment["plannedQty"], role=other, status=404, error="TASK_NOT_FOUND")
    return owner, other, started


def check_release(api, create, second_address):
    before = snapshot(api, create["to"], second_address, create["productId"])
    for value in (None, 1, "true"):
        api.call("OPERATOR", "/tasks", body=dict(create, urgent=value), status=400, error="INVALID_FIELD")
    normal = api.call("OPERATOR", "/tasks", body=dict(create, urgent=False), status=201)
    check(normal["urgent"] is False, "Явное false не сохранилось")
    task_row = api.call("OPERATOR", "/tasks", body=dict(create, urgent=True), status=201)
    check(task_row["urgent"] is True and task_row["assignmentId"] is None, "Срочное задание создано неверно")
    path = f"/tasks/{task_row['id']}"
    started = api.call("WORKER", path + "/start", body={})
    token = {"assignmentId": started["assignmentId"]}
    check(started["urgent"] is True and started["assignmentId"], "При старте потеряна срочность или назначение")
    api.call("ADMIN", path + "/release", body=token, status=403, error="FORBIDDEN")
    api.call(None, path + "/release", body=token, status=(401, 403))
    api.call("OPERATOR", path + "/release", body={}, status=400, error="INVALID_FIELD")
    if "WORKER2" in api.auth:
        api.call("WORKER2", path + "/release", body=token, status=404, error="TASK_NOT_FOUND")
    released = api.call("OPERATOR", path + "/release", body=token)
    check(released == task_row, "Снятие исполнителя изменило план задания")
    check(released in api.call("WORKER", "/tasks?status=OPEN"), "Освобождённое задание не видно кладовщику")
    check(all(row["id"] != released["id"] for row in api.call("WORKER", "/tasks?mine=true")),
          "Освобождённое задание осталось в личном списке")
    api.call("WORKER", path + "/scan", body={"code": "old"}, status=409, error="TASK_START_REQUIRED")
    confirm(api, released, 1, status=409, error="TASK_START_REQUIRED")

    role = "WORKER2" if "WORKER2" in api.auth else "WORKER"
    restarted = api.call(role, path + "/start", body={})
    check(restarted["assignmentId"] != started["assignmentId"], "Повторный захват сохранил старое назначение")
    api.call("OPERATOR", path + "/release", body=token, status=409, error="ASSIGNMENT_CHANGED")
    check(restarted in api.call(role, "/tasks?mine=true"), "Запоздавший запрос снял новое назначение")
    released = api.call(role, path + "/release", body={"assignmentId": restarted["assignmentId"]})
    check(released == task_row, "Отказ кладовщика изменил план задания")
    check(snapshot(api, create["to"], second_address, create["productId"]) == before,
          "Снятие исполнителя изменило остатки или журнал")
    print("Проверены срочность, снятие исполнителя, отказ кладовщика и устаревшие запросы")


def warehouse_checks(api, fixture):
    api.call(None, "/cells", status=(401, 403))
    api.call("WORKER", "/admin/seed", body=fixture, status=403, error="FORBIDDEN")
    check(api.call("OPERATOR", "/cells") == [], "Для прогона нужна отдельная чистая инфобаза")
    broken = dict(fixture, cells=fixture["cells"] + [fixture["cells"][0]])
    api.call("ADMIN", "/admin/seed", body=broken, status=400, error="INVALID_SEED")
    check(api.call("OPERATOR", "/cells") == [], "Некорректный набор изменил инфобазу")
    alternate = fixture["openingStock"][0]
    blocked_address = next(
        cell["address"] for cell in reversed(fixture["cells"])
        if all(stock["address"] != cell["address"] for stock in fixture["openingStock"])
        and cell["address"] not in (fixture["scenario"]["fromAddress"], fixture["scenario"]["toAddress"])
    )
    fixture["cells"] = [
        dict(cell, available=False) if cell["address"] == blocked_address else cell
        for cell in fixture["cells"]
    ]
    scenario = fixture["scenario"]
    control_sku = scenario["productSku"]
    old_code = "OLD-WMS-CONTROL"
    by_sku = {row["sku"]: row for row in fixture["products"]}
    item = by_sku[control_sku]
    category = item.get("category") or "Упаковка"
    seed_fixture = dict(fixture, products=[dict(item, code=old_code, category=category) if item["sku"] == control_sku else item
                                          for item in fixture["products"]])
    seeded = api.call("ADMIN", "/admin/seed", body=seed_fixture)
    check(api.call("ADMIN", "/admin/seed", body=seed_fixture) == seeded, "Повтор загрузки изменил результат")
    check(seeded["cells"] == len(fixture["cells"]), "Неверное количество загруженных ячеек")
    products = {row["name"]: row for row in api.call("OPERATOR", "/products")}
    check(all(products[row["name"]]["category"] == row.get("category") for row in seed_fixture["products"]),
          "Категории в каталоге не совпали с загруженными")
    catalog = {name: row["id"] for name, row in products.items()}
    found = api.call("OPERATOR", f"/products?query={quote(item['name'])}")
    check(products[item["name"]] in found, "Поиск по названию не вернул товар с категорией")
    first, second = scenario["fromAddress"], scenario["toAddress"]
    product, code = catalog[item["name"]], item["code"]
    wrong_code = by_sku[scenario["otherProductSku"]]["code"]
    create = {"type": "PUTAWAY", "productId": product, "plannedQty": 10, "from": None, "to": first}
    check_release(api, create, second)

    api.call("WORKER", "/tasks", body=create, status=403, error="FORBIDDEN")
    api.call("OPERATOR", "/tasks", raw=b"{", status=400, error="INVALID_JSON")
    api.call("OPERATOR", "/tasks", body=dict(create, to=blocked_address), status=400, error="INVALID_ADDRESS")
    api.call("OPERATOR", "/tasks", body=dict(create, type="MOVE", **{"from": first}), status=400, error="INVALID_ADDRESS")
    api.call("WORKER", "/cells/UNKNOWN-ADDRESS", status=404, error="CELL_NOT_FOUND")
    placement = task(api, "PUTAWAY", product, 10, target=first)
    check(placement["status"] == "OPEN" and placement["actualQty"] is None, "При создании задания должен сохраняться только план")
    check(employee(placement) == (None, None, None), "У нового задания появился исполнитель")
    check(placement["startedAt"] is None, "У нового задания появилось время начала")
    check(any(row["id"] == placement["id"] for row in api.call("WORKER", "/tasks?status=OPEN")), "Открытое задание отсутствует в списке")
    check(placement["urgent"] is False, "При пропуске urgent по умолчанию ожидается false")
    placement_path = f"/tasks/{placement['id']}/confirm"
    placement_scan = f"/tasks/{placement['id']}/scan"
    api.call("WORKER", placement_scan, body={"code": wrong_code}, status=409, error="WRONG_PRODUCT")
    check(api.call("WORKER", placement_scan, body={"code": old_code})["productId"] == product, "Штрихкод размещения не проверен")
    payload = {"actualQty": 10, "from": None, "to": first}
    api.call("OPERATOR", placement_path, body=payload, key=str(uuid4()), status=403, error="FORBIDDEN")
    api.call("WORKER", placement_path, body=payload, status=400, error="INVALID_IDEMPOTENCY_KEY")
    api.call("WORKER", placement_path, body=dict(payload, to=second), key=str(uuid4()),
             status=400, error="INVALID_ADDRESS")
    for bad_quantity in (0, -1, 1.5, True, "10", 11, 1000000000):
        confirm(api, placement, bad_quantity, status=400, error="INVALID_QUANTITY")
    check(snapshot(api, first, second, product) == (0, 0, 0), "Отклонённое размещение изменило остатки или журнал")

    key = str(uuid4())
    confirm(api, placement, 10, code=wrong_code, status=409, error="WRONG_PRODUCT")
    done = confirm(api, placement, 10, code=old_code, key=key)
    retry = api.call("WORKER", placement_path, body={"to": first, "from": None, "actualQty": 10, "code": old_code}, key=key)
    check(retry == done and done["status"] == "DONE", "Повтор после потери ответа вернул другой результат")
    check(done["employeeId"], "Подтверждение свободного задания не сохранило исполнителя")
    check(done["startedAt"] is None, "Прямое подтверждение записало время начала")
    confirm(api, placement, 9, key=key, status=409, error="KEY_REUSED")
    confirm(api, placement, 10, status=409, error="TASK_ALREADY_COMPLETED")
    check(snapshot(api, first, second, product) == (10, 0, 1), "Неверный результат размещения")

    movement = task(api, "MOVE", product, 4, source=first, target=second)
    movement_scan = f"/tasks/{movement['id']}/scan"
    check(api.call("WORKER", movement_scan, body={"code": old_code})["productId"] == product, "Штрихкод перемещения не проверен")
    second_worker = "WORKER2" if "WORKER2" in api.auth else "WORKER"
    if second_worker == "WORKER2":
        owner, other, started = check_concurrent_start(api, movement)
        check(snapshot(api, first, second, product) == (10, 0, 1), "Старт или отказ изменил остатки или журнал")
        move_key = str(uuid4())
        moved = confirm(api, movement, 4, role=owner, key=move_key)
        check(employee(moved) == employee(started), "При проведении изменился исполнитель")
        check(moved["startedAt"] == started["startedAt"], "При проведении изменилось время начала")
        check(confirm(api, movement, 4, role=owner, key=move_key) == moved, "Повтор владельца изменил ответ")
        confirm(api, movement, 4, role=other, key=move_key, status=404, error="TASK_NOT_FOUND")
    else:
        start_path = f"/tasks/{movement['id']}/start"
        started = api.call("WORKER", start_path, body={})
        check(api.call("WORKER", start_path, body={}) == started, "Повторный старт изменил задание")
        moved = confirm(api, movement, 4)
        check(moved["startedAt"] == started["startedAt"], "При проведении изменилось время начала")
    check(started["startedAt"] and started["startedAt"].endswith("Z"), "Время начала должно быть записано в UTC")
    check(snapshot(api, first, second, product) == (6, 4, 2), "Перемещение должно обновить обе ячейки")
    check_barcode_repair(api, control_sku, product, item["name"], category, old_code, code, wrong_code)
    check(snapshot(api, first, second, product) == (6, 4, 2), "Обновление штрихкода изменило остатки или журнал")
    picking = task(api, "PICK", product, 3, source=second)
    scan_path = f"/tasks/{picking['id']}/scan"
    api.call("WORKER", scan_path, body={"code": "unknown"}, status=404, error="UNKNOWN_CODE")
    api.call("WORKER", scan_path, body={"code": wrong_code}, status=409, error="WRONG_PRODUCT")
    confirm(api, picking, 3, code=wrong_code, status=409, error="WRONG_PRODUCT")
    check(snapshot(api, first, second, product) == (6, 4, 2), "Ошибочное сканирование изменило остатки")
    check(picking in api.call(second_worker, "/tasks?status=OPEN"), "Ошибочный скан закрепил задание")
    check(api.call(second_worker, scan_path, body={"code": code})["productId"] == product, "Корректная этикетка отклонена")
    picked_task = next(row for row in api.call(second_worker, "/tasks?mine=true&status=OPEN") if row["id"] == picking["id"])
    picked = confirm(api, picking, 3, role=second_worker, code=code)
    check(employee(picked) == employee(picked_task), "Сканирование и подтверждение указали разных исполнителей")
    check(picked["startedAt"] and picked["startedAt"] == picked_task["startedAt"],
          "Сканирование не сохранило время начала отбора")
    completed = {row["id"]: row for row in api.call("OPERATOR", "/tasks?status=DONE")}
    check(completed[picked["id"]]["startedAt"] == picked["startedAt"],
          "В списке выполненных заданий потерялось время начала")
    operation = next(row for row in api.call("OPERATOR", "/operations") if row["taskId"] == picked["id"])
    check(datetime.fromisoformat(operation["completedAt"]) >= datetime.fromisoformat(picked["startedAt"]),
          "Время завершения раньше времени начала")
    shortfall = task(api, "PICK", product, 2, source=second)
    error = confirm(api, shortfall, 2, code=code, status=409, error="INSUFFICIENT_STOCK")
    check(error["requestedQuantity"] == 2 and error["availableQuantity"] == 1, "Неверные данные о нехватке товара")
    check(snapshot(api, first, second, product) == (6, 1, 3), "Ожидались остатки 6/1 и три операции")
    if second_worker == "WORKER2":
        check(all(employee(done)) and all(employee(picked)), "У тестовых пользователей должно быть полное имя")
        check(done["employeeId"] != picked["employeeId"], "Двум кладовщикам выдан один идентификатор")
        journal = api.call("OPERATOR", "/operations")
        for role, completed in (("WORKER", done), (second_worker, picked)):
            own_rows = [row for row in journal if row["employeeId"] == completed["employeeId"]]
            check(api.call(role, "/operations") == own_rows, "Личный журнал содержит чужие операции")
            check({row["id"] for row in api.call(role, "/tasks?mine=true&status=DONE")} == {row["taskId"] for row in own_rows},
                  "Личные выполненные задания не совпадают с журналом")
            check(any(row["taskId"] == completed["id"] and employee(row) == employee(completed) for row in own_rows),
                  "В журнале отсутствуют данные исполнителя")
        print("Проверены одновременный старт, доступ двух кладовщиков и данные исполнителя в журнале")
    check(
        any(row["address"] == first and row["quantity"] == 6 for row in api.call("WORKER", f"/stock?productId={product}")),
        "В остатках нет альтернативной ячейки",
    )
    print("Проверены роли, ошибочный ввод, закрытая ячейка, загрузка, три операции, нехватка и повторы")

    alternate_product = catalog[by_sku[alternate["sku"]]["name"]]
    alternate_code = by_sku[alternate["sku"]]["code"]
    alternate_address = alternate["address"]
    available = quantity_at(api, alternate_address, alternate_product)
    check(available >= 1, "В ячейке для проверки конкуренции нужен остаток")
    amount = available // 2 + 1
    order1 = task(api, "PICK", alternate_product, amount, source=alternate_address)
    order2 = task(api, "PICK", alternate_product, amount, source=alternate_address)
    result = concurrent_calls(
        lambda: confirm(api, order1, amount, code=alternate_code, status=(200, 409)),
        lambda: confirm(api, order2, amount, code=alternate_code, status=(200, 409)),
    )
    check(
        sum(row.get("status") == "DONE" for row in result) == 1
        and sum(row.get("code") == "INSUFFICIENT_STOCK" for row in result) == 1,
        f"Параллельные операции вернули неверные результаты: {result}",
    )
    check(quantity_at(api, alternate_address, alternate_product) == available - amount, "Параллельный отбор нарушил остаток")
    check(len(api.call("OPERATOR", "/operations")) == 4, "Параллельный отбор изменил журнал неверно")
    double_click = task(api, "PUTAWAY", alternate_product, 1, target=alternate_address)
    same_key = str(uuid4())
    a, b = concurrent_calls(lambda: confirm(api, double_click, 1, key=same_key),
                            lambda: confirm(api, double_click, 1, key=same_key))
    check(a == b and a["status"] == "DONE", "Одновременный повтор вернул разные результаты")
    check(quantity_at(api, alternate_address, alternate_product) == available - amount + 1, "Повтор изменил остаток дважды")
    check(len(api.call("OPERATOR", "/operations")) == 5, "Повтор добавил дубликат в журнал")
    print("Проверены параллельный отбор и одновременный повтор")


def check_barcode_repair(api, sku, product, name, category, old_code, code, other_code):
    path = "/admin/barcodes"
    payload = {"products": [{"sku": sku, "code": code}]}
    api.call("WORKER", path, body=payload, status=403, error="FORBIDDEN")
    api.call("OPERATOR", path, body=payload, status=403, error="FORBIDDEN")
    api.call("ADMIN", path, body={"products": payload["products"] * 2}, status=400, error="INVALID_BARCODES")
    api.call("ADMIN", path, body={"products": [{"sku": sku, "code": other_code}]}, status=409, error="BARCODE_CONFLICT")
    api.call("ADMIN", path, body={"products": payload["products"] + [{"sku": "UNKNOWN-WMS-SKU", "code": "UNKNOWN-WMS-CODE"}]},
             status=404, error="PRODUCT_NOT_FOUND")
    api.call("WORKER", f"/products?barcode={quote(code)}", status=404, error="UNKNOWN_CODE")
    old_result = api.call("WORKER", f"/products?barcode={quote(old_code)}")
    check(old_result == [{"id": product, "name": name, "barcode": old_code, "category": category}],
          "Поиск по старой этикетке не вернул товар с категорией")
    check(api.call("ADMIN", path, body=payload) == {"updated": 1, "unchanged": 0}, "Код этикетки не сохранён")
    check(api.call("ADMIN", path, body=payload) == {"updated": 0, "unchanged": 1}, "Повтор обновления изменил товар")
    api.call("WORKER", f"/products?barcode={quote(old_code)}", status=404, error="UNKNOWN_CODE")
    api.call("WORKER", f"/products?query=example&barcode={quote(code)}", status=400, error="INVALID_QUERY")
    spaced_code = quote(f" {code} ")
    result = api.call("WORKER", f"/products?barcode={spaced_code}")
    check(result == [{"id": product, "name": name, "barcode": code, "category": category}],
          "Поиск по готовой этикетке не вернул прежний товар с категорией")
    print("Проверены поиск по этикетке, замена старого штрихкода, откат, права и повтор запроса")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("base_url", help="Базовый URL склада с окончанием /hs/wms")
    parser.add_argument("--fixture", type=Path, default=Path(__file__).with_name("warehouse.json"),
                        help="Набор начальных остатков, по умолчанию warehouse.json из demo")
    parser.add_argument("--two-workers", action="store_true", help="Проверить персональные задания с двумя кладовщиками")
    args = parser.parse_args()
    parsed = urlsplit(args.base_url)
    if parsed.scheme != "https" and not (parsed.scheme == "http" and parsed.hostname in ("localhost", "127.0.0.1", "::1")):
        parser.error("Используйте HTTPS или HTTP на loopback для локального прогона")
    if parsed.username or parsed.password or parsed.query or parsed.fragment or not parsed.hostname:
        parser.error("Укажите адрес без учётных данных, строки запроса и фрагмента")
    fixture = json.loads(args.fixture.read_text(encoding="utf-8-sig"))
    warehouse_checks(Api(args.base_url, two_workers=args.two_workers), fixture)


if __name__ == "__main__":
    main()
