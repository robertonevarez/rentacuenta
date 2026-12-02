"""Tables and indexes, ported from convex/schema.ts.

Every Convex table lives in ONE DynamoDB table (single-table design):
  pk = "T#<table>", sk = <document id>
Each Convex index of a table is assigned a GSI slot (gsi1..gsiN, in the order listed below). The
slot's partition key attribute `gsi<n>pk` holds "<table>#<index>#<encoded first field value>".
The remaining index fields are filtered and sorted in Python (see rc/db.py). Field validation is
not enforced at the storage layer; ported functions validate their own args like Convex `v.*`.
"""

TABLES: dict[str, dict[str, list[str]]] = {
    "users": {"by_phone": ["phone"], "by_seeded": ["seeded"]},
    "sms_codes": {"by_phone": ["phone", "createdAt"], "by_signup_token": ["signupTokenHash"]},
    "login_codes": {"by_phone": ["phone"]},
    "sessions": {"by_token_hash": ["tokenHash"], "by_user": ["userId"]},
    "bank_accounts": {
        "by_landlord": ["landlordId"],
        "by_pey_id": ["peyBankAccountId"],
        "by_status": ["status"],
    },
    "units": {"by_landlord": ["landlordId"]},
    "tenants": {"by_landlord": ["landlordId"], "by_phone": ["phone"], "by_user": ["userId"]},
    "leases": {"by_landlord": ["landlordId"], "by_tenant": ["tenantId"], "by_status": ["status"]},
    "charges": {
        "by_lease_period": ["leaseId", "period"],
        "by_landlord_period": ["landlordId", "period"],
        "by_landlord_status_period": ["landlordId", "status", "period"],
        "by_tenant": ["tenantId", "dueDate"],
        "by_status_due": ["status", "dueDate"],
        "by_due": ["dueDate"],
        "by_num_ref": ["numRef"],
    },
    "payment_attempts": {
        "by_charge": ["chargeId", "createdAt"],
        "by_pey_tx": ["peyTransactionId"],
        "by_pey_qr": ["peyQrId"],
        "by_status_expires": ["status", "expiresAt"],
    },
    "payments": {"by_pey_tx": ["peyTransactionId"], "by_charge": ["chargeId"]},
    "webhook_events": {"by_webhook_id": ["webhookId"], "by_pey_tx": ["peyTransactionId"]},
    "declared_payments": {"by_charge": ["chargeId"], "by_lease": ["leaseId"]},
    "tenant_links": {"by_token": ["token"], "by_tenant": ["tenantId"]},
    "share_links": {"by_token": ["token"], "by_tenant_user": ["tenantUserId"]},
    "invites": {
        "by_token": ["token"],
        "by_landlord_phone": ["landlordPhone", "status"],
        "by_from": ["fromUserId"],
    },
    "allowed_phones": {"by_phone": ["phone"]},
    "push_tokens": {"by_token": ["token"], "by_user": ["userId"]},
    "notifications": {
        "by_kind_charge_user": ["kind", "chargeId", "userId"],
        "by_user": ["userId", "createdAt"],
    },
    "app_state": {"by_key": ["key"]},
}

GSI_COUNT = max(len(ix) for ix in TABLES.values())


def gsi_slot(table: str, index: str) -> int:
    """1-based GSI slot for a table's index."""
    names = list(TABLES[table].keys())
    return names.index(index) + 1
