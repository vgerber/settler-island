-- Bank trades used to name one resource each way at the seat's rate; they now carry counts. The rate is not stored,
-- so the counts come from the BankTraded event the stored trade produced. Rows in the new shape are left alone.
UPDATE game_actions
SET action = (
    SELECT jsonb_build_object('type', 'BankTrade', 'give', event -> 'gave', 'receive', event -> 'received')
    FROM jsonb_array_elements(events) AS event
    WHERE event ->> 'type' = 'BankTraded'
    LIMIT 1
)
WHERE action ->> 'type' = 'BankTrade'
  AND jsonb_typeof(action -> 'give') = 'string';
