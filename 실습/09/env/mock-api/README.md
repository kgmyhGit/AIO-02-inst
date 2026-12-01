# 하루마켓 모의 주문 API (강사용, 8장판)

> 6장판 서버에 **장애 주입, 집행 결과 조회, 뉴스 RSS**를 더한 것이다. 조회·집행 엔드포인트의 동작, 키, 집행 기록, 기준일, 계산 규칙은 [6장판 README](../../../../06/템플릿_가이드/env/mock-api/README.md)와 같다.
> 학생에게는 [`모의API_명세_장애.md`](../../configs/모의API_명세_장애.md)를 안내한다.

## 6장판과 달라진 것

| 항목 | 6장판 | 8장판 |
|---|---|---|
| 키 | 조회 키, 집행 키 | 관리 키 `MOCK_ADMIN_KEY`를 더 받는다. **주지 않아도 된다** |
| 엔드포인트 | 조회, 집행, `/health`, 연습 경로 | `/admin/faults`(`POST`, `GET`, `DELETE`), `GET /executions/{request_id}`(조회 키), `GET /practice/news/economy.xml`(키 없음)을 더한다 |
| 장애 | 없다 | 관리 키로 규칙을 넣으면 정해진 횟수만큼 429, 500, 503, 시간 초과, 응답 유실, 빈 RSS를 낸다 |

`GET /executions/{request_id}`는 그 요청 식별자로 집행한 결과가 있으면 200과 결과를, 없으면 404 `EXECUTION_NOT_FOUND`를 돌려준다. 읽기만 하며 집행 기록을 바꾸지 않는다. 응답이 유실된 집행을 재처리하기 전에 **이미 집행되었는지 확인하는** 데 쓴다(8장 이론 8.6절). `GET /practice/news/economy.xml`은 `data/news.json`의 가상 기사 8건을 RSS 2.0으로 돌려준다.
| 시작 조건 | 집행 키가 비었거나 조회 키와 같으면 시작하지 않는다 | 여기에 더해, 관리 키를 줄 때 조회 키나 집행 키와 같으면 시작하지 않는다 |

**기존 실습에 주는 영향은 없다.** `MOCK_ADMIN_KEY`를 주지 않으면 `/admin/faults`는 없는 경로(404)이고 나머지 동작은 6장판과 같다. 관리 키를 주더라도 규칙을 넣기 전에는 6장판과 같다. `/health`의 응답 형식도 바꾸지 않았다. 확인한 방법은 아래 "점검"에 있다.

| 파일 | 내용 |
|---|---|
| `server.py` | 서버. 6장판에 장애 주입, 집행 결과 조회, 뉴스 RSS를 더했다 |
| `check_api.py` | 점검 스크립트. 6장판의 점검 33개를 그대로 두고 8장 점검을 더했다 |
| `data/orders.csv`, `data/stock.csv`, `data/holidays.txt` | 6장판과 같다 |
| `data/news.json` | 8장에서 더했다. 뉴스 RSS가 돌려주는 가상 기사 8건 |
| `state/` | 빈 폴더(`.gitkeep`만 들어 있다). 컨테이너에서는 `mock_state` 볼륨이 이 자리에 연결된다. `mock-api` 폴더는 읽기 전용으로 연결되므로, 이 폴더가 없으면 Docker가 연결할 자리를 만들지 못해 "read-only file system" 오류로 모의 API가 시작하지 않는다. 지우지 않는다 |

## 실행

6장 폴더의 `mock-api`를 이 폴더로 바꾸고, `compose.yml`을 [8장판](../compose.yml)으로 바꾼다. 8장판 `compose.yml`은 6장판의 `mock-api` 서비스 `environment`에 아래 한 줄을 더했다. `.env`에는 [`환경변수_예시.env`](../환경변수_예시.env)대로 한 줄을 더한다.

```yaml
      # 관리 키. 장애 주입 규칙을 바꿀 때만 쓴다. 조회 키, 집행 키와 달라야 한다.
      MOCK_ADMIN_KEY: ${MOCK_ADMIN_KEY}
```

```text
MOCK_ADMIN_KEY=<직접 정한 관리 키>
```

시작 메시지 둘째 줄에 `장애 주입: 관리 엔드포인트 켜짐`이 보이면 된다. 관리 키를 주지 않았으면 `장애 주입: 꺼짐(MOCK_ADMIN_KEY 없음)`이다.

## 장애 규칙

규칙은 "어느 경로의 요청에, 어떤 장애를, 몇 번 낸다"이다. 요청 헤더 `X-API-Key`에 관리 키를 넣는다.

```bash
# 주문 조회에 500을 두 번 낸다
curl -X POST http://localhost:8000/admin/faults \
  -H "X-API-Key: <관리 키>" -H "Content-Type: application/json" \
  -d '{"target": "order", "fault": "500", "count": 2}'

# 남은 규칙과 지금까지 낸 장애 수를 본다
curl http://localhost:8000/admin/faults -H "X-API-Key: <관리 키>"

# 규칙을 모두 지운다
curl -X DELETE http://localhost:8000/admin/faults -H "X-API-Key: <관리 키>"
```

| 필드 | 필수 | 값 |
|---|---|---|
| `target` | 예 | `order`(주문 조회), `exchange-eligibility`(교환 가능 여부 조회), `refund`(환불 집행), `exchange`(교환 발송 집행), `news`(뉴스 RSS) |
| `fault` | 예 | 아래 표 |
| `count` | 아니오 | 장애를 낼 횟수. 1~100, 기본 1. 다 쓰면 규칙이 사라진다 |
| `order_id` | 아니오 | 이 주문번호의 요청에만 낸다. 없으면 대상 경로의 모든 요청 |
| `delay_seconds` | 아니오 | `timeout`, `lost_response`의 대기 시간(초). 1~300, 기본 30 |
| `retry_after` | 아니오 | `429`의 `Retry-After` 헤더 값(초). 0~300, 기본 2 |

| `fault` | 서버가 하는 일 | 집행 여부 |
|---|---|---|
| `429` | 429 `RATE_LIMITED`와 `Retry-After` 헤더를 돌려준다 | 아니오 |
| `500` | 500 `INTERNAL_ERROR`를 돌려준다 | 아니오 |
| `503` | 503 `SERVICE_UNAVAILABLE`을 돌려준다 | 아니오 |
| `timeout` | `delay_seconds`만큼 기다린 뒤 503을 돌려준다 | 아니오 |
| `lost_response` | 정상으로 처리하고 기록한 뒤 `delay_seconds`만큼 기다렸다가 응답한다 | **예** |
| `empty` | 기사가 0건인 정상 RSS(200)를 돌려준다. `target`이 `news`일 때만 쓴다 | 해당 없음 |

**`timeout`과 `lost_response`는 n8n 쪽에서 똑같이 보인다.** 두 경우 모두 n8n의 타임아웃이 `delay_seconds`보다 짧으면 응답을 받지 못한다. 그러나 `timeout`은 집행하지 않았고 `lost_response`는 집행했다. 이 차이를 요청한 쪽에서는 알 수 없다는 것이 8장의 "결과를 모르는 실패"다. `/health`의 `executions`로만 구분된다.

규칙을 여러 개 넣으면 먼저 넣은 것부터 쓴다. 장애는 **인증과 경로 확인을 통과한 요청에만** 낸다. 키가 틀린 요청은 규칙과 관계없이 401·403을 받고 규칙의 횟수도 줄지 않는다. 규칙은 메모리에만 두므로 컨테이너를 다시 시작하면 사라진다(집행 기록은 6장판과 같이 파일에 남는다).

## 점검

```bash
python check_api.py
```

서버를 두 번 띄워 점검한다.

| 순서 | 서버 설정 | 점검 | 결과(2026-09-29) |
|---|---|---|---|
| 1 | 관리 키 없음 | 6장판 점검 33개 + 8장 읽기 경로 6개 + 관리 엔드포인트가 404인지 5개 | 33/33, 6/6, 5/5 통과 |
| 2 | 관리 키 있음 | 6장판 점검 33개 + 8장 읽기 경로 6개 + 장애 주입 27개 | 33/33, 6/6, 27/27 통과 |

같은 서버를 Docker 컨테이너(`python:3.13-slim`)로 띄워 n8n 2.39.5에서 8장 워크플로우를 실행해 보기도 했다(2026-09-29). 2026-10에는 n8n 2.43.7에서 6장·8장 시험에 같은 서버를 썼다. 장애 주입, 집행 결과 조회, 뉴스 RSS가 n8n의 `HTTP Request`, `RSS Read` 노드와 함께 설계대로 동작했다.

장애 주입 점검에는 8장 실습의 핵심 장면이 들어 있다. 응답 유실 뒤 집행 건수가 늘었는지, 같은 `request_id`로 다시 보내면 `repeated: true`인지, **새 `request_id`로 보내면 환불이 한 번 더 집행되는지**를 확인한다.

기존 실습에 영향이 없는지는 **6장 폴더의 `check_api.py`를 고치지 않고** 이 서버에 실행해 확인했다(관리 키 없음·있음 두 경우 모두 33/33 통과, 2026-09-29, Python 3.14).

컨테이너로 실행 중인 서버를 점검하려면 주소와 키를 넘긴다. 관리 키까지 넘기면 장애 주입 점검도 한다. 이 점검은 집행 기록에 `APV-9001`~`APV-9002`, `APV-9101`~`APV-9104`를 남기므로 점검 뒤 집행 기록 볼륨을 지운다(6장판 README의 방법).

```bash
python check_api.py http://localhost:8000 <조회 키> <집행 키> <관리 키>
```
