import { defineApp } from "convex/server";
import { v } from "convex/values";

const app = defineApp({
  env: {
    APP_ENV: v.union(v.literal("dev"), v.literal("prod")),
    PIN_PEPPER: v.string(),
    PEY_WEBHOOK_SECRET: v.string(),
    PEY_MODE: v.optional(v.union(v.literal("fake"), v.literal("live"))),
    PEY_API_KEY: v.optional(v.string()),
    PEY_ONE_CENTAVO_ONLY: v.optional(v.union(v.literal("true"), v.literal("false"))),
    PEY_PUSH_EXPIRATION_SECONDS: v.optional(v.string()),
    FAKE_PEY_AUTOPAY_SECONDS: v.optional(v.string()),
    PUBLIC_WEB_URL: v.optional(v.string()),
    SMS_MODE: v.optional(v.union(v.literal("static"), v.literal("live"))),
    SMS_STATIC_CODE: v.optional(v.string()),
    APNS_KEY_ID: v.optional(v.string()),
    APNS_TEAM_ID: v.optional(v.string()),
    APNS_PRIVATE_KEY: v.optional(v.string()),
    APNS_BUNDLE_ID: v.optional(v.string()),
    APNS_ENV: v.optional(v.union(v.literal("development"), v.literal("production"))),
  },
});

export default app;
