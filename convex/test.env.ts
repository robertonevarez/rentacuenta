const testEnv = (globalThis as unknown as { process: { env: Record<string, string | undefined> } })
  .process.env;

testEnv.APP_ENV = "dev";
testEnv.PIN_PEPPER = "test-pepper-not-a-secret";
testEnv.PEY_WEBHOOK_SECRET = `whsec_${btoa(String.fromCharCode(...crypto.getRandomValues(new Uint8Array(32))))}`;
testEnv.CONVEX_SITE_URL = "https://test.convex.site";
delete testEnv.PEY_MODE;
delete testEnv.PEY_API_KEY;
delete testEnv.PEY_ONE_CENTAVO_ONLY;
delete testEnv.SMS_MODE;
delete testEnv.SMS_STATIC_CODE;
delete testEnv.APNS_KEY_ID;
delete testEnv.APNS_TEAM_ID;
delete testEnv.APNS_PRIVATE_KEY;
delete testEnv.APNS_BUNDLE_ID;
delete testEnv.APNS_ENV;

export { testEnv };
