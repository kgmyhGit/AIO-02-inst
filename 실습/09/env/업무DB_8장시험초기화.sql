-- 8장 실습의 시험 요청을 처음 상태로 되돌린다.
--
-- 실습 8-3~8-5에서 시험을 다시 할 때마다 실행한다.
-- 이 장의 시험 요청(REQ-8001~8004, REQ-8101~8103, REQ-8111, REQ-8201~8203)과 그 로그, 발송 기록,
-- 조회 장애 시험(REQ-T1~T7)의 로그만 지운다. 1~7장의 요청과 기록은 건드리지 않는다.
-- 모의 API의 집행 기록은 지우지 않는다. 필요하면 6장 실습 6-3의 되돌리기 절차를 따른다.
-- 승인 시각(approval_decided_at)이 이 스크립트를 실행한 시각으로 다시 들어간다. REQ-8004만 4일 전이다.

-- 1. 로그
DELETE FROM request_log WHERE request_id LIKE 'REQ-8%' OR request_id LIKE 'REQ-T%';

-- 2. 발송 기록
DELETE FROM notifications WHERE request_id LIKE 'REQ-8%';

-- 3. 문의와 요청(문의가 요청을 가리키므로 문의부터 지운다)
DELETE FROM inquiries WHERE request_id LIKE 'REQ-8%';
DELETE FROM requests  WHERE request_id LIKE 'REQ-8%';

-- 4. 처음 상태로 다시 넣는다(업무DB_8장변경.sql의 5절과 같다)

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
