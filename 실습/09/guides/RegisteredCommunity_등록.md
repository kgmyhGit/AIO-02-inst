# Community Edition 무료 등록(Registered Community)

> 실습 9-1의 선택 단계(n8n Evaluations)를 하려는 경우에만 필요하다. 9장의 필수 실습은 등록하지 않아도 된다.
> 2026-10-01 n8n 공식 문서 "Compare editions"로 확인했다. 등록 화면은 집필 환경에서 따라 해 보지 않았다.

## 1. 판의 차이

| 판 | 비용 | 얻는 방법 |
|---|---|---|
| **Community** | 무료 | 라이선스 키 없이 실행하면 이 판이다. 교재의 실행 환경이 이 판이다 |
| **Registered Community** | 무료 | Community에 이메일을 등록해 무료 라이선스 키를 받는다 |
| **Business, Enterprise** | 유료 | 구독하고 라이선스 키를 받는다 |

등록하면 다음이 열린다.

- n8n Evaluations의 Light evaluation, 워크플로우 하나의 Metric-based evaluation(평가 문서 기준)
- 워크플로우 폴더
- Debug in editor: 지난 실행의 데이터를 편집 화면에 고정해 다시 쓴다
- Custom execution data: 실행에 사용자 정의 데이터를 붙이고 그것으로 실행을 찾는다

## 2. 이미 쓰고 있는 n8n을 등록하는 방법

1. n8n 화면 왼쪽 아래의 점 세 개 메뉴를 누르고 **Settings**를 연다.
2. **Usage and plan**으로 간다.
3. **Unlock**을 누르고 이메일 주소를 입력한 뒤 **Send me a free license key**를 누른다.
4. 입력한 주소로 온 메일을 연다.
5. 메일의 버튼을 누르거나, **Settings → Usage and plan**의 **Enter activation key**에 메일로 받은 키를 넣어 활성화한다.

처음 n8n 계정을 만들 때 등록을 고를 수도 있다.

## 3. 주의할 점

- **이메일 주소를 n8n에 보낸다.** 등록은 이메일로 라이선스 키를 받는 절차이므로, 입력한 주소가 n8n 회사에 전달된다.
- **라이선스 키는 n8n의 데이터베이스에 저장된다.** 실행 환경의 볼륨(`n8n_data`, `db_data`)을 지우면 다시 등록해야 할 수 있다.
- 키를 활성화하려면 n8n 컨테이너가 인터넷에 연결되어 있어야 한다.
