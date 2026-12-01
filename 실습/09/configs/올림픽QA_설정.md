# 올림픽 문서 질의응답 설정(완성본)

> 실습 9-2의 완성 설정이다. 가져오기용 파일은 [`../workflows/09_올림픽적재.json`](../workflows/09_올림픽적재.json), [`../workflows/09_올림픽검색평가.json`](../workflows/09_올림픽검색평가.json)이다.
> 예제 출처: `다양한실습샘플/RAG/올림픽 QA - qdrant.json`. 샘플은 Qdrant에 미리 적재한 문서를 에이전트의 도구로 벡터 검색한다. 적재 워크플로우와 문서는 샘플에 없다. 이 실습은 3장부터 쓰는 PostgreSQL(pgvector)로 바꾸고, 적재와 검색 평가를 따로 만든다.
> 적용 버전은 n8n 2.43.7이다. 2026-10에 n8n 2.43.7에서 이 설정 그대로 적재, 벡터 검색, 리랭커 호출, 판정, 요약까지 실제 임베딩과 리랭커 모델로 실행해 확인했다(청크 19개·11개, 적중률 A 0.941, B 0.824, C 1.000).

## 1. 문서와 질문

- 문서: [`../data/olympic/`](../data/olympic)의 `OLY-01`~`OLY-11`. 실습용으로 새로 쓴 요약 문서이며 널리 알려진 사실만 담았다(2026-10-01 확인). 문서마다 절 제목(`##`)이 있다.
- 질문: [`../test-cases/올림픽_질문세트.json`](../test-cases/올림픽_질문세트.json)의 20개. 유형은 `single`(문서 하나, 12개), `multi`(문서 둘, 3개), `colloquial`(구어·지칭어, 2개), `no_answer`(문서에 답 없음, 3개)다.
- 실행 구성의 `olympic` 폴더에 문서 11개를 넣는다. n8n 컨테이너 안에서는 `/files/olympic/`이다.

## 2. 워크플로우 `09 올림픽 적재`

```mermaid
flowchart TD
    A["Manual Trigger"] --> B["Edit Fields<br/>적재 설정"]
    B --> C["Postgres<br/>테이블 비우기"]
    C --> D["Read/Write Files from Disk<br/>문서 읽기"]
    D --> E["Extract from File<br/>글자로 바꾸기"]
    E --> F["Edit Fields<br/>머리 정보 뽑기"]
    F --> L["Loop Over Items<br/>문서 반복"]
    L -->|loop| V["Postgres PGVector Store<br/>청크 적재"]
    EM["Embeddings OpenAI"] -.-> V
    DL["Default Data Loader"] -.-> V
    SP["Recursive Character Text Splitter"] -.-> DL
    V -.->|되돌림| L
    L -->|done| K["Postgres<br/>청크 수 세기"]
```

5장 `정책 적재`와 구성이 같다. 다른 곳은 테이블을 설정에서 정하고, 적재 전에 테이블을 통째로 지우는 것이다.

### 2-1. `Edit Fields (Set)` — 이름: 적재 설정

| 필드 | 데이터 타입 | 값 | 뜻 |
|---|---|---|---|
| `table` | String | `olympic_c300` | 적재할 테이블. 청크 설정마다 다른 테이블을 쓴다 |
| `folder` | String | `/files/olympic/*.md` | 읽을 파일 |
| `chunk_size` | Number | `300` | 청크의 최대 글자 수 |
| `chunk_overlap` | Number | `30` | 겹치는 글자 수 |

두 번째 적재에서는 `table`을 `olympic_c1000`, `chunk_size`를 `1000`, `chunk_overlap`을 `100`으로 바꾼다.

### 2-2. `Postgres` — 이름: 테이블 비우기

| 설정 | 값 |
|---|---|
| **Credential** | `하루마켓 업무 DB` |
| **Operation** | Execute Query |
| **Query** | `DROP TABLE IF EXISTS {{ $json.table }};` |
| **Settings → Always Output Data** | 켬 |

이 실습의 테이블은 이 워크플로우만 쓰므로 통째로 지우고 다시 만든다. `Postgres PGVector Store`는 테이블이 없으면 새로 만든다. **5장의 `policy_chunks`에는 이 방법을 쓰지 않는다.** 다른 문서 묶음까지 함께 지워진다.

### 2-3. `Read/Write Files from Disk`, `Extract from File`

5장 1-3, 1-4와 같다. File(s) Selector는 `{{ $('적재 설정').first().json.folder }}`, Extract From Text File이다. 문서 11개면 아이템 11개가 나온다.

### 2-4. `Edit Fields (Set)` — 이름: 머리 정보 뽑기

**Include in Output**은 No Input Fields다.

| 필드 | 데이터 타입 | 값 |
|---|---|---|
| `doc_id` | String | `{{ ($json.data.match(/문서 번호: *(OLY-[0-9]{2})/) \|\| [])[1] }}` |
| `title` | String | `{{ ($json.data.match(/^# ([^\r\n]+)/m) \|\| [])[1] }}` |
| `content` | String | `{{ $json.data.replace(/\r\n/g, '\n').replace(/^- (문서 번호\|분류\|작성):.*\n/gm, '').replace(/\n{3,}/g, '\n\n').trim() }}` |

표 안의 `\|`는 화면에 세로줄 하나(`|`)로, `\|\|`는 두 개(`||`)로 입력한다.

### 2-5. `Loop Over Items`, `Postgres PGVector Store`, 하위 노드

| 노드 | 설정 |
|---|---|
| `Loop Over Items` — 문서 반복 | 기본값(Batch Size 1) |
| `Postgres PGVector Store` — 청크 적재 | Operation Mode Insert Documents, Table Name `{{ $('적재 설정').first().json.table }}` |
| `Embeddings OpenAI` | Credential `OpenAI 실습`, Model `text-embedding-3-large` |
| `Default Data Loader` | Type of Data JSON, Mode Load Specific Data, Data `{{ $json.content }}`, Text Splitting Custom, Options → Metadata: `doc_id` ← `{{ $json.doc_id }}`, `title` ← `{{ $json.title }}` |
| `Recursive Character Text Splitter` | Chunk Size `{{ $('적재 설정').first().json.chunk_size }}`, Chunk Overlap `{{ $('적재 설정').first().json.chunk_overlap }}`, Options → Split Code `markdown` |

### 2-6. `Postgres` — 이름: 청크 수 세기

`문서 반복`의 done 출력에 연결하고 **Settings → Execute Once**를 켠다.

```sql
SELECT metadata->>'doc_id' AS doc_id, count(*) AS chunks, round(avg(length(text))) AS avg_chars
FROM {{ $('적재 설정').first().json.table }}
GROUP BY 1 ORDER BY 1;
```

집필 중 시험에서 나온 청크 수는 다음과 같다(분할은 임베딩과 상관없이 같다).

| 설정 | 청크 수 | 평균 글자 수 | 문서별 |
|---|---:|---:|---|
| `olympic_c300`(300/30) | 19 | 199 | `OLY-06`, `OLY-10`, `OLY-11`은 1개, 나머지는 2개 |
| `olympic_c1000`(1000/100) | 11 | 347 | 모든 문서가 1개 |

`olympic_c1000`에서는 문서 하나가 통째로 청크 하나가 된다. 문서가 짧기 때문이다. 문서가 길다면 1000자 설정에서도 나뉜다.

## 3. 워크플로우 `09 올림픽 검색 평가`

질문 20개를 벡터 검색만 해서 찾아야 할 문서가 상위 4개 안에 있는지 잰다. 답을 만드는 모델은 부르지 않으므로 비용은 질문 임베딩뿐이다.

```mermaid
flowchart TD
    A["Manual Trigger"] --> B["Edit Fields<br/>검색 설정"]
    B --> C["Edit Fields<br/>질문 넣기"]
    C --> D["Split Out<br/>질문 나누기"]
    D --> L["Loop Over Items<br/>질문 반복"]
    L -->|loop| T["Edit Fields<br/>시작 시각"]
    T --> V["Postgres PGVector Store<br/>청크 검색"]
    EM["Embeddings OpenAI"] -.-> V
    V --> G["Aggregate<br/>후보 모으기"]
    G --> I{"If<br/>리랭킹 하는가"}
    I -->|true| R["HTTP Request<br/>리랭커 호출"]
    I -->|false| J["Code<br/>판정"]
    R --> J
    J -.->|되돌림| L
    L -->|done| S["Code<br/>요약"]
```

### 3-1. `Edit Fields (Set)` — 이름: 검색 설정

| 필드 | 데이터 타입 | 값(기본) | 뜻 |
|---|---|---|---|
| `table` | String | `olympic_c300` | 벡터 검색할 테이블 |
| `limit` | Number | `4` | 벡터 검색으로 가져올 후보 수 |
| `rerank` | Boolean | `false` | 리랭킹을 하는가 |
| `top_n` | Number | `4` | 판정에 쓰는 상위 개수(모델에 보낼 개수) |

리랭킹 조건에서는 `limit`을 `10`, `rerank`를 `true`로 바꾼다. 벡터 검색으로 10개를 가져와 리랭커가 고른 4개로 판정한다.

### 3-2. `Edit Fields (Set)` — 이름: 질문 넣기, `Split Out` — 이름: 질문 나누기

질문 넣기는 JSON Output 모드로 질문 세트 파일의 내용을 붙여 넣는다(가져오기 파일에는 들어 있다). 질문 나누기의 Fields To Split Out은 `questions`다.

### 3-3. `Edit Fields (Set)` — 이름: 시작 시각

**Include in Output**은 All Input Fields이고 `started_ms`(Number) ← `{{ $now.toMillis() }}`를 더한다. 판정에서 이 값과의 차이로 벡터 검색(과 리랭킹)에 걸린 시간을 잰다.

### 3-4. `Postgres PGVector Store` — 이름: 청크 검색

| 파라미터 | 값 |
|---|---|
| **Operation Mode** | Get Many |
| **Table Name** | `{{ $('검색 설정').first().json.table }}` |
| **Prompt** | `{{ $json.question }}` |
| **Limit** | `{{ $('검색 설정').first().json.limit }}` |
| **Include Metadata** | 켬 |
| **Settings → Always Output Data** | 켬 |

`Embeddings OpenAI`는 적재와 같은 모델(`text-embedding-3-large`)로 붙인다.

### 3-5. `Aggregate` — 이름: 후보 모으기

Aggregate는 All Item Data (Into a Single List), Put Output in Field는 `hits`다. 5장 `검색 결과 모으기`와 같다.

### 3-6. `If` — 이름: 리랭킹 하는가

Boolean — `{{ $('검색 설정').first().json.rerank }}` — is true. true 출력은 `리랭커 호출`, false 출력은 `판정`에 연결한다.

### 3-7. `HTTP Request` — 이름: 리랭커 호출

| 파라미터 | 값 |
|---|---|
| **Method** | POST |
| **URL** | `http://reranker/rerank` |
| **Send Body** | 켬 |
| **Body Content Type** | JSON |
| **Specify Body** | Using JSON |
| **JSON** | `{{ JSON.stringify({ query: $('질문 반복').first().json.question, texts: $json.hits.filter(h => h.document).map(h => h.document.pageContent) }) }}` |
| **Options → Timeout** | `30000` |

`reranker`는 실행 구성의 리랭커 컨테이너 이름이다. 리랭커는 `[{ "index": 3, "score": 0.92 }, ...]`처럼 후보 번호와 점수를 점수가 높은 순서로 돌려준다. n8n은 응답이 배열이면 원소를 아이템 하나씩으로 나누므로, 다음 노드에는 후보 수만큼 아이템이 들어온다.

**타임아웃을 30초로 늘린다.** 집필 환경(CPU 16코어)에서 300자 안팎의 후보 10개를 리랭킹하는 데 약 3.4초가 걸렸다. 컴퓨터가 느리면 더 걸린다.

### 3-8. `Code` — 이름: 판정

```javascript
// 질문 하나의 검색 결과를 판정한다. 리랭킹을 했으면 리랭커 순서로, 안 했으면 벡터 검색 순서로 상위 N개를 고른다.
const s = $('검색 설정').first().json;
const q = $('질문 반복').first().json;
const hits = $('후보 모으기').first().json.hits.filter(h => h.document);

let ranked;
if (s.rerank) {
  // 리랭커는 [{ index, score }, ...]를 점수가 높은 순서로 돌려준다. n8n은 배열의 원소를 아이템 하나씩으로 나눈다.
  ranked = $input.all().map(i => ({ hit: hits[i.json.index], score: i.json.score }));
} else {
  ranked = hits.map(h => ({ hit: h, score: h.score }));
}
const top = ranked.slice(0, s.top_n);
const topDocs = top.map(t => t.hit.document.metadata.doc_id);
const expected = q.expected_docs || [];

return [{
  json: {
    question_id: q.question_id,
    question_type: q.question_type,
    hit: expected.length === 0 ? null : expected.every(d => topDocs.includes(d)),
    top_docs: topDocs.join(', '),
    top_score: top.length ? Math.round(top[0].score * 1000) / 1000 : null,
    context_chars: top.reduce((a, t) => a + t.hit.document.pageContent.length, 0),
    ms: $now.toMillis() - $('시작 시각').first().json.started_ms,
  },
}];
```

`context_chars`는 모델에 보낼 상위 4개 청크의 글자 수 합계다. 청크 설정이 모델의 입력 토큰에 주는 영향을 어림하는 값이다.

### 3-9. `Code` — 이름: 요약

`질문 반복`의 done 출력에 연결한다.

```javascript
// 질문 반복이 끝나면 판정 결과를 모아 적중률, 문맥 길이, 걸린 시간을 계산한다.
// Loop Over Items의 done 출력은 반복 안에서 되돌아온 모든 아이템(판정 결과)을 한꺼번에 내보낸다.
const rows = $input.all().map(i => i.json);
const answerable = rows.filter(r => r.hit !== null);
const sorted = rows.map(r => r.ms).sort((a, b) => a - b);
const median = sorted.length ? (sorted[(sorted.length - 1) >> 1] + sorted[sorted.length >> 1]) / 2 : null;
const p95 = sorted.length ? sorted[Math.max(0, Math.ceil(0.95 * sorted.length) - 1)] : null;
const s = $('검색 설정').first().json;
return [{
  json: {
    table: s.table, limit: s.limit, rerank: s.rerank, top_n: s.top_n,
    questions: rows.length,
    hit_rate: answerable.length ? +(answerable.filter(r => r.hit).length / answerable.length).toFixed(3) : null,
    misses: answerable.filter(r => !r.hit).map(r => `${r.question_id}(${r.top_docs})`).join(' / '),
    no_answer_top_scores: rows.filter(r => r.hit === null).map(r => `${r.question_id}:${r.top_score}`).join(', '),
    context_chars_avg: Math.round(rows.reduce((a, r) => a + r.context_chars, 0) / rows.length),
    ms_median: median, ms_p95: p95,
  },
}];
```

## 4. 비교할 조건

| 조건 | `table` | `limit` | `rerank` |
|---|---|---:|---|
| A. 작은 청크 | `olympic_c300` | 4 | `false` |
| B. 큰 청크 | `olympic_c1000` | 4 | `false` |
| C. 작은 청크 + 리랭킹 | `olympic_c300` | 10 | `true` |
| D. 큰 청크 + 리랭킹(선택) | `olympic_c1000` | 10 | `true` |

`olympic_c1000`은 청크가 11개뿐이므로 `limit` 10이면 거의 모든 청크를 후보로 가져온다. 리랭킹이 사실상 문서 전체를 다시 줄 세우는 셈이 되어, 문서가 많을 때와 결과가 다를 수 있다.

## 5. 리랭커만으로 확인한 질문 세트(참고)

집필 중에 벡터 검색 없이 리랭커만으로 모든 청크(300/30 설정의 22개, 1000/100 설정의 11개. 집필 중 근사 분할 기준)를 줄 세워 보았다. 답이 있는 질문 17개 모두 찾아야 할 문서가 상위 4개 안에 있었다. 질문 세트와 기대 문서가 맞게 짝지어졌다는 확인이다. 이 값은 실습의 결과가 아니며, 실습에서는 벡터 검색으로 가져온 후보만 리랭킹한다.

같은 확인에서 "문서에 답 없음" 질문 세 개의 최고 점수는 0.36, 0.65, 0.66이었고, 답이 있는 질문의 최고 점수는 가장 낮은 경우 0.51이었다. **리랭커 점수만으로는 답이 없는 질문을 가릴 수 없다.**
