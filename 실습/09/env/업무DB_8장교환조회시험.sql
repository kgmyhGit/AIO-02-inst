-- 실습 8-5의 조회 장애 시험에 쓰는 교환 요청을 넣는다.
--
-- 교환 판단 흐름이 처리할 요청이다. 원하는 옵션을 알아볼 수 있는 요청이며, 가상 데이터다.
-- 여러 번 실행해도 결과가 같다. 지우거나 되돌릴 때는 업무DB_8장시험초기화.sql을 쓴다.

INSERT INTO requests (request_id, request_type, request_status, customer_name, order_id, flags, desired_option, exchange_reason, created_at, updated_at)
VALUES ('REQ-8111', 'exchange_option', 'received', '오승현', 'O-2001',
        '{"reason_unclear": false, "dispute_mentioned": false, "repeat_mentioned": false}'::jsonb, 'L', 'change_of_mind', now(), now())
ON CONFLICT (request_id) DO NOTHING;
