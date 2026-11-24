/* eslint-disable */
/**
 * Generated `api` utility.
 *
 * THIS CODE IS AUTOMATICALLY GENERATED.
 *
 * To regenerate, run `npx convex dev`.
 * @module
 */

import type * as allowList from "../allowList.js";
import type * as apns from "../apns.js";
import type * as appState from "../appState.js";
import type * as attempts from "../attempts.js";
import type * as auth from "../auth.js";
import type * as bankAccounts from "../bankAccounts.js";
import type * as charges from "../charges.js";
import type * as crons from "../crons.js";
import type * as declared from "../declared.js";
import type * as demo from "../demo.js";
import type * as devtools from "../devtools.js";
import type * as diagnostics from "../diagnostics.js";
import type * as http from "../http.js";
import type * as invites from "../invites.js";
import type * as jobs from "../jobs.js";
import type * as leases from "../leases.js";
import type * as lib_accounts from "../lib/accounts.js";
import type * as lib_apns from "../lib/apns.js";
import type * as lib_appState from "../lib/appState.js";
import type * as lib_auth from "../lib/auth.js";
import type * as lib_charges from "../lib/charges.js";
import type * as lib_crypto from "../lib/crypto.js";
import type * as lib_demoCast from "../lib/demoCast.js";
import type * as lib_env from "../lib/env.js";
import type * as lib_errors from "../lib/errors.js";
import type * as lib_leases from "../lib/leases.js";
import type * as lib_links from "../lib/links.js";
import type * as lib_names from "../lib/names.js";
import type * as lib_notifications from "../lib/notifications.js";
import type * as lib_payments from "../lib/payments.js";
import type * as lib_score from "../lib/score.js";
import type * as lib_smsCode from "../lib/smsCode.js";
import type * as lib_status from "../lib/status.js";
import type * as lib_tenantScore from "../lib/tenantScore.js";
import type * as lib_time from "../lib/time.js";
import type * as lib_validation from "../lib/validation.js";
import type * as payments from "../payments.js";
import type * as pey_actions from "../pey/actions.js";
import type * as pey_attempts from "../pey/attempts.js";
import type * as pey_client from "../pey/client.js";
import type * as pey_fake from "../pey/fake.js";
import type * as pey_guards from "../pey/guards.js";
import type * as pey_live from "../pey/live.js";
import type * as pey_signature from "../pey/signature.js";
import type * as pey_types from "../pey/types.js";
import type * as pey_webhook from "../pey/webhook.js";
import type * as push from "../push.js";
import type * as receipts from "../receipts.js";
import type * as reports from "../reports.js";
import type * as score from "../score.js";
import type * as shareLinks from "../shareLinks.js";
import type * as tenantLinks from "../tenantLinks.js";
import type * as tenantPage from "../tenantPage.js";
import type * as tenants from "../tenants.js";
import type * as units from "../units.js";

import type {
  ApiFromModules,
  FilterApi,
  FunctionReference,
} from "convex/server";

declare const fullApi: ApiFromModules<{
  allowList: typeof allowList;
  apns: typeof apns;
  appState: typeof appState;
  attempts: typeof attempts;
  auth: typeof auth;
  bankAccounts: typeof bankAccounts;
  charges: typeof charges;
  crons: typeof crons;
  declared: typeof declared;
  demo: typeof demo;
  devtools: typeof devtools;
  diagnostics: typeof diagnostics;
  http: typeof http;
  invites: typeof invites;
  jobs: typeof jobs;
  leases: typeof leases;
  "lib/accounts": typeof lib_accounts;
  "lib/apns": typeof lib_apns;
  "lib/appState": typeof lib_appState;
  "lib/auth": typeof lib_auth;
  "lib/charges": typeof lib_charges;
  "lib/crypto": typeof lib_crypto;
  "lib/demoCast": typeof lib_demoCast;
  "lib/env": typeof lib_env;
  "lib/errors": typeof lib_errors;
  "lib/leases": typeof lib_leases;
  "lib/links": typeof lib_links;
  "lib/names": typeof lib_names;
  "lib/notifications": typeof lib_notifications;
  "lib/payments": typeof lib_payments;
  "lib/score": typeof lib_score;
  "lib/smsCode": typeof lib_smsCode;
  "lib/status": typeof lib_status;
  "lib/tenantScore": typeof lib_tenantScore;
  "lib/time": typeof lib_time;
  "lib/validation": typeof lib_validation;
  payments: typeof payments;
  "pey/actions": typeof pey_actions;
  "pey/attempts": typeof pey_attempts;
  "pey/client": typeof pey_client;
  "pey/fake": typeof pey_fake;
  "pey/guards": typeof pey_guards;
  "pey/live": typeof pey_live;
  "pey/signature": typeof pey_signature;
  "pey/types": typeof pey_types;
  "pey/webhook": typeof pey_webhook;
  push: typeof push;
  receipts: typeof receipts;
  reports: typeof reports;
  score: typeof score;
  shareLinks: typeof shareLinks;
  tenantLinks: typeof tenantLinks;
  tenantPage: typeof tenantPage;
  tenants: typeof tenants;
  units: typeof units;
}>;

/**
 * A utility for referencing Convex functions in your app's public API.
 *
 * Usage:
 * ```js
 * const myFunctionReference = api.myModule.myFunction;
 * ```
 */
export declare const api: FilterApi<
  typeof fullApi,
  FunctionReference<any, "public">
>;

/**
 * A utility for referencing Convex functions in your app's internal API.
 *
 * Usage:
 * ```js
 * const myFunctionReference = internal.myModule.myFunction;
 * ```
 */
export declare const internal: FilterApi<
  typeof fullApi,
  FunctionReference<any, "internal">
>;

export declare const components: {};
