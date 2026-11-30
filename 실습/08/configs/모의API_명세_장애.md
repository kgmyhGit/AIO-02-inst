# 하루마켓 주문 API 명세: 장애 연습과 집행 결과 조회

> 교재 8장 실습용이다. 4장 [`모의API_명세.md`](../../../04/템플릿_가이드/configs/모의API_명세.md)의 조회 요청과 6장 [`모의API_명세_집행.md`](../../../06/템플릿_가이드/configs/모의API_명세_집행.md)의 집행 요청에 **세 가지**를 더한 부분만 적는다.
> 앞 장의 요청은 모두 그대로 동작한다. 이 문서만 보고 장애를 넣고 빼고, 집행 결과를 조회할 수 있어야 한다.

## 1. 8장에서 더한 것

| 기능 | 주소 | 키 | 하는 일 |
|---|---|---|---|
| **장애 규칙** | `POST`, `GET`, `DELETE /admin/faults` | 관리 키 | 정해진 경로의 요청에 정해진 횟수만큼 장애를 낸다 |
| **집행 결과 조회** | `GET /executions/{request_id}` | 조회 키 | 그 요청 식별자로 집행한 결과가 있는지 읽기만 한다 |
| **경제 뉴스 RSS** | `GET /practice/news/economy.xml` | 없음 | 실습 8-1에서 읽는 가상 경제 뉴스 8건 |

**장애 규칙은 연습을 위한 기능이다.** 실제 서비스는 장애가 언제 날지 알려 주지 않고, 장애를 일으키는 주소도 없다. 실제 서비스에 없는 기능이라 관리 키라는 세 번째 키를 따로 두었다.

## 2. 세 가지 키

| 자격 증명 이름(권장) | 헤더 이름 | 값 | 쓰는 곳 |
|---|---|---|---|
| 하루마켓 주문 API | `X-API-Key` | `.env`의 `MOCK_API_KEY` | 주문 조회, 교환 가능 여부 조회, **집행 결과 조회** |
| 하루마켓 집행 API | `X-API-Key` | `.env`의 `MOCK_EXEC_KEY` | 환불 집행, 교환 발송 집행 |
| 하루마켓 관리 API | `X-API-Key` | `.env`의 `MOCK_ADMIN_KEY` | 장애 규칙 넣기, 보기, 지우기 |

집행 결과 조회는 **조회 키로 읽는다.** 집행한 결과를 읽기만 하고 아무것도 바꾸지 않기 때문이다. 집행 키로 부르면 401을 받는다. 재처리 워크플로우가 결과를 확인할 때 집행 키가 필요 없다는 뜻이다.

`.env`에 `MOCK_ADMIN_KEY`가 없으면 장애 규칙 기능이 꺼지고 `/admin/faults`는 404를 돌려준다. 나머지는 6장과 같다.

## 3. 장애 규칙

### 3-1. 규칙 넣기

```text
POST /admin/faults
X-API-Key: <MOCK_ADMIN_KEY 값>
Content-Type: application/json
```

**요청 본문 예시**(주문 O-1012를 조회하는 요청에 500을 다섯 번 낸다)

```json
{
  "target": "order",
  "fault": "500",
  "count": 5,
  "order_id": "O-1012"
}
```

| 필드 | 필수 | 값 | 설명 |
|---|---|---|---|
| `target` | 예 | `order`, `exchange-eligibility`, `refund`, `exchange`, `news` | 장애를 낼 경로. 차례로 주문 조회, 교환 가능 여부 조회, 환불 집행, 교환 발송 집행, 경제 뉴스 RSS |
| `fault` | 예 | 아래 3-2절 | 낼 장애의 종류 |
| `count` | 아니오 | 1~100, 기본 1 | 이 규칙으로 장애를 낼 횟수. 다 쓰면 규칙이 사라진다 |
| `order_id` | 아니오 | `O-` 뒤 숫자 네 자리 | 이 주문의 요청에만 장애를 낸다. 없으면 대상 경로의 모든 요청 |
| `delay_seconds` | 아니오 | 1~300, 기본 30 | `timeout`, `lost_response`의 대기 시간(초) |
| `retry_after` | 아니오 | 0~300, 기본 2 | `429`의 `Retry-After` 헤더 값(초) |

성공하면 201과 넣은 규칙을 돌려준다.

```json
{"added": {"target": "order", "fault": "500", "count": 5, "delay_seconds": 30, "retry_after": 2, "order_id": "O-1012"}}
```

**`order_id`를 지정하는 것을 권한다.** 지정하지 않으면 다른 실습의 요청까지 장애를 받는다. 예를 들어 1분마다 도는 `기한 확인`이나 `집행 재처리`가 규칙의 횟수를 먼저 써 버릴 수 있다.

### 3-2. 장애의 종류

| `fault` | 서버가 하는 일 | 집행 여부 | 요청한 쪽에서 보이는 것 |
|---|---|---|---|
| `429` | 429 `RATE_LIMITED`와 `Retry-After` 헤더를 돌려준다 | 아니오 | 429 응답 |
| `500` | 500 `INTERNAL_ERROR`를 돌려준다 | 아니오 | 500 응답 |
| `503` | 503 `SERVICE_UNAVAILABLE`을 돌려준다 | 아니오 | 503 응답 |
| `timeout` | `delay_seconds`만큼 기다린 뒤 503을 돌려준다 | 아니오 | 타임아웃이 대기보다 짧으면 **응답 없음** |
| `lost_response` | 평소처럼 처리하고 기록한 뒤, `delay_seconds`만큼 기다렸다가 응답한다 | **예** | 타임아웃이 대기보다 짧으면 **응답 없음** |
| `empty` | 기사가 하나도 없는 정상 RSS(200)를 돌려준다. `target`이 `news`일 때만 쓴다 | 해당 없음 | 200이지만 기사 0건 |

`timeout`과 `lost_response`는 요청한 쪽에서 똑같이 "응답 없음"으로 보인다. 그러나 `timeout`은 집행하지 않았고 `lost_response`는 집행했다. **요청한 쪽에서는 둘을 구분할 수 없다.** 구분하려면 4절의 집행 결과 조회로 서버에 물어야 한다.

이 명세는 **429, 500, 503 응답이 집행하지 않았음을 보장한다.** 실제 서비스의 명세는 이런 보장을 하지 않는 경우가 많으므로, 8장 실습의 워크플로우는 집행 요청에서 200이 아닌 결과를 받으면 모두 집행 결과를 먼저 조회한다(이론 8.2절).

장애는 **키와 경로가 올바른 요청에만** 낸다. 키가 틀리면 규칙과 관계없이 401이나 403이 오고, 규칙의 횟수도 줄지 않는다.

### 3-3. 규칙 보기와 지우기

```text
GET /admin/faults
X-API-Key: <MOCK_ADMIN_KEY 값>
```

```json
{"rules": [{"target": "order", "fault": "500", "count": 3, "delay_seconds": 30, "retry_after": 2, "order_id": "O-1012"}],
 "injected": {"order:500": 2}}
```

`rules`는 아직 남은 규칙이고, `injected`는 지금까지 낸 장애의 수다. 위 예는 다섯 번 중 두 번을 이미 냈다는 뜻이다.

```text
DELETE /admin/faults
X-API-Key: <MOCK_ADMIN_KEY 값>
```

남은 규칙을 모두 지운다. 응답은 `{"removed": 지운 규칙 수}`다. **시험이 끝나면 반드시 지운다.** 규칙은 서버의 메모리에만 있으므로 `docker compose restart mock-api`로도 모두 사라진다. 집행 기록은 파일에 있으므로 다시 시작해도 남는다.

### 3-4. n8n에서 장애를 넣는 방법

명령줄의 `curl.exe`로 넣어도 되고, 제공 워크플로우 [`장애주입_도구.json`](../test-cases/장애주입_도구.json)을 가져와 써도 된다. 워크플로우 `장애 주입 도구`에는 다음 세 줄이 있다.

| 노드 | 설정 |
|---|---|
| `장애 넣기 시작` → `장애 넣기` | `Manual Trigger` 뒤에 `HTTP Request`. Method `POST`, URL `http://mock-api:8000/admin/faults`, Authentication Generic Credential Type → Header Auth → `하루마켓 관리 API`, Send Body 켬, Body Content Type JSON, Specify Body Using JSON, JSON에 3-1절의 본문 |
| `장애 보기 시작` → `장애 보기` | 같은 주소와 자격 증명, Method `GET`, 본문 없음 |
| `장애 지우기 시작` → `장애 지우기` | 같은 주소와 자격 증명, Method `DELETE`, 본문 없음 |

가져온 뒤 세 `HTTP Request` 노드의 자격 증명을 `하루마켓 관리 API`로 고른다. 쓸 때는 해당 노드에서 **Execute step**을 누르고, 규칙을 바꿀 때는 `장애 넣기`의 JSON 칸만 고친다.

PowerShell에서 넣을 때는 본문을 파일로 저장해 보내는 편이 따옴표 실수가 적다(3장 [웹 문의 보내기 안내](../../../03/템플릿_가이드/guides/웹문의_보내기_안내.md)와 같은 방법).

```bash
curl.exe -X POST -H "X-API-Key: <관리 키>" -H "Content-Type: application/json" --data-binary "@fault.json" http://localhost:8000/admin/faults
```

## 4. 집행 결과 조회

```text
GET /executions/{request_id}
X-API-Key: <MOCK_API_KEY 값>
```

`request_id`는 6장 집행 요청에 보낸 값, 곧 승인 번호(`APV-` 뒤 숫자 네 자리 이상)다.

**집행한 결과가 있을 때**(200). 6장 집행 응답과 같은 필드이고 `repeated`만 없다.

```json
{
  "request_id": "APV-8001",
  "order_id": "O-1011",
  "action": "refund",
  "executed_at": "2026-09-29T10:21:07+09:00",
  "execution_id": "RFD-0001",
  "amount": 26000
}
```

**집행한 결과가 없을 때**(404).

```json
{"error": {"code": "EXECUTION_NOT_FOUND", "message": "이 request_id로 집행한 기록이 없습니다."}}
```

| 상태 코드 | `error.code` | 뜻 |
|---|---|---|
| 200 | — | 집행되었다. `execution_id`를 요청 기록에 적으면 된다 |
| 404 | `EXECUTION_NOT_FOUND` | 집행되지 않았다 |
| 404 | `NOT_FOUND` | 주소가 틀렸다. 집행 여부를 알 수 없다 |
| 400 | `INVALID_REQUEST_ID` | 요청 식별자의 형식이 틀렸다 |
| 401 | `INVALID_API_KEY` | 조회 키가 아니다 |

404는 두 가지 뜻으로 올 수 있으므로 **`error.code`까지 보고** "집행되지 않았다"고 판단한다. 4장 주문 조회에서 `ORDER_NOT_FOUND`를 본 것과 같은 이유다.

이 조회는 집행 기록을 바꾸지 않는다. `/health`의 `executions` 값도 늘지 않는다.

## 5. 경제 뉴스 RSS

```text
GET /practice/news/economy.xml
```

키 없이 부른다. RSS 2.0 형식이며 가상 경제 기사 8건이 들어 있다. 기사의 제목, 주소, 날짜는 모두 지어낸 것이다. n8n의 `RSS Read` 노드로 읽으면 기사마다 아이템 하나가 나온다.

`target`을 `news`로 둔 장애 규칙은 이 주소에 적용된다. `empty`를 넣으면 형식은 정상인데 기사가 0건인 RSS가 온다.

## 6. 오류 응답(8장에서 더한 것)

형식은 4장 명세 3절과 같다.

| 상태 코드 | `error.code` | 뜻 | 요청한 쪽이 할 일 |
|---|---|---|---|
| 429 | `RATE_LIMITED` | 요청이 너무 많다(장애 규칙) | `Retry-After`만큼 기다린 뒤 다시 시도한다 |
| 500 | `INTERNAL_ERROR` | 서버 내부 오류(장애 규칙) | 조회는 다시 시도한다. 집행은 결과를 조회한다 |
| 503 | `SERVICE_UNAVAILABLE` | 서비스를 잠시 쓸 수 없다(장애 규칙) | 위와 같다 |
| 404 | `EXECUTION_NOT_FOUND` | 그 요청 식별자로 집행한 기록이 없다 | 집행되지 않은 것으로 본다 |
| 400 | `INVALID_TARGET`, `INVALID_FAULT`, `INVALID_COUNT` 등 | 장애 규칙의 본문이 틀렸다 | 3-1절의 표를 확인한다 |
| 401 | `INVALID_API_KEY` | 관리 키나 조회 키가 틀렸다 | 자격 증명을 확인한다 |
