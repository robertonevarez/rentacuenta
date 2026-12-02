# Ported lib helpers (rc.lib.*) — public names

Calling convention: helpers take `ctx` where TS did, all sync. Documents and object args are dicts
with the TS camelCase keys. `Id | null` → `str | None`. Pey results are dicts:
`{"ok": True, ...}` or `{"ok": False, "httpStatus", "type", "message", "requestId"?}`.

- errors: AppError, app_error, ERROR_CODES
- env: pey_mode, app_env, one_centavo_only, sms_mode, sms_static_code, pin_pepper, webhook_secret, pey_api_key, push_expiration_seconds, fake_autopay_seconds, public_web_url, site_url
- crypto: random_bytes, to_base64, from_base64, to_base64_url, to_hex, new_url_token, new_session_token, sha256_hex, pbkdf2(secret, salt, iterations), hmac_sha256(key_bytes, message), constant_time_equal, ulid_like
- time: mexico_date, period_of, add_days, days_between, is_valid_date, due_date_for, next_period, add_months, mexico_time_ms(date, hour), GRACE_DAYS
- validation: PEY_TEST_CLABE, is_valid_phone, normalize_phone, clabe_check_digit, is_valid_clabe, is_valid_centavos
- accounts: is_fake_in_live, account_status, can_receive_payments, is_unusable, is_test_clabe, account_failure_code, NO_ANSWER_TYPES
- app_state: get_state(ctx, key), set_state(ctx, key, value), stored_today(ctx)
- auth: SESSION_TTL_MS, require_user, require_user_for_write, renew_session_for, assert_owned
- links: share_link_status(link, now), revoke_lease_links(ctx, lease, now=None)
- leases: validate_terms(rent, due_day, start, end=None), usable_account(ctx, user, bank_account_id, rent), lease_allows_payment, create_tenant_link(ctx, lease, user_id)
- charges: MAX_EXTRA_LABEL_LENGTH, is_rent, extra_label_for, receipt_concept_for, rent_charge_for, next_num_ref, lease_start_date_for, due_date_in_lease, lease_covers_period, ensure_charge, is_charge_editable, remove_charges_after_end, sync_current_charge
- payments: QR_EXPIRATION_SECONDS, concept_for, concept_for_charge, month_name, period_label, is_open_attempt, open_attempt(ctx, charge_id, kind, now, exclude_id=None), latest_attempt_of, allow_list_phones, guard_input_for(dict), GUARD_ERRORS, request_payment(ctx, request_dict, "throw"|"record") -> {"attemptId", "refused"?}, charge_context(ctx, charge) -> (lease, account), assert_can_see_charge(ctx, charge, user) -> (charge, tenant)
- notifications: pesos_short, payment_received_copy, due_tomorrow_copy, late_copy, new_charge_copy, queue_notification(ctx, args_dict), notify_payment_received, notify_due_tomorrow, notify_late(ctx, charge, deliver_at), notify_new_charge
- sms_code: CODE_LENGTH, CODE_TTL_MS, MAX_CODE_ATTEMPTS, RESEND_AFTER_MS, MAX_CODES_PER_HOUR, SIGNUP_TTL_MS, is_code_shaped, new_code, hash_code
- status: badge_for
- names: first_name
- demo_cast: DEMO_LANDLORD, DEMO_TENANTS, DEMO_PHONES, demo_role_title
- apns (merges convex/lib/apns.ts AND convex/apns.ts): apns_environment, apns_config, apns_host, is_device_token, apns_payload(dict), is_dead_token, deliver_notification(ctx, notification_id, sender, environment=None) [calls ctx.run_query("push:loadDelivery") and ctx.run_mutation("push:recordDelivery")], jwt_signing_input, provider_token, sign_es256, send_apns, make_apns_sender() (None when not configured -> recorded as "fake")
- pey.types: PeyClient, pey_error, CODI_STATUSES
- pey.live: PEY_BASE_URL, not_configured_error, make_live_client(api_key, transport=...), make_not_configured_client
- pey.fake: FAKE_ACTIVATION_DELAY_MS, FAKE_WEBHOOK_ID_PREFIX, fake_id(now_ms), fake_id_time, random_digits, make_fake_client(now=None), bank_account_activated_payload, payment_payload
  (NOT here: convex/pey/fake.ts `deliverWebhook` internal action → rc/functions/pey/fake.py, owned by the payments porter)
- pey.guards: MAX_AMOUNT_CENTAVOS, GUARD_CODES, assert_sendable(input_dict) -> {"ok": True} | {"ok": False, "code"}
- pey.signature: WEBHOOK_TOLERANCE_SECONDS, sign_webhook, verify_webhook(secret, {"id","timestamp","signature"}, raw_body, now_ms), signed_webhook_headers(secret, id, body, now_ms)
- pey.client: pey_client_for(row_mode=None, now=None) (pass now=ctx.now), guarded_create_push(client, guard, request), guarded_create_qr(...); refusal -> {"ok": False, "guard": code}

Notes: tests that create several docs in the same ms now get monotonic ids (creation order is kept).
Some lib tests stub `push:deliver` / `pey/actions:*` until those modules exist.
