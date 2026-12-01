-- 8장 실습용 업무 데이터베이스 변경 스크립트
--
-- 3장 초기화, 5장·6장·7장 변경 스크립트를 실행한 뒤에 이 스크립트를 실행한다.
-- n8n의 Postgres 노드(자격 증명: 하루마켓 업무 DB, Operation: Execute Query)에 전체를 붙여 넣고 한 번 실행한다.
-- 여러 번 실행해도 오류가 나지 않고 결과가 같도록 작성했다. 이미 쌓인 데이터는 지우지 않는다.
--
-- 바꾸는 것
--   request_log : 업무 로그. 2장 표 2-23의 기록 항목을 옮기고 시도 횟수와 걸린 시간을 더했다
--   agent_runs  : n8n 실행 ID 열을 더하고, 종료 사유에 lookup_error를 더한다(7장 테이블)
--   inquiries   : 웹 양식이 보내는 제출 번호(submission_id) 열과 고유 조건을 더한다
--   requests    : 열은 바꾸지 않는다. 넘긴 이유(handover_reason)에 retry_exhausted가 더해진다
--   시험 요청   : 실습 8-3(REQ-8201~8203), 8-4(REQ-8001~8004), 8-5(REQ-8101~8103)
--
-- 바꾸지 않는 것
--   2장 요청 기록 계약과 상태 값. "집행하는 중" 상태를 더하지 않는다(이론 8.6절).
--   집행 요청을 보냈다는 사실은 요청 기록이 아니라 request_log에 남긴다.

-- 1. 업무 로그
CREATE TABLE IF NOT EXISTS request_log (
    log_id            bigserial   PRIMARY KEY,
    request_id        text,
    inquiry_id        text,
    n8n_execution_id  text        NOT NULL,
    workflow_id       text,
    workflow_name     text        NOT NULL,
    step              text        NOT NULL,
    actor             text        NOT NULL CHECK (actor IN ('rule', 'llm', 'approver', 'external')),
    status_before     text,
    status_after      text,
    result            text        NOT NULL,
    error_type        text        CHECK (error_type IS NULL OR error_type IN
                          ('transient', 'permanent', 'config', 'unknown_outcome', 'judgment')),
    error_code        text,
    attempt           integer     NOT NULL DEFAULT 1 CHECK (attempt >= 1),
    duration_ms       integer,
    logged_at         timestamptz NOT NULL DEFAULT now(),
    workflow_version  text
);

CREATE INDEX IF NOT EXISTS request_log_request_idx ON request_log (request_id, logged_at);
CREATE INDEX IF NOT EXISTS request_log_execution_idx ON request_log (n8n_execution_id);
CREATE INDEX IF NOT EXISTS request_log_step_idx ON request_log (step, result, logged_at);

COMMENT ON TABLE request_log IS '업무 로그. 요청 하나가 여러 실행을 지나는 경로를 남긴다. 원문, 이름, 안내문은 넣지 않는다';
COMMENT ON COLUMN request_log.request_id IS '요청 기록이 없는 실행(정기 수집 등)이나 요청이 생기기 전의 단계는 NULL';
COMMENT ON COLUMN request_log.n8n_execution_id IS '$execution.id. n8n 실행 기록을 여는 열쇠다';
COMMENT ON COLUMN request_log.actor IS '판단 주체(2장 표 2-23). 외부 시스템을 부른 단계는 external';
COMMENT ON COLUMN request_log.result IS '결과 코드. 예: order_found, lookup_error, execute_sent, executed, reconciled';
COMMENT ON COLUMN request_log.error_type IS '이론 표 8-4의 실패 유형. 실패가 아니면 NULL';
COMMENT ON COLUMN request_log.error_code IS '오류 코드만 남긴다. 오류 메시지 전문은 넣지 않는다(요청 본문이 섞일 수 있다)';
COMMENT ON COLUMN request_log.attempt IS '같은 단계를 몇 번째로 시도했는가. 첫 시도는 1';
COMMENT ON COLUMN request_log.workflow_version IS '10장에서 채운다';

-- 2. 실행 추적(7장)에 n8n 실행 ID와 종료 사유 하나를 더한다
ALTER TABLE agent_runs ADD COLUMN IF NOT EXISTS n8n_execution_id text;

ALTER TABLE agent_runs DROP CONSTRAINT IF EXISTS agent_runs_end_reason_check;
ALTER TABLE agent_runs ADD CONSTRAINT agent_runs_end_reason_check CHECK (
    end_reason IS NULL OR end_reason IN
        ('completed', 'needs_info', 'conflict', 'delegation_failed', 'limit_reached', 'lookup_error')
);

COMMENT ON COLUMN agent_runs.n8n_execution_id IS '이 처리를 한 n8n 실행의 ID. request_log와 같은 값으로 잇는다';

-- 3. 문의 기록: 제출 번호
--    웹 양식이 제출마다 한 번 만드는 번호다. 같은 제출이 두 번 도착하면 같은 번호가 온다.
--    번호가 없는 채널(메일, 이전 양식)의 문의는 NULL이며, NULL끼리는 고유 조건에 걸리지 않는다.
ALTER TABLE inquiries ADD COLUMN IF NOT EXISTS submission_id text;
CREATE UNIQUE INDEX IF NOT EXISTS inquiries_submission_key ON inquiries (submission_id) WHERE submission_id IS NOT NULL;

COMMENT ON COLUMN inquiries.submission_id IS '웹 양식의 제출 번호. 같은 제출이 두 번 와도 문의 기록은 하나만 생긴다(8장)';

-- 4. 넘긴 이유에 8장에서 더해지는 값
--    retry_exhausted: 승인받은 집행을 재처리 한도나 재처리 기한 안에 끝내지 못했다.
--    lookup_error(조회 오류가 한도까지 반복)는 2장 표 2-40에 이미 있는 값이며 8장에서 처음 실제로 쓴다.
--    열은 text이고 CHECK 제약이 없으므로 스키마 변경은 없고 값만 늘어난다.
COMMENT ON COLUMN requests.handover_reason IS
    '담당자에게 넘긴 이유. 허용 값은 2장 표 2-40, 교환의 stock_unavailable은 2장 표 2-58, retry_exhausted는 8장에서 더했다';

-- 5. 시험 요청
--    모두 승인 번호를 APV-8xxx로 미리 넣었다. 6장 실습에서 발급한 APV-1001부터의 번호와 겹치지 않게 하려는 것이다.
--    approval_decided_at은 이 스크립트를 실행한 시각(now())이다. 재처리 기한(승인 후 3일)을 실습 중에 넘지 않게 한다.
--    REQ-8004만 승인 시각을 4일 전으로 두어 재처리 기한이 이미 지난 요청으로 만든다.

-- 5-1. 실습 8-4: 검수까지 끝나 환불 집행을 기다리는 반품 요청(inspecting, 승인됨)
INSERT INTO requests (request_id, request_type, request_status, customer_name, order_id, order_info, flags,
    info_request_count, evidence, approval_status, approval_due_at, approval_id, approval_decided_at,
    approved_refund_amount, reply_draft, created_at, updated_at)
VALUES
('REQ-8001', 'return_change_of_mind', 'inspecting', '배수진', 'O-1011',
    '{"product_name": "캔버스 토트백", "option": "아이보리", "order_status": "delivered", "delivered_at": "2026-09-08", "amount": 32000}'::jsonb,
    '{"reason_unclear": false, "dispute_mentioned": false, "repeat_mentioned": false}'::jsonb, 0,
    '{"checked_at": "2026-09-10T09:00:00+09:00", "days_since_delivery": 2, "return_deadline": "2026-09-15", "policy_ref": "RET-01", "decision": "eligible", "decision_reason": "수령 후 2일로 반품 기한 7일 안이다", "shipping_fee_deducted": 6000, "refund_amount": 26000}'::jsonb,
    'approved', '2026-12-31T18:00:00+09:00', 'APV-8001', now(), 26000,
    '반품 요청을 확인했습니다. 검수가 끝나면 환불해 드리겠습니다.', '2026-09-10T09:00:00+09:00', now()),
('REQ-8002', 'return_change_of_mind', 'inspecting', '오지민', 'O-1014',
    '{"product_name": "러닝화", "option": "260", "order_status": "delivered", "delivered_at": "2026-09-09", "amount": 89000}'::jsonb,
    '{"reason_unclear": false, "dispute_mentioned": false, "repeat_mentioned": false}'::jsonb, 0,
    '{"checked_at": "2026-09-10T09:05:00+09:00", "days_since_delivery": 1, "return_deadline": "2026-09-16", "policy_ref": "RET-01", "decision": "eligible", "decision_reason": "수령 후 1일로 반품 기한 7일 안이다", "shipping_fee_deducted": 6000, "refund_amount": 83000}'::jsonb,
    'approved', '2026-12-31T18:00:00+09:00', 'APV-8002', now(), 83000,
    '반품 요청을 확인했습니다. 검수가 끝나면 환불해 드리겠습니다.', '2026-09-10T09:05:00+09:00', now()),
('REQ-8003', 'return_change_of_mind', 'inspecting', '임나연', 'O-1015',
    '{"product_name": "실크 블라우스", "option": "아이보리 M", "order_status": "delivered", "delivered_at": "2026-09-08", "amount": 45000}'::jsonb,
    '{"reason_unclear": false, "dispute_mentioned": false, "repeat_mentioned": false}'::jsonb, 0,
    '{"checked_at": "2026-09-10T09:10:00+09:00", "days_since_delivery": 2, "return_deadline": "2026-09-15", "policy_ref": "RET-01", "decision": "eligible", "decision_reason": "수령 후 2일로 반품 기한 7일 안이다", "shipping_fee_deducted": 6000, "refund_amount": 39000}'::jsonb,
    'approved', '2026-12-31T18:00:00+09:00', 'APV-8003', now(), 39000,
    '반품 요청을 확인했습니다. 검수가 끝나면 환불해 드리겠습니다.', '2026-09-10T09:10:00+09:00', now()),
('REQ-8004', 'return_change_of_mind', 'inspecting', '송하은', 'O-1009',
    '{"product_name": "린넨 원피스", "option": "M", "order_status": "delivered", "delivered_at": "2026-09-05", "amount": 69000}'::jsonb,
    '{"reason_unclear": false, "dispute_mentioned": false, "repeat_mentioned": false}'::jsonb, 0,
    '{"checked_at": "2026-09-10T09:15:00+09:00", "days_since_delivery": 5, "return_deadline": "2026-09-12", "policy_ref": "RET-01", "decision": "eligible", "decision_reason": "수령 후 5일로 반품 기한 7일 안이다", "shipping_fee_deducted": 6000, "refund_amount": 63000}'::jsonb,
    'approved', '2026-12-31T18:00:00+09:00', 'APV-8004', now() - interval '4 days', 63000,
    '반품 요청을 확인했습니다. 검수가 끝나면 환불해 드리겠습니다.', '2026-09-10T09:15:00+09:00', now())
ON CONFLICT (request_id) DO NOTHING;

-- 5-2. 실습 8-5: 검수까지 끝나 교환 발송을 기다리는 교환 요청(inspecting, 승인됨)
INSERT INTO requests (request_id, request_type, request_status, customer_name, order_id, order_info, flags,
    info_request_count, evidence, approval_status, approval_due_at, approval_id, approval_decided_at,
    approved_option, approved_shipping_fee, desired_option, exchange_reason, reply_draft, created_at, updated_at)
VALUES
('REQ-8101', 'exchange_option', 'inspecting', '남예준', 'O-2013',
    '{"product_name": "면 티셔츠", "option": "L", "order_status": "delivered", "delivered_at": "2026-09-07", "amount": 19000}'::jsonb,
    '{"reason_unclear": false, "dispute_mentioned": false, "repeat_mentioned": false}'::jsonb, 0,
    '{"checked_at": "2026-09-10T09:20:00+09:00", "days_since_delivery": 3, "exchange_deadline": "2026-09-14", "policy_ref": "EXC-01", "requested_option": "M", "stock": 20, "stock_checked_at": "2026-09-10T09:00:00+09:00", "shipping_fee_customer": 6000, "decision": "eligible", "decision_reason": "수령 후 3일로 기한 안이고 M 재고가 20개다"}'::jsonb,
    'approved', '2026-12-31T18:00:00+09:00', 'APV-8101', now(), 'M', 6000, 'M', 'change_of_mind',
    '교환 요청을 확인했습니다. 검수가 끝나면 새 상품을 보내 드리겠습니다.', '2026-09-10T09:20:00+09:00', now()),
('REQ-8102', 'exchange_option', 'inspecting', '권하린', 'O-2014',
    '{"product_name": "슬리퍼", "option": "250", "order_status": "delivered", "delivered_at": "2026-09-09", "amount": 15000}'::jsonb,
    '{"reason_unclear": false, "dispute_mentioned": false, "repeat_mentioned": false}'::jsonb, 0,
    '{"checked_at": "2026-09-10T09:25:00+09:00", "days_since_delivery": 1, "exchange_deadline": "2026-09-16", "policy_ref": "EXC-01", "requested_option": "260", "stock": 7, "stock_checked_at": "2026-09-10T09:00:00+09:00", "shipping_fee_customer": 6000, "decision": "eligible", "decision_reason": "수령 후 1일로 기한 안이고 260 재고가 7개다"}'::jsonb,
    'approved', '2026-12-31T18:00:00+09:00', 'APV-8102', now(), '260', 6000, '260', 'change_of_mind',
    '교환 요청을 확인했습니다. 검수가 끝나면 새 상품을 보내 드리겠습니다.', '2026-09-10T09:25:00+09:00', now()),
('REQ-8103', 'exchange_option', 'inspecting', '진서우', 'O-2015',
    '{"product_name": "후드 집업", "option": "네이비 L", "order_status": "delivered", "delivered_at": "2026-09-08", "amount": 49000}'::jsonb,
    '{"reason_unclear": false, "dispute_mentioned": false, "repeat_mentioned": false}'::jsonb, 0,
    '{"checked_at": "2026-09-10T09:30:00+09:00", "days_since_delivery": 2, "exchange_deadline": "2026-09-15", "policy_ref": "EXC-01", "requested_option": "그레이 L", "stock": 3, "stock_checked_at": "2026-09-10T09:00:00+09:00", "shipping_fee_customer": 6000, "decision": "eligible", "decision_reason": "수령 후 2일로 기한 안이고 그레이 L 재고가 3개다"}'::jsonb,
    'approved', '2026-12-31T18:00:00+09:00', 'APV-8103', now(), '그레이 L', 6000, '그레이 L', 'change_of_mind',
    '교환 요청을 확인했습니다. 검수가 끝나면 새 상품을 보내 드리겠습니다.', '2026-09-10T09:30:00+09:00', now())
ON CONFLICT (request_id) DO NOTHING;

-- 5-3. 실습 8-3: 판단을 기다리는 반품 요청(received). 주문 조회 장애를 여기에 주입한다
--      REQ-8203의 주문번호 O-1099는 주문 시스템에 없는 번호다. 404가 오는 경우를 보려고 넣었다.
INSERT INTO requests (request_id, request_type, request_status, customer_name, order_id, flags, created_at, updated_at)
VALUES
('REQ-8201', 'return_change_of_mind', 'received', '정하늘', 'O-1005',
    '{"reason_unclear": false, "dispute_mentioned": false, "repeat_mentioned": false}'::jsonb, '2026-09-10T10:00:00+09:00', now()),
('REQ-8202', 'return_change_of_mind', 'received', '문서윤', 'O-1012',
    '{"reason_unclear": false, "dispute_mentioned": false, "repeat_mentioned": false}'::jsonb, '2026-09-10T10:05:00+09:00', now()),
('REQ-8203', 'return_change_of_mind', 'received', '한유진', 'O-1099',
    '{"reason_unclear": false, "dispute_mentioned": false, "repeat_mentioned": false}'::jsonb, '2026-09-10T10:10:00+09:00', now())
ON CONFLICT (request_id) DO NOTHING;

INSERT INTO inquiries (inquiry_id, received_at, channel, customer_name, order_id, message, request_id, detected_type, flags)
VALUES
('INQ-8001', '2026-09-10T09:00:00+09:00', 'web', '배수진', 'O-1011', '토트백이 생각보다 작아서 반품하고 싶어요. 사용하지 않았습니다.', 'REQ-8001', 'return_change_of_mind', '{"reason_unclear": false, "dispute_mentioned": false, "repeat_mentioned": false}'::jsonb),
('INQ-8002', '2026-09-10T09:05:00+09:00', 'web', '오지민', 'O-1014', '러닝화가 발에 맞지 않아 반품할게요. 실내에서만 신어 봤어요.', 'REQ-8002', 'return_change_of_mind', '{"reason_unclear": false, "dispute_mentioned": false, "repeat_mentioned": false}'::jsonb),
('INQ-8003', '2026-09-10T09:10:00+09:00', 'web', '임나연', 'O-1015', '블라우스 색이 화면과 달라서 반품 신청합니다.', 'REQ-8003', 'return_change_of_mind', '{"reason_unclear": false, "dispute_mentioned": false, "repeat_mentioned": false}'::jsonb),
('INQ-8004', '2026-09-10T09:15:00+09:00', 'web', '송하은', 'O-1009', '원피스 반품하려고요. 택은 그대로 있습니다.', 'REQ-8004', 'return_change_of_mind', '{"reason_unclear": false, "dispute_mentioned": false, "repeat_mentioned": false}'::jsonb),
('INQ-8101', '2026-09-10T09:20:00+09:00', 'web', '남예준', 'O-2013', '티셔츠를 M으로 바꾸고 싶어요.', 'REQ-8101', 'exchange_option', '{"reason_unclear": false, "dispute_mentioned": false, "repeat_mentioned": false}'::jsonb),
('INQ-8102', '2026-09-10T09:25:00+09:00', 'web', '권하린', 'O-2014', '슬리퍼 250이 작아서 260으로 교환 부탁드립니다.', 'REQ-8102', 'exchange_option', '{"reason_unclear": false, "dispute_mentioned": false, "repeat_mentioned": false}'::jsonb),
('INQ-8103', '2026-09-10T09:30:00+09:00', 'web', '진서우', 'O-2015', '네이비 대신 그레이 L로 교환할 수 있을까요?', 'REQ-8103', 'exchange_option', '{"reason_unclear": false, "dispute_mentioned": false, "repeat_mentioned": false}'::jsonb),
('INQ-8201', '2026-09-10T10:00:00+09:00', 'web', '정하늘', 'O-1005', '머그컵 세트를 반품하고 싶어요. 포장 그대로입니다.', 'REQ-8201', 'return_change_of_mind', '{"reason_unclear": false, "dispute_mentioned": false, "repeat_mentioned": false}'::jsonb),
('INQ-8202', '2026-09-10T10:05:00+09:00', 'web', '문서윤', 'O-1012', '조끼가 커서 반품할게요.', 'REQ-8202', 'return_change_of_mind', '{"reason_unclear": false, "dispute_mentioned": false, "repeat_mentioned": false}'::jsonb),
('INQ-8203', '2026-09-10T10:10:00+09:00', 'web', '한유진', 'O-1099', '주문한 가방을 반품하고 싶습니다.', 'REQ-8203', 'return_change_of_mind', '{"reason_unclear": false, "dispute_mentioned": false, "repeat_mentioned": false}'::jsonb)
ON CONFLICT (inquiry_id) DO NOTHING;
