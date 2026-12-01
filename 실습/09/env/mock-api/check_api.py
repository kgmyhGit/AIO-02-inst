"""모의 API 점검 스크립트 (강사용)

server.py를 임시 포트로 직접 실행해 명세의 요청과 응답을 대조한 뒤 서버를 끈다.
Docker 없이 Python만 있으면 된다.

    python check_api.py

컨테이너로 실행 중인 서버를 점검하려면 주소와 두 키를 넘긴다.

    python check_api.py http://localhost:8000 <MOCK_API_KEY 값> <MOCK_EXEC_KEY 값>

관리 키까지 넘기면 8장 장애 주입 점검도 한다.

    python check_api.py http://localhost:8000 <MOCK_API_KEY 값> <MOCK_EXEC_KEY 값> <MOCK_ADMIN_KEY 값>

6장 집행 점검은 서버에 집행 기록을 남긴다. 실행 중인 서버를 점검했다면
점검이 쓴 request_id(APV-9001, APV-9002, 8장 점검은 APV-91xx)가 기록에 남는다는 점에 주의한다.
실습 전에는 집행 기록 볼륨을 지우고 시작한다(README 참고).

인자 없이 실행하면 서버를 두 번 띄운다.
  1. 관리 키 없이: 4·6장 점검 전체 + 관리 엔드포인트가 꺼져 있는지(6장판과 같은 동작인지)
  2. 관리 키와 함께: 4·6장 점검 전체 + 8장 장애 주입 점검
"""

import json
import os
import socket
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent


def request(base, path, key, body=None):
    headers = {"X-API-Key": key} if key else {}
    data = None
    if body is not None:
        data = json.dumps(body).encode("utf-8")
        headers["Content-Type"] = "application/json"
    req = urllib.request.Request(base + path, headers=headers, data=data, method="POST" if data else "GET")
    try:
        with urllib.request.urlopen(req, timeout=10) as res:
            return res.status, json.loads(res.read())
    except urllib.error.HTTPError as err:
        return err.code, json.loads(err.read())


def run_checks(base, key, exec_key):
    results = []

    def check(name, condition):
        results.append(condition)
        print(("통과  " if condition else "실패  ") + name)

    def get(path, use_key=True, wrong=False):
        return request(base, path, ("wrong-key" if wrong else key) if use_key else None)

    def post(path, body, which="exec"):
        sent = {"exec": exec_key, "read": key, "none": None, "wrong": "wrong-key"}[which]
        return request(base, path, sent, body)

    def opt(value):
        return "?option=" + urllib.parse.quote(value)

    s, b = get("/health", use_key=False)
    check("health: 기준일 2026-09-10", s == 200 and b.get("as_of") == "2026-09-10")

    s, b = get("/orders/O-1002")
    check("O-1002: 출고 후 1영업일, 09-10~09-14 도착 예상", s == 200 and b["shipping"] == {
        "business_days_since_shipped": 1, "expected_delivery_from": "2026-09-10",
        "expected_delivery_to": "2026-09-14", "delay_check_required": False})
    s, b = get("/orders/O-1001")
    check("O-1001: 출고 후 6영업일, 지연 조사 대상", b["shipping"]["business_days_since_shipped"] == 6
          and b["shipping"]["delay_check_required"] is True)
    s, b = get("/orders/O-2005")
    check("O-2005: 09-10~09-11 출고 예정", b["shipping"] == {
        "expected_ship_from": "2026-09-10", "expected_ship_to": "2026-09-11", "ship_overdue": False})
    s, b = get("/orders/O-2008")
    check("O-2008: 출고 예정일 지남", b["shipping"]["ship_overdue"] is True)
    s, b = get("/orders/O-2009")
    check("O-2009: 배송 완료면 shipping은 null", b["shipping"] is None)
    s, b = get("/orders/O-9999")
    check("없는 주문: 404 ORDER_NOT_FOUND", s == 404 and b["error"]["code"] == "ORDER_NOT_FOUND")
    s, b = get("/orders/O-12")
    check("형식 오류: 400 INVALID_ORDER_ID", s == 400 and b["error"]["code"] == "INVALID_ORDER_ID")
    s, b = get("/orders/O-1002", wrong=True)
    check("틀린 키: 401 INVALID_API_KEY", s == 401 and b["error"]["code"] == "INVALID_API_KEY")
    s, b = get("/orders/O-9999", use_key=False)
    check("키 없음: 없는 주문이어도 401", s == 401)

    base_ex = "/orders/{}/exchange-eligibility"
    s, b = get(base_ex.format("O-2001") + opt("L"))
    check("E-1 O-2001 L: 교환 가능, 수령 후 4일, 재고 12", b["eligible"] and b["checks"]["days_since_delivery"] == 4
          and b["checks"]["exchange_deadline"] == "2026-09-13" and b["checks"]["stock"] == 12)
    s, b = get(base_ex.format("O-2002") + opt("네이비 M"))
    check("E-2 O-2002 네이비 M: 재고 없음", b["reasons"] == ["out_of_stock"])
    s, b = get(base_ex.format("O-2004") + opt("260"))
    check("E-3 O-2004 260: 기한 초과, 수령 후 13일", b["reasons"] == ["period_expired"])
    s, b = get(base_ex.format("O-2011") + opt("한 치수 큰 것"))
    check("E-4 O-2011 원문 표현: 제공하지 않는 옵션", b["reasons"] == ["option_not_offered"])
    s, b = get(base_ex.format("O-2011") + opt("250"))
    check("E-4 O-2011 250: 교환 가능, 재고 9", b["eligible"] and b["checks"]["stock"] == 9)
    s, b = get(base_ex.format("O-2015") + opt("그래이 엘"))
    check("E-5 O-2015 원문 표현: 제공하지 않는 옵션", b["reasons"] == ["option_not_offered"])
    s, b = get(base_ex.format("O-2015") + opt("그레이 L"))
    check("E-5 O-2015 그레이 L: 교환 가능, 재고 3", b["eligible"] and b["checks"]["stock"] == 3)
    s, b = get(base_ex.format("O-2099") + opt("L"))
    check("E-6 O-2099: 404", s == 404)
    s, b = get(base_ex.format("O-2001") + opt(""))
    check("옵션 없음: 400 OPTION_REQUIRED", s == 400 and b["error"]["code"] == "OPTION_REQUIRED")

    s, b = get("/practice/geocoding/v1/search?name=" + urllib.parse.quote("도쿄"), use_key=False)
    check("대체 경로 지명 검색: 도쿄", s == 200 and b["results"][0]["timezone"] == "Asia/Tokyo")
    s, b = get("/practice/forecast/v1/forecast?latitude=35.6&longitude=139.6&forecast_days=3", use_key=False)
    check("대체 경로 예보: 3일", s == 200 and len(b["daily"]["time"]) == 3)
    s, b = get("/practice/frankfurter/v2/rate/KRW/JPY", use_key=False)
    check("대체 경로 환율: KRW/JPY", s == 200 and b["quote"] == "JPY")

    # --- 6장 집행 엔드포인트 ---
    refund = "/orders/O-1004/refund"
    body1 = {"request_id": "APV-9001", "amount": 33000}

    s, b = post(refund, body1, "read")
    check("집행: 조회 키로 환불 요청은 403 FORBIDDEN", s == 403 and b["error"]["code"] == "FORBIDDEN")
    s, b = post(refund, body1, "none")
    check("집행: 키 없이 환불 요청은 401", s == 401 and b["error"]["code"] == "INVALID_API_KEY")
    s, b = request(base, "/orders/O-1004", exec_key)
    check("집행: 집행 키로 주문 조회는 401", s == 401 and b["error"]["code"] == "INVALID_API_KEY")

    s, b = post(refund, {"request_id": "9001", "amount": 1000})
    check("집행: request_id 형식 위반은 400", s == 400 and b["error"]["code"] == "INVALID_REQUEST_ID")
    s, b = post(refund, {"request_id": "APV-9003", "amount": 39001})
    check("집행: 주문 금액 초과는 400 AMOUNT_TOO_LARGE", s == 400 and b["error"]["code"] == "AMOUNT_TOO_LARGE")

    s, b = post(refund, body1)
    first_id = b.get("execution_id")
    check("집행: 집행 키로 환불 200, RFD- 집행 번호, repeated=false",
          s == 200 and str(first_id).startswith("RFD-") and b["repeated"] is False and b["amount"] == 33000)
    s, b = post(refund, body1)
    check("집행: 같은 request_id 반복은 같은 집행 번호에 repeated=true",
          s == 200 and b["execution_id"] == first_id and b["repeated"] is True)
    s, b = post("/orders/O-2001/exchange", {"request_id": "APV-9001", "option": "블루/L"})
    check("집행: 쓰인 request_id를 다른 주문에 쓰면 409", s == 409 and b["error"]["code"] == "REQUEST_ID_CONFLICT")

    s, b = post("/orders/O-2001/exchange", {"request_id": "APV-9002", "option": "블루/L"})
    check("집행: 교환 발송 200, EXG- 집행 번호",
          s == 200 and str(b.get("execution_id")).startswith("EXG-") and b["option"] == "블루/L")
    s, b = post("/orders/O-9999/refund", {"request_id": "APV-9004", "amount": 1000})
    check("집행: 없는 주문은 404 ORDER_NOT_FOUND", s == 404 and b["error"]["code"] == "ORDER_NOT_FOUND")

    s, b = get("/health", use_key=False)
    check("집행: health의 executions가 2건 이상", s == 200 and b.get("executions", 0) >= 2)

    print(f"\n{sum(results)} / {len(results)} 통과")
    return all(results)


# ---------------------------------------------------------------------------
# 8장 장애 주입 점검
# ---------------------------------------------------------------------------

def call(base, method, path, key=None, body=None, timeout=10):
    """(상태 코드, 본문, 헤더, 걸린 초)를 돌려준다. 응답이 제때 오지 않으면 상태 코드가 "timeout"이다."""
    headers = {"X-API-Key": key} if key else {}
    data = None
    if body is not None:
        data = json.dumps(body).encode("utf-8")
        headers["Content-Type"] = "application/json"
    req = urllib.request.Request(base + path, headers=headers, data=data, method=method)
    start = time.time()
    try:
        with urllib.request.urlopen(req, timeout=timeout) as res:
            return res.status, json.loads(res.read()), dict(res.headers), time.time() - start
    except urllib.error.HTTPError as err:
        return err.code, json.loads(err.read()), dict(err.headers), time.time() - start
    except (TimeoutError, socket.timeout):
        return "timeout", None, {}, time.time() - start
    except urllib.error.URLError as err:
        if isinstance(err.reason, (TimeoutError, socket.timeout)):
            return "timeout", None, {}, time.time() - start
        raise


def fetch_text(base, path):
    try:
        with urllib.request.urlopen(base + path, timeout=10) as res:
            return res.status, res.read().decode("utf-8"), res.headers.get("Content-Type", "")
    except urllib.error.HTTPError as err:
        return err.code, err.read().decode("utf-8"), err.headers.get("Content-Type", "")


def run_ch8_read_checks(base, key, exec_key):
    """8장에서 더한 읽기 경로. 관리 키와 관계없이 동작해야 한다."""
    results = []

    def check(name, condition):
        results.append(condition)
        print(("통과  " if condition else "실패  ") + name)

    s, text, ctype = fetch_text(base, "/practice/news/economy.xml")
    check("뉴스 RSS: 200, RSS 형식, 기사 8건", s == 200 and "rss" in ctype and text.count("<item>") == 8)

    call(base, "POST", "/orders/O-1008/refund", exec_key, {"request_id": "APV-9201", "amount": 1000})
    s, b, _, _ = call(base, "GET", "/executions/APV-9201", key)
    check("집행 조회: 집행한 request_id는 200과 집행 번호", s == 200 and str(b.get("execution_id")).startswith("RFD-")
          and b["order_id"] == "O-1008" and "repeated" not in b)
    s, b, _, _ = call(base, "GET", "/executions/APV-9299", key)
    check("집행 조회: 집행하지 않은 request_id는 404 EXECUTION_NOT_FOUND",
          s == 404 and b["error"]["code"] == "EXECUTION_NOT_FOUND")
    s, b, _, _ = call(base, "GET", "/executions/9201", key)
    check("집행 조회: 형식이 틀리면 400 INVALID_REQUEST_ID", s == 400 and b["error"]["code"] == "INVALID_REQUEST_ID")
    s, b, _, _ = call(base, "GET", "/executions/APV-9201", exec_key)
    check("집행 조회: 집행 키로는 401(조회 키로만 읽는다)", s == 401)
    before = call(base, "GET", "/health")[1]["executions"]
    call(base, "GET", "/executions/APV-9201", key)
    check("집행 조회: 읽기만 하고 집행 수를 바꾸지 않는다", call(base, "GET", "/health")[1]["executions"] == before)

    print(f"\n{sum(results)} / {len(results)} 통과")
    return all(results)


def run_admin_off_checks(base, key, exec_key):
    """관리 키 없이 띄운 서버에서 관리 엔드포인트가 없는 경로처럼 보이는지 확인한다."""
    results = []

    def check(name, condition):
        results.append(condition)
        print(("통과  " if condition else "실패  ") + name)

    body = {"target": "order", "fault": "500"}
    s, b, _, _ = call(base, "POST", "/admin/faults", "anything", body)
    check("관리 키 없음: POST /admin/faults는 404 NOT_FOUND", s == 404 and b["error"]["code"] == "NOT_FOUND")
    s, b, _, _ = call(base, "GET", "/admin/faults", "anything")
    check("관리 키 없음: GET /admin/faults는 404", s == 404)
    s, b, _, _ = call(base, "DELETE", "/admin/faults", "anything")
    check("관리 키 없음: DELETE /admin/faults는 404", s == 404)
    s, b, _, _ = call(base, "POST", "/admin/faults", key, body)
    check("관리 키 없음: 조회 키로도 404(장애가 설정되지 않는다)", s == 404)
    s, b, _, _ = call(base, "GET", "/orders/O-1002", key)
    check("관리 키 없음: 그 뒤 주문 조회는 정상 200", s == 200 and b["order_id"] == "O-1002")

    print(f"\n{sum(results)} / {len(results)} 통과")
    return all(results)


def run_fault_checks(base, key, exec_key, admin_key):
    results = []

    def check(name, condition):
        results.append(condition)
        print(("통과  " if condition else "실패  ") + name)

    def add(rule, use_key=admin_key):
        return call(base, "POST", "/admin/faults", use_key, rule)

    def executions():
        return call(base, "GET", "/health")[1]["executions"]

    call(base, "DELETE", "/admin/faults", admin_key)

    # --- 관리 엔드포인트 자체 ---
    s, b, _, _ = add({"target": "order", "fault": "500"}, use_key=None)
    check("관리: 키 없이 규칙 추가는 401", s == 401)
    s, b, _, _ = add({"target": "order", "fault": "500"}, use_key=key)
    check("관리: 조회 키로 규칙 추가는 401", s == 401)
    s, b, _, _ = add({"target": "orders", "fault": "500"})
    check("관리: 없는 target은 400 INVALID_TARGET", s == 400 and b["error"]["code"] == "INVALID_TARGET")
    s, b, _, _ = add({"target": "order", "fault": "404"})
    check("관리: 없는 fault는 400 INVALID_FAULT", s == 400 and b["error"]["code"] == "INVALID_FAULT")
    s, b, _, _ = add({"target": "order", "fault": "500", "count": 0})
    check("관리: count 0은 400", s == 400 and b["error"]["code"] == "INVALID_COUNT")

    # --- 조회 장애 ---
    s, b, _, _ = add({"target": "order", "fault": "500", "count": 2})
    check("관리: 규칙 추가는 201", s == 201 and b["added"]["count"] == 2)
    s1 = call(base, "GET", "/orders/O-1002", key)[0]
    s2, b2, _, _ = call(base, "GET", "/orders/O-1002", key)
    s3 = call(base, "GET", "/orders/O-1002", key)[0]
    check("조회 500 두 번: 500, 500 INTERNAL_ERROR 뒤 세 번째는 200",
          s1 == 500 and s2 == 500 and b2["error"]["code"] == "INTERNAL_ERROR" and s3 == 200)

    add({"target": "order", "fault": "429", "retry_after": 3})
    s, b, h, _ = call(base, "GET", "/orders/O-1002", key)
    check("조회 429: RATE_LIMITED와 Retry-After: 3", s == 429 and b["error"]["code"] == "RATE_LIMITED"
          and h.get("Retry-After") == "3")

    add({"target": "order", "fault": "503"})
    s, b, _, _ = call(base, "GET", "/orders/O-1002", key)
    check("조회 503: SERVICE_UNAVAILABLE", s == 503 and b["error"]["code"] == "SERVICE_UNAVAILABLE")

    add({"target": "order", "fault": "500"})
    s_wrong = call(base, "GET", "/orders/O-1002", "wrong-key")[0]
    s_right = call(base, "GET", "/orders/O-1002", key)[0]
    check("장애 규칙이 있어도 틀린 키는 401이고 규칙을 쓰지 않는다", s_wrong == 401 and s_right == 500)

    add({"target": "order", "fault": "500", "order_id": "O-2001"})
    s_other = call(base, "GET", "/orders/O-1002", key)[0]
    s_target = call(base, "GET", "/orders/O-2001", key)[0]
    check("order_id를 지정한 규칙은 그 주문에만 적용", s_other == 200 and s_target == 500)

    add({"target": "exchange-eligibility", "fault": "500"})
    s_order = call(base, "GET", "/orders/O-2001", key)[0]
    s_ex = call(base, "GET", "/orders/O-2001/exchange-eligibility?option=L", key)[0]
    check("exchange-eligibility 규칙은 교환 가능 여부 조회에만 적용", s_order == 200 and s_ex == 500)

    add({"target": "order", "fault": "timeout", "delay_seconds": 2})
    s, b, _, took = call(base, "GET", "/orders/O-1002", key, timeout=10)
    check("조회 timeout: 2초 기다린 뒤 503", s == 503 and took >= 1.9)

    add({"target": "order", "fault": "timeout", "delay_seconds": 3})
    s, _, _, took = call(base, "GET", "/orders/O-1002", key, timeout=1)
    check("조회 timeout: 요청한 쪽 타임아웃이 더 짧으면 응답을 받지 못한다", s == "timeout")
    time.sleep(2.5)

    # --- 집행 장애 ---
    refund = "/orders/O-1004/refund"
    before = executions()
    add({"target": "refund", "fault": "500"})
    s, b, _, _ = call(base, "POST", refund, exec_key, {"request_id": "APV-9101", "amount": 33000})
    check("환불 500: 500을 돌려주고 집행하지 않는다", s == 500 and executions() == before)
    s, b, _, _ = call(base, "POST", refund, exec_key, {"request_id": "APV-9101", "amount": 33000})
    check("환불 500 뒤 같은 request_id: 이번에 처음 집행된다(repeated=false)",
          s == 200 and b["repeated"] is False and executions() == before + 1)

    add({"target": "exchange", "fault": "timeout", "delay_seconds": 1})
    before = executions()
    s, b, _, _ = call(base, "POST", "/orders/O-2001/exchange", exec_key, {"request_id": "APV-9102", "option": "블루/L"})
    check("교환 timeout: 503을 돌려주고 집행하지 않는다", s == 503 and executions() == before)

    add({"target": "refund", "fault": "lost_response", "delay_seconds": 3})
    before = executions()
    s, _, _, _ = call(base, "POST", "/orders/O-1005/refund", exec_key,
                      {"request_id": "APV-9103", "amount": 1000}, timeout=1)
    check("환불 lost_response: 요청한 쪽은 응답을 받지 못한다", s == "timeout")
    check("환불 lost_response: 그래도 서버에서는 집행되었다(executions +1)", executions() == before + 1)
    time.sleep(2.5)
    s, b, _, _ = call(base, "POST", "/orders/O-1005/refund", exec_key, {"request_id": "APV-9103", "amount": 1000})
    first_id = b.get("execution_id")
    check("응답 유실 뒤 같은 request_id로 다시 보내면 repeated=true, 집행 수 그대로",
          s == 200 and b["repeated"] is True and executions() == before + 1)
    s2, b2, _, _ = call(base, "GET", "/executions/APV-9103", key)
    check("응답 유실 뒤 집행 조회로도 집행 번호를 확인할 수 있다", s2 == 200 and b2["execution_id"] == first_id)
    s, b, _, _ = call(base, "POST", "/orders/O-1005/refund", exec_key, {"request_id": "APV-9104", "amount": 1000})
    check("응답 유실 뒤 새 request_id로 보내면 두 번째 환불이 집행된다(중복 환불)",
          s == 200 and b["repeated"] is False and b["execution_id"] != first_id and executions() == before + 2)

    # --- 뉴스 RSS 장애 ---
    s, b, _, _ = add({"target": "order", "fault": "empty"})
    check("관리: empty는 news에만 쓸 수 있다(400)", s == 400 and b["error"]["code"] == "INVALID_FAULT")
    add({"target": "news", "fault": "empty"})
    s, text, _ = fetch_text(base, "/practice/news/economy.xml")
    check("뉴스 empty: 200이지만 기사가 0건", s == 200 and "<rss" in text and text.count("<item>") == 0)
    add({"target": "news", "fault": "500"})
    s, _, _ = fetch_text(base, "/practice/news/economy.xml")
    s2, text2, _ = fetch_text(base, "/practice/news/economy.xml")
    check("뉴스 500: 한 번 500 뒤 다시 8건", s == 500 and s2 == 200 and text2.count("<item>") == 8)

    # --- 정리 ---
    add({"target": "order", "fault": "500", "count": 5})
    s, b, _, _ = call(base, "GET", "/admin/faults", admin_key)
    check("관리: GET으로 남은 규칙과 낸 장애 수를 본다",
          s == 200 and len(b["rules"]) == 1 and b["injected"].get("order:500", 0) >= 4)
    s, b, _, _ = call(base, "DELETE", "/admin/faults", admin_key)
    s2 = call(base, "GET", "/orders/O-1002", key)[0]
    check("관리: DELETE로 규칙을 모두 지우면 조회가 정상으로 돌아온다", s == 200 and b["removed"] == 1 and s2 == 200)

    print(f"\n{sum(results)} / {len(results)} 통과")
    return all(results)


def start_server(port, env_extra, state):
    env = dict(os.environ)
    env.pop("MOCK_ADMIN_KEY", None)   # 점검하는 컴퓨터에 설정된 값이 섞이지 않게 한다
    env.update(PORT=port, MOCK_TODAY="2026-09-10", MOCK_STATE_DIR=state, **env_extra)
    server = subprocess.Popen([sys.executable, str(HERE / "server.py")], env=env)
    time.sleep(1.5)
    return server


def main():
    if len(sys.argv) == 5:
        base = sys.argv[1].rstrip("/")
        ok = run_checks(base, sys.argv[2], sys.argv[3])
        ok = run_ch8_read_checks(base, sys.argv[2], sys.argv[3]) and ok
        ok = run_fault_checks(base, sys.argv[2], sys.argv[3], sys.argv[4]) and ok
        sys.exit(0 if ok else 1)
    if len(sys.argv) == 4:
        sys.exit(0 if run_checks(sys.argv[1].rstrip("/"), sys.argv[2], sys.argv[3]) else 1)
    if len(sys.argv) == 3:
        sys.exit("6장부터는 집행 키도 넘겨야 한다: python check_api.py <주소> <조회 키> <집행 키>")

    port, key, exec_key, admin_key = "8765", "check-key", "check-exec-key", "check-admin-key"
    keys = {"MOCK_API_KEY": key, "MOCK_EXEC_KEY": exec_key}
    ok = True
    # 집행 기록은 임시 폴더에 남긴다. 점검할 때마다 빈 상태에서 시작해야
    # 중복 집행 항목(repeated=false로 시작하는지)을 확인할 수 있다.
    print("=== 1. 관리 키 없이(6장판과 같은 동작인지) ===")
    with tempfile.TemporaryDirectory() as state:
        server = start_server(port, keys, state)
        try:
            base = f"http://127.0.0.1:{port}"
            ok = run_checks(base, key, exec_key) and ok
            ok = run_ch8_read_checks(base, key, exec_key) and ok
            ok = run_admin_off_checks(base, key, exec_key) and ok
        finally:
            server.terminate()
            server.wait(timeout=5)

    print("\n=== 2. 관리 키와 함께(8장 장애 주입) ===")
    with tempfile.TemporaryDirectory() as state:
        server = start_server(port, dict(keys, MOCK_ADMIN_KEY=admin_key), state)
        try:
            base = f"http://127.0.0.1:{port}"
            ok = run_checks(base, key, exec_key) and ok
            ok = run_ch8_read_checks(base, key, exec_key) and ok
            ok = run_fault_checks(base, key, exec_key, admin_key) and ok
        finally:
            server.terminate()
            server.wait(timeout=5)
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
